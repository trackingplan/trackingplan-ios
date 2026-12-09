//
//  FirebasePayloadDecoderTests.swift
//  Trackingplan
//

import XCTest
@testable import Trackingplan

final class FirebasePayloadDecoderTests: XCTestCase {

    // MARK: - Test Data

    // Protobuf: FirebasePayload with 1 batch, 2 events: "screen_view", "purchase"
    private let multiEventPayload = "ChsSDRILc2NyZWVuX3ZpZXcSChIIcHVyY2hhc2U="

    // Gzip-compressed version of multiEventPayload
    private let gzippedPayload = "H4sIAMunj2kC/+OSFuIV4i5OLkpNzYsvy0wtF+IS4igoLUrOSCxOBQDhspwjHQAAAA=="

    // Protobuf: FirebasePayload with 1 batch, 0 events
    private let emptyEventsPayload = "CgA="

    // Protobuf: 5 batches x 10 events = 50 events
    private let largePayload = "CoIBEgsSCWV2ZW50XzBfMBILEglldmVudF8wXzESCxIJZXZlbnRfMF8yEgsSCWV2ZW50XzBfMxILEglldmVudF8wXzQSCxIJZXZlbnRfMF81EgsSCWV2ZW50XzBfNhILEglldmVudF8wXzcSCxIJZXZlbnRfMF84EgsSCWV2ZW50XzBfOQqCARILEglldmVudF8xXzASCxIJZXZlbnRfMV8xEgsSCWV2ZW50XzFfMhILEglldmVudF8xXzMSCxIJZXZlbnRfMV80EgsSCWV2ZW50XzFfNRILEglldmVudF8xXzYSCxIJZXZlbnRfMV83EgsSCWV2ZW50XzFfOBILEglldmVudF8xXzkKggESCxIJZXZlbnRfMl8wEgsSCWV2ZW50XzJfMRILEglldmVudF8yXzISCxIJZXZlbnRfMl8zEgsSCWV2ZW50XzJfNBILEglldmVudF8yXzUSCxIJZXZlbnRfMl82EgsSCWV2ZW50XzJfNxILEglldmVudF8yXzgSCxIJZXZlbnRfMl85CoIBEgsSCWV2ZW50XzNfMBILEglldmVudF8zXzESCxIJZXZlbnRfM18yEgsSCWV2ZW50XzNfMxILEglldmVudF8zXzQSCxIJZXZlbnRfM181EgsSCWV2ZW50XzNfNhILEglldmVudF8zXzcSCxIJZXZlbnRfM184EgsSCWV2ZW50XzNfOQqCARILEglldmVudF80XzASCxIJZXZlbnRfNF8xEgsSCWV2ZW50XzRfMhILEglldmVudF80XzMSCxIJZXZlbnRfNF80EgsSCWV2ZW50XzRfNRILEglldmVudF80XzYSCxIJZXZlbnRfNF83EgsSCWV2ZW50XzRfOBILEglldmVudF80Xzk="

    // Gzip-compressed version of largePayload
    private let largeGzippedPayload = "H4sIAMunj2kC/13OqxHCQBQAwEGSuFSS9+GTak7FopgUQOXYnZPrdvndtnW7n9f5+Y597CJEihItHuIpXuItjsVEmAgTYSJMhIkwESbCRJiIKZEm0kSaSBNpIk2kiTSRJnJKlIkyUSbKRJkoE2WiTJSJmhJtok20iTbRJtpEm2gTbaLH8QfPbC9nmQIAAA=="

    // Protobuf: 1 batch with 5 events
    private let smallPayload = "CkkSDRILc2NyZWVuX3ZpZXcSChIIcHVyY2hhc2USDRILYWRkX3RvX2NhcnQSEBIOYmVnaW5fY2hlY2tvdXQSCxIJdmlld19pdGVt"

    // Gzip-compressed version of smallPayload
    private let smallGzippedPayload = "H4sIAMunj2kC/xXLUQqAIBAFwN9Sini36hSLrUsukYaudf3wexi3Y4FvXEUyvSofHKanV06hyaAQI1khDtWwYT3k1EychK/SDR7zSKQm9w8r+9S3SwAAAA=="

