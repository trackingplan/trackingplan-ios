//
//  BaseInstrumentedTest.swift
//  TrackingplanTests
//
//  Copyright (c) 2026 Trackingplan
//
//  Base test class with shared setup, teardown, and helper methods.
//

import XCTest
import TrackingplanShared
@testable import Trackingplan

class BaseInstrumentedTest: XCTestCase {

    static let testTpId = "TP000000"
    static let testEnvironment = "PRODUCTION"

    var logger: TrackingplanShared.TestLogger!
    var fakeTime: TrackingplanShared.TestTimeProvider!

    override func setUp() {
        super.setUp()

        logger = TrackingplanShared.TestLogger(maxSize: 20)
        TrackingplanManager.logger.addLogger(logger)
        TrackingplanManager.logger.enableLogging()

        fakeTime = TrackingplanShared.TestTimeProvider()
        TrackingplanShared.ServiceLocator.shared.setTimeProvider(provider: fakeTime)

        clearStorage()
    }

    override func tearDown() {
        stopTrackingplan()
        TrackingplanManager.logger.removeLogger(logger)
        TrackingplanShared.ServiceLocator.shared.reset()
        Self.removeSdkPreferences()
        super.tearDown()
    }

    /// The test process has no bundle, so the SDK's preferences land in the simulator-wide
    /// domains, where every app on that simulator reads them through its own suites. Removing
    /// them keeps test values (such as a disabled tracking state) out of apps run there later.
    static func removeSdkPreferences() {
        for name in ["com.trackingplan.sdk", "com.trackingplan.sdk.cache",
                     "com.trackingplan.sdk.ignore_sampling"] {
            UserDefaults.standard.removePersistentDomain(forName: name)
        }
    }

    // MARK: - Helpers

    func startTrackingplan(
        tpId: String = testTpId,
        environment: String = testEnvironment,
        fakeSampling: Bool = true,
        dryRun: Bool = true,
        regressionTesting: Bool = false
    ) {
        // Pre-populate cache before initialize to avoid network downloads in tests
        if fakeSampling {
            let storage = try! TrackingplanShared.Storage.companion.create(tpId: tpId, environment: environment)
            try? storage.ingestConfigCache.save(jsonContent: "{\"sample_rate\": 1}")
            // Also set tracking enabled since sample_rate: 1 means tracking should be enabled
            storage.saveTrackingEnabled(enabled: true)
        }

        var tags = ["tag1": "value1"]
        if regressionTesting {
            tags["test_session_name"] = "session"
            tags["test_title"] = "title"
        }

        let instance = Trackingplan.initialize(
            tpId: tpId,
            environment: environment,
            tags: tags,
            debug: true,
            dryRun: dryRun,
            regressionTesting: regressionTesting
        )

        XCTAssertNotNil(instance, "Trackingplan should initialize successfully")

        // Wait for async initialization to complete on the serial queue
        instance?.serialQueue.sync {}
    }

    func stopTrackingplan() {
        if let instance = TrackingplanManager.sharedInstance.mainInstance {
            instance.stop()
            // Wait for async shutdown to complete on the serial queue
            instance.serialQueue.sync {}
        }
        TrackingplanManager.sharedInstance.mainInstance = nil
    }

    func clearStorage(tpId: String = testTpId, environment: String = testEnvironment) {
        // storage.clear() also clears the ingestConfigCache
        let storage = try! TrackingplanShared.Storage.companion.create(tpId: tpId, environment: environment)
        storage.clear()

        // Clear storage for other common test configurations (also clears their caches)
        let storage2 = try! TrackingplanShared.Storage.companion.create(tpId: "TP873633", environment: "PRODUCTION")
        storage2.clear()
        let storage3 = try! TrackingplanShared.Storage.companion.create(tpId: "TP873633", environment: "preproduction")
        storage3.clear()

        TrackingplanInstance.ignoringSamplingDefaults?.removeObject(
            forKey: TrackingplanInstance.ignoringSamplingSessionIdKey)
    }

    func createFakeRequest() -> URLRequest {
        let url = URL(string: "https://api.amplitude.com/batch")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        return request
    }

    func processFakeRequestAndFlush() {
        guard let instance = TrackingplanManager.sharedInstance.mainInstance else {
            XCTFail("Trackingplan not initialized")
            return
        }

        instance.processRequest(createFakeRequest())
        instance.flushQueue()
        // Drain the SDK serial queue so DEBUG logs (e.g. Batch:) are emitted before assertions.
        instance.serialQueue.sync {}
    }
}
