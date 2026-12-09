//
//  FirebaseInstrumentedTests.swift
//  TrackingplanTests
//
//  End-to-end tests for Firebase Analytics (googleanalyticsfirebase) request processing.
//  Verifies the full iOS pipeline: URLRequest with gzipped protobuf → FirebasePayloadDecoder
//  → per-event adaptive sampling → batch of trimmed uploads with correct sampling_rate.
//

import XCTest
import TrackingplanShared
@testable import Trackingplan

final class FirebaseInstrumentedTests: BaseInstrumentedTest {

    // MARK: - Tests

    func test_given_AdaptiveSamplingForFirebase_when_PurchaseEventProcessed_then_AdaptiveSamplingApplied() throws {
        // Given - Pre-populate cache with adaptive sampling config for Firebase.
        // Using event sample_rate=1 to ensure deterministic rescue probability (1.0)
        // for unsampled sessions, matching the pattern used by the Amplitude test.
        let storage = try! TrackingplanShared.Storage.companion.create(tpId: Self.testTpId, environment: Self.testEnvironment)
        let configJson = """
            {
                "sample_rate": 100,
                "options": {
                    "useAdaptiveSampling": true,
                    "adaptiveSamplingPatterns": [{"provider": "googleanalyticsfirebase", "match": {"event_name": "purchase"}, "sample_rate": 1}]
                }
            }
            """
        try? storage.ingestConfigCache.save(jsonContent: configJson)

        startTrackingplan(fakeSampling: false)

        guard let instance = TrackingplanManager.sharedInstance.mainInstance else {
            XCTFail("Trackingplan instance should exist")
            return
        }

        // When - Process Firebase request with a "purchase" event (gzipped protobuf body)
        logger.reset()
        logger.expectExactMessage(message: "Processing request POST https://app-measurement.com/a")
        logger.expectMessageStartingWithAndContaining(prefix: "Batch:", contains: [
            "\"endpoint\":\"https:\\/\\/app-measurement.com\\/a\"",
            "\"sampling_rate\":1",
            "\"adaptive_sampling_mode\":\"ADAPTIVE\\/EVENT_DICE\\/EVENT_MATCHED\""
        ])

        instance.processRequest(createFakeFirebaseRequest(eventNames: ["purchase"]))
        instance.flushQueue()
        // flushQueue gives up after 5s; draining the serial queue waits until the Batch: log
        // is emitted, however slow the runner is.
        instance.serialQueue.sync {}

        // Then
        try logger.assertExpectationsMatch()

        XCTAssertFalse(
            logger.containsExactMessage(msg: "Unknown destination. Ignoring request"),
            "Firebase request should be matched to googleanalyticsfirebase provider"
        )
    }