    // MARK: - decode Tests

    /// Event names come out in upload order, whether or not the upload is gzipped.
    func testDecodeListsEventNames() {
        for payload in [multiEventPayload, gzippedPayload] {
            let upload = FirebasePayloadDecoder.decode(payload: payload)
            XCTAssertEqual(upload?.items.map(\.eventName), ["screen_view", "purchase"])
        }
        let large = FirebasePayloadDecoder.decode(payload: largePayload)
        XCTAssertEqual(large?.items.count, 50)
        XCTAssertEqual(large?.items.last?.eventName, "event_4_9")
    }

    /// Each batch's user attributes form one item without an event name, as does an event
    /// without a name.
    func testDecodeListsUserAttributesOncePerBatch() {
        let upload = FirebasePayloadDecoder.decode(payload: base64(
            FirebaseWire.batch(FirebaseWire.event("a") + FirebaseWire.userAttribute("k1", "v")
                                + FirebaseWire.userAttribute("k2", "v") + FirebaseWire.event("b"))
                + FirebaseWire.batch(FirebaseWire.event("")
                                     + FirebaseWire.userAttribute("k", "v"))))

        XCTAssertEqual(upload?.items.map(\.eventName), ["a", "b", nil, nil, nil])
    }

    /// A kept event and its batch's metadata survive the trim with every value ingest reads: a
    /// double value, an explicit zero, an explicit empty string and fields the SDK does not model.
    func testTrimmedPayloadKeepsEventAndMetadataValues() throws {
        let keptEvent = FirebaseWire.event("purchase", contents:
            FirebaseWire.lengthDelimited(1, FirebaseWire.string(1, "value")
                                            + FirebaseWire.doubleField(5, 9.99))
            + FirebaseWire.lengthDelimited(1, FirebaseWire.string(1, "quantity")
                                              + FirebaseWire.varintField(3, 0))
            + FirebaseWire.lengthDelimited(1, FirebaseWire.string(1, "coupon")
                                              + FirebaseWire.string(2, ""))
            + FirebaseWire.varintField(99, 7))
        let unknownMetadata = FirebaseWire.varintField(77, 1)
        let upload = FirebasePayloadDecoder.decode(payload: base64(FirebaseWire.batch(
            FirebaseWire.batchMetadata + FirebaseWire.event("screen_view") + keptEvent
                + FirebaseWire.userAttribute("tier", "gold") + unknownMetadata)))!

        let trimmed = try FirebasePayload(
            serializedBytes: FirebaseWire.serialized(upload.trimmedPayload(keeping: [1])!))

        let expected = try FirebasePayload(serializedBytes: FirebaseWire.batch(
            FirebaseWire.batchMetadata + keptEvent + unknownMetadata))
        XCTAssertEqual(trimmed, expected)
        let batch = try XCTUnwrap(trimmed.data.first)
        XCTAssertEqual(batch.platform, "ios")
        XCTAssertEqual(batch.appVersion, "1.0")
        XCTAssertFalse(batch.unknownFields.data.isEmpty)
        XCTAssertEqual(batch.userAttributes.count, 0)
        let event = try XCTUnwrap(batch.events.first)
        XCTAssertEqual(batch.events.count, 1)
        XCTAssertFalse(event.unknownFields.data.isEmpty)
        let properties = Dictionary(
            uniqueKeysWithValues: event.eventProperties.map { ($0.key, $0) })
        XCTAssertEqual(properties["value"]?.doubleValue, 9.99)
        XCTAssertEqual(properties["quantity"]?.hasNumValue, true)
        XCTAssertEqual(properties["quantity"]?.numValue, 0)
        XCTAssertEqual(properties["coupon"]?.hasStrValue, true)
        XCTAssertEqual(properties["coupon"]?.strValue, "")
    }

