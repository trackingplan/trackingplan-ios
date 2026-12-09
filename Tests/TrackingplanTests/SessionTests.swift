//
//  SessionTests.swift
//  TrackingplanTests
//
//  Port of Android SessionInstrumentedTest to iOS.
//

import XCTest
import TrackingplanShared
@testable import Trackingplan

final class SessionTests: BaseInstrumentedTest {

    // Regression testing refuses the PRODUCTION environment.
    static let devEnvironment = "dev"

    // MARK: - Tests

    func test_given_SdkWasNeverExecutedBefore_when_SdkStarts_then_NewSessionStarted() throws {
        // Given - First time execution
        let instanceBeforeInit = TrackingplanManager.sharedInstance.mainInstance
        XCTAssertNil(instanceBeforeInit, "No instance should exist before init")

        // When
        logger.expectExactMessage(message: "Previous session expired or doesn't exist. Creating a new session...")
        logger.expectMessageStartsWith(prefix: "New session started")
        startTrackingplan()

        let instanceAfterInit = TrackingplanManager.sharedInstance.mainInstance
        let sessionAfterInit = instanceAfterInit?.currentSession

        // Then
        XCTAssertNotNil(instanceAfterInit, "Instance should exist after init")
        XCTAssertNotNil(sessionAfterInit, "Session should exist after init")
        XCTAssertFalse(sessionAfterInit?.sessionId.isEmpty ?? true, "Session ID should not be empty")
        XCTAssertTrue(sessionAfterInit?.trackingEnabled ?? false, "Tracking should be enabled")

        try logger.assertExpectationsMatch()
    }

    func test_given_SessionWithActivity5MinutesAgo_when_SdkStarts_then_KeepSession() throws {
        // Given
        startTrackingplan()
        let previousSessionId = TrackingplanManager.sharedInstance.mainInstance?.currentSession?.sessionId
        stopTrackingplan()
        fakeTime.advanceTime(ms: 5 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        logger.reset()
        logger.expectMessageStartsWith(prefix: "Session resumed")
        startTrackingplan()
        let currentSessionId = TrackingplanManager.sharedInstance.mainInstance?.currentSession?.sessionId

        // Then
        XCTAssertEqual(previousSessionId, currentSessionId, "Session should be the same")
        try logger.assertExpectationsMatch()
    }

    func test_given_SessionWithActivity30MinutesAgo_when_SdkStarts_then_CreateNewSession() throws {
        // Given
        startTrackingplan()
        let previousSessionId = TrackingplanManager.sharedInstance.mainInstance?.currentSession?.sessionId
        stopTrackingplan()
        fakeTime.advanceTime(ms: 30 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        logger.reset()
        logger.expectExactMessage(message: "Previous ingest config found and is still valid")
        logger.expectMessageStartsWith(prefix: "New session started")
        startTrackingplan()
        let currentSessionId = TrackingplanManager.sharedInstance.mainInstance?.currentSession?.sessionId
        stopTrackingplan()

        // Then
        XCTAssertNotEqual(previousSessionId, currentSessionId, "Session should be different")
        try logger.assertExpectationsMatch()
    }

    /// Regression testing ignores sampling even when a still-valid cached config sampled the
    /// device out.
    func test_given_CachedSampledOut_when_StartsIgnoringSampling_then_Tracks() throws {
        // Given
        try saveSampledOutConfig()

        // When
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)

        // Then
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertTrue(session?.trackingEnabled ?? false, "Tracking should be enabled")
        XCTAssertEqual(session?.samplingRate, 1)
    }

    /// A session sampled out before regression testing started is replaced instead of resumed.
    func test_given_SampledOutSession_when_StartsIgnoringSampling_then_NewSession() throws {
        // Given
        try saveSampledOutConfig()
        startTrackingplan(environment: Self.devEnvironment, fakeSampling: false)
        let previousSession = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertFalse(previousSession?.trackingEnabled ?? true)
        stopTrackingplan()
        fakeTime.advanceTime(ms: 5 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)

        // Then
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertNotEqual(session?.sessionId, previousSession?.sessionId)
        XCTAssertTrue(session?.trackingEnabled ?? false, "Tracking should be enabled")
        XCTAssertEqual(session?.samplingRate, 1)
    }

    /// A run that samples neither resumes the session of a run that ignored sampling nor inherits
    /// its tracking decision.
    func test_given_SessionIgnoringSampling_when_StartsSampling_then_CachedDecision() throws {
        // Given
        try saveSampledOutConfig()
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)
        let previousSession = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        stopTrackingplan()
        fakeTime.advanceTime(ms: 5 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        startTrackingplan(environment: Self.devEnvironment, fakeSampling: false)

        // Then
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertNotEqual(session?.sessionId, previousSession?.sessionId)
        XCTAssertFalse(session?.trackingEnabled ?? true, "Tracking should follow the cache")
        XCTAssertEqual(session?.samplingRate, 0)
    }

    /// A run that samples does not resume the session of a run that ignored sampling even when both
    /// apply rate 1, since the sampling decision was never made for that session.
    func test_given_SessionIgnoringSampling_when_StartsSamplingAtRate1_then_NewSession() throws {
        // Given
        let storage = try TrackingplanShared.Storage.companion.create(
            tpId: Self.testTpId, environment: Self.devEnvironment)
        try storage.ingestConfigCache.save(jsonContent: "{\"sample_rate\": 1}")
        storage.saveTrackingEnabled(enabled: true)
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)
        let previousSession = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        stopTrackingplan()
        fakeTime.advanceTime(ms: 5 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        startTrackingplan(environment: Self.devEnvironment, fakeSampling: false)

        // Then
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertNotEqual(session?.sessionId, previousSession?.sessionId)
        XCTAssertTrue(session?.trackingEnabled ?? false, "Tracking should follow the cache")
        XCTAssertEqual(session?.samplingRate, 1)
    }

    /// A run that ignores sampling resumes the session of a previous run that also ignored it.
    func test_given_SessionIgnoringSampling_when_StartsIgnoringSampling_then_KeepSession() throws {
        // Given
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)
        let previousSession = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        stopTrackingplan()
        fakeTime.advanceTime(ms: 5 * TrackingplanShared.TimeProviderCompanion.shared.MINUTE)

        // When
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)