    /// An unsampled session rescues only the event its pattern matches: the unrelated events and
    /// the user attributes of the same upload are dropped instead of riding along at its rate.
    func test_given_UnsampledSession_when_UploadHasOneMatchingEvent_then_OnlyItSent() throws {
        startWithSampling(sessionSampled: false, patterns: [("purchase", 1)])

        let tracks = processAndCaptureTracks(upload: FirebaseWire.batch(
            FirebaseWire.batchMetadata
                + FirebaseWire.event("screen_view")
                + FirebaseWire.event("purchase")
                + FirebaseWire.event("login")
                + FirebaseWire.userAttribute("tier", "gold")))

        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks.first?.eventNames, ["purchase"])
        XCTAssertEqual(tracks.first?.hasUserAttributes, false)
        XCTAssertEqual(tracks.first?.samplingRate, 1)
        XCTAssertEqual(tracks.first?.samplingMode, "ADAPTIVE/EVENT_DICE/EVENT_MATCHED")
    }

    /// A sampled session reports the matching event at the pattern's rate and everything else in
    /// the upload, user attributes included, at the session rate.
    func test_given_SampledSession_when_UploadHasOneMatchingEvent_then_SplitByRate() throws {
        startWithSampling(sessionSampled: true, patterns: [("purchase", 10)])

        let tracks = processAndCaptureTracks(upload: FirebaseWire.batch(
            FirebaseWire.batchMetadata
                + FirebaseWire.event("screen_view")
                + FirebaseWire.event("purchase")
                + FirebaseWire.event("login")
                + FirebaseWire.userAttribute("tier", "gold")))

        XCTAssertEqual(tracks.count, 2)
        let matched = tracks.first { $0.samplingRate == 10 }
        XCTAssertEqual(matched?.eventNames, ["purchase"])
        XCTAssertEqual(matched?.hasUserAttributes, false)
        XCTAssertEqual(matched?.samplingMode, "ADAPTIVE/DEFAULT_DICE/EVENT_MATCHED")
        let rest = tracks.first { $0.samplingRate == 100 }
        XCTAssertEqual(rest?.eventNames, ["screen_view", "login"])
        XCTAssertEqual(rest?.hasUserAttributes, true)
        XCTAssertEqual(rest?.samplingMode, "ADAPTIVE/DEFAULT_DICE/EVENT_NOT_MATCHED")
    }

    /// Patterns with different rates send one track per rate.
    func test_given_TwoPatternsWithDifferentRates_when_BothMatch_then_OneTrackPerRate() throws {
        startWithSampling(sessionSampled: true, patterns: [("purchase", 1), ("login", 10)])

        let tracks = processAndCaptureTracks(upload: FirebaseWire.batch(
            FirebaseWire.batchMetadata
                + FirebaseWire.event("screen_view")
                + FirebaseWire.event("purchase")
                + FirebaseWire.event("login")))

        let eventsByRate = Dictionary(
            uniqueKeysWithValues: tracks.map { ($0.samplingRate, $0.eventNames) })
        XCTAssertEqual(eventsByRate, [1: ["purchase"], 10: ["login"], 100: ["screen_view"]])
    }

    /// An upload whose items all get the same decision is sent exactly as it was captured.
    func test_given_SampledSession_when_NoEventMatches_then_OriginalPayloadSent() throws {
        startWithSampling(sessionSampled: true, patterns: [("purchase", 1)])
        let upload = FirebaseWire.batch(
            FirebaseWire.batchMetadata
                + FirebaseWire.event("screen_view")
                + FirebaseWire.userAttribute("tier", "gold"))
        let request = createFirebaseRequest(body: try Data(upload).gzipped())

        let tracks = processAndCaptureTracks(request: request)

        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks.first?.postPayload, request.httpBody?.base64EncodedString())
        XCTAssertEqual(tracks.first?.samplingRate, 100)
    }

    // MARK: - Helpers

    private struct CapturedTrack {
        let postPayload: String
        let samplingRate: Int?
        let samplingMode: String?
        let eventNames: [String]
        let hasUserAttributes: Bool
    }

    /// Collects the tracks of every batch the SDK logs.
    private final class BatchCapture: NSObject, TrackingplanShared.Logger {
        private(set) var tracks: [[String: Any]] = []

        func d(msg: String) {
            guard msg.hasPrefix("Batch: "),
                  let data = msg.dropFirst("Batch: ".count).data(using: .utf8),
                  let batch = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else { return }
            tracks.append(contentsOf: batch)
        }

        func e(msg: String) {}
        func i(msg: String) {}
        func v(msg: String) {}
        func w(msg: String) {}
    }

    /// Starts the SDK with a session rate of 100, the given sampling decision for the session,
    /// and one Firebase pattern per (event name, rate).
    private func startWithSampling(sessionSampled: Bool, patterns: [(String, Int)]) {
        let storage = try! TrackingplanShared.Storage.companion.create(
            tpId: Self.testTpId, environment: Self.testEnvironment)
        let patternsJson = patterns.map { name, rate in
            "{\"provider\": \"googleanalyticsfirebase\", "
                + "\"match\": {\"event_name\": \"\(name)\"}, \"sample_rate\": \(rate)}"
        }.joined(separator: ", ")
        try? storage.ingestConfigCache.save(jsonContent: """
            {"sample_rate": 100, "options": {"useAdaptiveSampling": true,
             "adaptiveSamplingPatterns": [\(patternsJson)]}}
            """)
        storage.saveTrackingEnabled(enabled: sessionSampled)
        startTrackingplan(fakeSampling: false)
        XCTAssertEqual(
            TrackingplanManager.sharedInstance.mainInstance?.currentSession?.trackingEnabled,
            sessionSampled)
    }

    private func processAndCaptureTracks(upload: [UInt8]) -> [CapturedTrack] {
        let body = try! Data(upload).gzipped()
        return processAndCaptureTracks(request: createFirebaseRequest(body: body))
    }

    private func processAndCaptureTracks(request: URLRequest) -> [CapturedTrack] {
        let capture = BatchCapture()
        TrackingplanManager.logger.addLogger(capture)
        defer { TrackingplanManager.logger.removeLogger(capture) }

        let instance = TrackingplanManager.sharedInstance.mainInstance!
        instance.processRequest(request)
        instance.flushQueue()
        instance.serialQueue.sync {}

        return capture.tracks.map { track in
            let request = track["request"] as! [String: Any]
            let postPayload = request["post_payload"] as! String
            let upload = try! FirebasePayload(serializedBytes: FirebaseWire.serialized(postPayload))
            return CapturedTrack(
                postPayload: postPayload,
                samplingRate: track["sampling_rate"] as? Int,
                samplingMode: track["adaptive_sampling_mode"] as? String,
                eventNames: upload.data.flatMap { $0.events.map(\.eventName) },
                hasUserAttributes: upload.data.contains { !$0.userAttributes.isEmpty })
        }
    }

    private func createFirebaseRequest(body: Data) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://app-measurement.com/a")!)
        request.httpMethod = "POST"
        request.httpBody = body
        return request
    }

    private func createFakeFirebaseRequest(eventNames: [String]) -> URLRequest {
        var events = [FirebaseEvent]()
        for name in eventNames {
            var event = FirebaseEvent()
            event.eventName = name
            events.append(event)
        }

        var batch = FirebaseBatch()
        batch.events = events
        // Setting appVersion (proto field 16) produces tag byte 0x82 in the
        // serialized protobuf. This byte is an invalid UTF-8 continuation byte,
        // which forces getStringFromHttpBody() to base64-encode the gzipped data
        // instead of returning it as a UTF-8 string — matching real-world behavior
        // where Firebase payloads contain binary metadata fields.
        batch.appVersion = "1.0"

        var payload = FirebasePayload()
        payload.data = [batch]

        let protobufData = try! payload.serializedData()
        let gzippedData = try! protobufData.gzipped()

        let url = URL(string: "https://app-measurement.com/a")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = gzippedData
        return request
    }
}
