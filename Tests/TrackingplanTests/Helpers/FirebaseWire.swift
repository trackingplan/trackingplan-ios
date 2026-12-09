//
//  FirebaseWire.swift
//  TrackingplanTests
//
//  Copyright (c) 2026 Trackingplan
//
//  Builds Firebase Analytics uploads byte by byte, so tests can include fields the generated
//  Swift types do not model.
//

import Foundation
@testable import Trackingplan

enum FirebaseWire {

    static func varint(_ value: UInt64) -> [UInt8] {
        var remaining = value
        var bytes: [UInt8] = []
        while remaining >= 0x80 {
            bytes.append(UInt8(remaining & 0x7F) | 0x80)
            remaining >>= 7
        }
        bytes.append(UInt8(remaining))
        return bytes
    }

    static func lengthDelimited(_ field: Int, _ payload: [UInt8]) -> [UInt8] {
        return varint(UInt64(field << 3 | 2)) + varint(UInt64(payload.count)) + payload
    }

    static func string(_ field: Int, _ value: String) -> [UInt8] {
        return lengthDelimited(field, Array(value.utf8))
    }

    static func varintField(_ field: Int, _ value: UInt64) -> [UInt8] {
        return varint(UInt64(field << 3)) + varint(value)
    }

    static func doubleField(_ field: Int, _ value: Double) -> [UInt8] {
        let bits = value.bitPattern
        let littleEndian = (0..<8).map { UInt8(truncatingIfNeeded: bits >> ($0 * 8)) }
        return varint(UInt64(field << 3 | 1)) + littleEndian
    }

    /// An event as it appears inside a batch, with `contents` written before its name.
    static func event(_ name: String, contents: [UInt8] = []) -> [UInt8] {
        return lengthDelimited(2, contents + string(2, name))
    }

    /// A user attribute as it appears inside a batch.
    static func userAttribute(_ key: String, _ value: String) -> [UInt8] {
        return lengthDelimited(3, string(2, key) + string(3, value))
    }

    /// Batch metadata: platform and app version. The app version's tag byte is not valid UTF-8,
    /// so the SDK captures the gzipped body as base64, as it does with real uploads.
    static let batchMetadata = string(8, "ios") + string(16, "1.0")

    static func batch(_ contents: [UInt8]) -> [UInt8] {
        return lengthDelimited(1, contents)
    }

    static func gzippedBase64(_ upload: [UInt8]) -> String {
        return try! Data(upload).gzipped().base64EncodedString()
    }

    /// The serialized upload a base64 payload holds, gunzipped when it is gzipped.
    static func serialized(_ payload: String) -> [UInt8] {
        let data = Data(base64Encoded: payload)!
        return [UInt8](data.isGzipped ? try! data.gunzipped() : data)
    }
}