    /// Fields the SDK does not model survive the trim at every level of the upload: the bytes
    /// sent are exactly the original ones minus the dropped event.
    func testTrimmedPayloadKeepsUnmodeledFieldsAtEveryLevel() throws {
        let unknown = FirebaseWire.varintField(90, 5) + FirebaseWire.string(91, "x")
            + FirebaseWire.doubleField(92, 1.5)
        let listItem = FirebaseWire.lengthDelimited(6,
            FirebaseWire.lengthDelimited(6, FirebaseWire.string(1, "item_id")
                                            + FirebaseWire.string(2, "sku") + unknown)
            + unknown)
        let keptEvent = FirebaseWire.lengthDelimited(2,
            FirebaseWire.lengthDelimited(1, FirebaseWire.string(1, "items") + listItem + unknown)
            + FirebaseWire.string(2, "purchase") + unknown)
        let userAttribute = FirebaseWire.lengthDelimited(3,
            FirebaseWire.string(2, "tier") + FirebaseWire.string(3, "gold") + unknown)
        let metadata = FirebaseWire.batchMetadata + unknown
        let upload = FirebasePayloadDecoder.decode(payload: base64(
            FirebaseWire.batch(FirebaseWire.event("screen_view") + keptEvent + userAttribute
                               + metadata)
            + unknown))!

        let trimmed = upload.trimmedPayload(keeping: [1, 2])!

        XCTAssertEqual(FirebaseWire.serialized(trimmed),
                       FirebaseWire.batch(keptEvent + userAttribute + metadata) + unknown)
    }

    /// A modeled field that arrives with another wire type is not lost: it is kept as sent.
    func testTrimmedPayloadKeepsModeledFieldWithUnexpectedWireType() throws {
        let keptEvent = FirebaseWire.lengthDelimited(2,
            FirebaseWire.lengthDelimited(1, FirebaseWire.string(1, "value")
                                            + FirebaseWire.string(3, "not a number"))
            + FirebaseWire.string(2, "purchase"))
        let upload = try XCTUnwrap(FirebasePayloadDecoder.decode(payload: base64(
            FirebaseWire.batch(FirebaseWire.event("screen_view") + keptEvent))))

        let trimmed = upload.trimmedPayload(keeping: [1])!

        XCTAssertEqual(FirebaseWire.serialized(trimmed), FirebaseWire.batch(keptEvent))
    }

    /// A batch left with no kept item is omitted; the others keep their metadata.
    func testTrimmedPayloadOmitsBatchesWithoutKeptItems() throws {
        let first = FirebaseWire.batch(FirebaseWire.batchMetadata + FirebaseWire.event("a"))
        let secondMetadata = FirebaseWire.string(8, "ipados")
        let upload = FirebasePayloadDecoder.decode(payload: base64(
            first + FirebaseWire.batch(secondMetadata + FirebaseWire.event("b")
                                       + FirebaseWire.userAttribute("tier", "gold"))))!

        let trimmed = upload.trimmedPayload(keeping: [2])!

        let userAttribute = FirebaseWire.userAttribute("tier", "gold")
        XCTAssertEqual(try FirebasePayload(serializedBytes: FirebaseWire.serialized(trimmed)),
                       try FirebasePayload(serializedBytes: FirebaseWire.batch(
                           secondMetadata + userAttribute)))
    }

    /// A gzipped upload is trimmed to a gzipped payload, as the captured payload type says, with
    /// the header ingest's Firebase parser recognizes by its base64 prefix.
    func testTrimmedPayloadOfGzippedUploadIsGzipped() throws {
        let upload = FirebasePayloadDecoder.decode(payload: FirebaseWire.gzippedBase64(
            FirebaseWire.batch(FirebaseWire.event("a") + FirebaseWire.event("b"))))!

        let trimmed = upload.trimmedPayload(keeping: [1])!

        XCTAssertTrue(trimmed.hasPrefix("H4sIAAA"))
        XCTAssertEqual(try FirebasePayload(serializedBytes: FirebaseWire.serialized(trimmed)),
                       try FirebasePayload(serializedBytes: FirebaseWire.batch(
                           FirebaseWire.event("b"))))
    }

