//
//  FirebasePayloadDecoder.swift
//  Trackingplan
//

import Foundation
import SwiftProtobuf

/// A decoded Firebase Analytics upload that can be trimmed to some of its events.
struct FirebaseUpload {

    /// One unit of the upload that gets its own sampling decision: an event, or the user attributes
    /// of one batch (ingest reports them as one row per batch).
    struct Item {
        /// The event name; nil for a batch's user attributes and for an event without a name.
        let eventName: String?
    }

    let items: [Item]
    let isGzipped: Bool
    private let payload: FirebasePayload
    /// The item index of each event, per batch.
    private let eventItemIndices: [[Int]]
    /// The item index of each batch's user attributes; nil for a batch without them.
    private let userAttributesItemIndices: [Int?]

    fileprivate init(payload: FirebasePayload, isGzipped: Bool) {
        var items: [Item] = []
        var eventItemIndices: [[Int]] = []
        var userAttributesItemIndices: [Int?] = []
        for batch in payload.data {
            eventItemIndices.append(batch.events.map { event in
                items.append(Item(eventName: event.eventName.isEmpty ? nil : event.eventName))
                return items.count - 1
            })
            if batch.userAttributes.isEmpty {
                userAttributesItemIndices.append(nil)
            } else {
                items.append(Item(eventName: nil))
                userAttributesItemIndices.append(items.count - 1)
            }
        }
        self.items = items
        self.isGzipped = isGzipped
        self.payload = payload
        self.eventItemIndices = eventItemIndices
        self.userAttributesItemIndices = userAttributesItemIndices
    }

    /// Returns the upload trimmed to the items at `keptItems`, encoded the way it was captured:
    /// base64, gzipped first when the original was. Each kept batch keeps all its metadata; a
    /// batch left with no item is omitted.
    func trimmedPayload(keeping keptItems: Set<Int>) -> String? {
        var trimmed = payload
        trimmed.data = payload.data.indices.compactMap { batchIndex in
            var batch = payload.data[batchIndex]
            let eventIndices = eventItemIndices[batchIndex]
            batch.events = batch.events.indices
                .filter { keptItems.contains(eventIndices[$0]) }
                .map { batch.events[$0] }
            if let userAttributesIndex = userAttributesItemIndices[batchIndex],
               !keptItems.contains(userAttributesIndex) {
                batch.userAttributes = []
            }
            return batch.events.isEmpty && batch.userAttributes.isEmpty ? nil : batch
        }

        guard let serialized = try? trimmed.serializedData() else { return nil }
        guard isGzipped else { return serialized.base64EncodedString() }
        // Gzipped again so the payload matches the post_payload_type copied from the captured
        // request, which tells ingest to gunzip it.
        return (try? serialized.gzipped())?.base64EncodedString()
    }
}

enum FirebasePayloadDecoder {

    private struct SyntheticEvent: Encodable { let event_name: String }
    private struct SyntheticPayload: Encodable { let events: [SyntheticEvent] }

    /// Decodes a base64-encoded, optionally gzip-compressed Firebase protobuf upload. Gzip is
    /// auto-detected via magic bytes. Returns `nil` on any malformed input.
    static func decode(payload: String) -> FirebaseUpload? {
        guard let data = Data(base64Encoded: payload) else { return nil }

        let serialized: Data
        if data.isGzipped {
            guard let gunzipped = try? data.gunzipped() else { return nil }
            serialized = gunzipped
        } else {
            serialized = data
        }

        guard let firebasePayload = try? FirebasePayload(serializedBytes: serialized) else {
            return nil
        }
        return FirebaseUpload(payload: firebasePayload, isGzipped: data.isGzipped)
    }

    /// Builds a synthetic JSON payload for the adaptive sampling matcher.
    /// The `PayloadFlattener` recursively collects all `event_name` values, which the matcher
    /// checks against patterns. With no event names, only patterns that need none can match.
    static func buildSyntheticPayload(eventNames: [String]) -> String? {
        let wrapper = SyntheticPayload(events: eventNames.map { SyntheticEvent(event_name: $0) })
        guard let data = try? JSONEncoder().encode(wrapper) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