        // Then
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession
        XCTAssertEqual(session?.sessionId, previousSession?.sessionId)
    }

    /// Ignoring sampling never caches a rate-1 config, which later sampled runs would reuse.
    func test_given_NoCachedConfig_when_StartsIgnoringSampling_then_NothingCached() throws {
        // When
        startTrackingplan(
            environment: Self.devEnvironment, fakeSampling: false, regressionTesting: true)
        stopTrackingplan()

        // Then
        let storage = try TrackingplanShared.Storage.companion.create(
            tpId: Self.testTpId, environment: Self.devEnvironment)
        XCTAssertNil(storage.ingestConfigCache.loadIfValid(), "No ingest config should be cached")
    }

    private func saveSampledOutConfig() throws {
        let storage = try TrackingplanShared.Storage.companion.create(
            tpId: Self.testTpId, environment: Self.devEnvironment)
        try storage.ingestConfigCache.save(jsonContent: "{\"sample_rate\": 0}")
        storage.saveTrackingEnabled(enabled: false)
        XCTAssertNotNil(storage.ingestConfigCache.loadIfValid())
    }

    /// After an environment change, the still-valid cached config decides tracking with the new
    /// environment's rate instead of leaving it disabled.
    func test_given_EnvironmentChanged_when_SdkStartsWithCachedConfig_then_TrackingEnabled() throws {
        // Given: a cached config (rate 1) downloaded while running in another environment
        startTrackingplan(environment: "STAGING")
        stopTrackingplan()

        // When: the SDK starts in a new environment, reusing that cache
        logger.reset()
        logger.expectExactMessage(message: "Previous ingest config found and is still valid")
        logger.expectExactMessage(message: "Tracking enabled recomputed for environment: true")
        logger.expectMessageStartsWith(prefix: "New session started")
        startTrackingplan(fakeSampling: false)
        let session = TrackingplanManager.sharedInstance.mainInstance?.currentSession

        // Then
        XCTAssertTrue(session?.trackingEnabled ?? false, "Tracking should be enabled")
        try logger.assertExpectationsMatch()
    }
}