    /// Malformed input is rejected instead of being read past its end.
    func testMalformedInputReturnsNil() {
        let event = FirebaseWire.event("a")
        let invalidUtf8Name = FirebaseWire.lengthDelimited(2, [0xff])
        let malformed: [String] = [
            "!!!not-base64!!!",
            Data([0x1f, 0x8b, 0x08, 0x00, 0x01]).base64EncodedString(),  // truncated gzip
            base64([0x0a, 0xff]),  // truncated varint length
            base64([0x0a, 0x05, 0x12]),  // length past the end
            base64([0x0b]),  // group wire type
            base64(FirebaseWire.batch([0x12, 0x03, 0x12, 0x05, 0x61])),  // event name past the end
            base64(FirebaseWire.batch(FirebaseWire.lengthDelimited(2, invalidUtf8Name))),
            base64(event + [0x08]),  // truncated top-level varint
        ]
        for payload in malformed {
            XCTAssertNil(FirebasePayloadDecoder.decode(payload: payload), payload)
        }
    }

    /// An upload with no events or user attributes decodes to no items, so the SDK samples it as
    /// one request.
    func testDecodeUploadWithoutItems() {
        XCTAssertEqual(FirebasePayloadDecoder.decode(payload: emptyEventsPayload)?.items.count, 0)
    }

    private func base64(_ bytes: [UInt8]) -> String {
        return Data(bytes).base64EncodedString()
    }

    // MARK: - buildSyntheticPayload Tests

    func testBuildSyntheticPayloadWithMultipleEvents() {
        let json = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: ["screen_view", "purchase"])
        XCTAssertNotNil(json)
        let parsed = try? JSONSerialization.jsonObject(with: json!.data(using: .utf8)!) as? [String: Any]
        let events = parsed?["events"] as? [[String: String]]
        XCTAssertEqual(events?.count, 2)
        XCTAssertEqual(events?[0]["event_name"], "screen_view")
        XCTAssertEqual(events?[1]["event_name"], "purchase")
    }

    func testBuildSyntheticPayloadWithSingleEvent() {
        let json = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: ["add_to_cart"])
        XCTAssertNotNil(json)
        let parsed = try? JSONSerialization.jsonObject(with: json!.data(using: .utf8)!) as? [String: Any]
        let events = parsed?["events"] as? [[String: String]]
        XCTAssertEqual(events?.count, 1)
        XCTAssertEqual(events?[0]["event_name"], "add_to_cart")
    }

    func testBuildSyntheticPayloadEscapesSpecialCharacters() {
        let json = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: ["test\"event", "back\\slash"])
        XCTAssertNotNil(json)
        let data = json!.data(using: .utf8)!
        let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let events = parsed?["events"] as? [[String: String]]
        XCTAssertEqual(events?[0]["event_name"], "test\"event")
        XCTAssertEqual(events?[1]["event_name"], "back\\slash")
    }

    /// Items without an event name are matched against a payload with no event names.
    func testBuildSyntheticPayloadWithNoEventNames() {
        let json = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: [])
        XCTAssertEqual(json, "{\"events\":[]}")
    }

    func testBuildSyntheticPayloadIsValidJSON() {
        let json = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: ["screen_view", "purchase"])
        XCTAssertNotNil(json)
        let data = json!.data(using: .utf8)!
        let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertNotNil(parsed)
        let events = parsed?["events"] as? [[String: String]]
        XCTAssertNotNil(events)
        XCTAssertEqual(events?.count, 2)
        XCTAssertEqual(events?[0]["event_name"], "screen_view")
        XCTAssertEqual(events?[1]["event_name"], "purchase")
    }

    // MARK: - Benchmarks

    func testPerformanceSmallPayload() {
        measure {
            _ = FirebasePayloadDecoder.decode(payload: smallPayload)
        }
    }

    func testPerformanceLargePayload() {
        measure {
            _ = FirebasePayloadDecoder.decode(payload: largePayload)
        }
    }

    func testPerformanceGzipCompressedPayload() {
        measure {
            _ = FirebasePayloadDecoder.decode(payload: smallGzippedPayload)
        }
    }

    /// Measures decoding, per-item synthetic payloads and trimming of one upload together.
    func testPerformanceEndToEnd() {
        measure {
            if let upload = FirebasePayloadDecoder.decode(payload: smallPayload) {
                for item in upload.items {
                    _ = FirebasePayloadDecoder.buildSyntheticPayload(eventNames: [item.eventName!])
                }
                _ = upload.trimmedPayload(keeping: [0])
            }
        }
    }
}
