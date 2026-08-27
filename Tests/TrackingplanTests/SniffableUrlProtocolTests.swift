//
//  SniffableUrlProtocolTests.swift
//  TrackingplanTests
//
//  The URL loading system probes canInit(with request:) several times per request
//  through the URL cache's equivalence checks, so only canInit(with task:) may sniff.
//

import XCTest
@testable import Trackingplan

private class SpySniffHandler: SniffableRequestHandler {
    private let lock = NSLock()
    private var requests: [URLRequest] = []

    // The URL loading system calls canInit on its own threads, so the spy is read from
    // the test thread while the capture path writes from another.
    var sniffedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    func sniffRequest(urlRequest: URLRequest) {
        lock.lock()
        requests.append(urlRequest)
        lock.unlock()
    }
}

final class SniffableUrlProtocolTests: XCTestCase {

    private var spy: SpySniffHandler!
    private var previousConfig: NetworkInterceptorConfig?

    override func setUp() {
        super.setUp()
        spy = SpySniffHandler()
        previousConfig = NetworkInterceptor.shared.config
        let sniffer = RequestSniffer(
            requestEvaluator: AnyHttpRequestEvaluator(),
            handlers: [spy]
        )
        NetworkInterceptor.shared.setup(
            config: NetworkInterceptorConfig(requestSniffers: [sniffer])
        )
    }

    override func tearDown() {
        NetworkInterceptor.shared.config = previousConfig
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeRequest(url: String = "https://analytics.example.com/event") -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// A session that names the protocol class directly rather than going through
    /// startRecording(), whose swizzle is a global toggle that other test classes also flip.
    private func makeInterceptingSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = [NetworkRequestSniffableUrlProtocol.self]
        return URLSession(configuration: configuration)
    }

    /// Drives a request through the URL loading system and returns once the load settled.
    /// The loads below target port 9 (discard), closed on the loopback interface, so the
    /// connection is refused at once and no server is needed: canInit runs before any bytes
    /// are exchanged.
    private func loadAndWait(_ request: URLRequest, through session: URLSession) {
        let refused = expectation(description: "connection refused")
        session.dataTask(with: request) { _, _, _ in refused.fulfill() }.resume()
        wait(for: [refused], timeout: 15)
    }

    private func capturedRequests(for url: String) -> [URLRequest] {
        spy.sniffedRequests.filter { $0.url?.absoluteString == url }
    }

    // MARK: - Tests

    /// A cache probe (request-based canInit) must not capture the request: the URL cache
    /// calls it once per side of every equivalence comparison, duplicating tracks.
    func test_given_Request_when_CanInitWithRequest_then_NothingSniffed() {
        _ = NetworkRequestSniffableUrlProtocol.canInit(with: makeRequest())

        XCTAssertTrue(spy.sniffedRequests.isEmpty)
    }

    /// The connection path (task-based canInit) captures the request exactly once and
    /// stays out of the loading (returns false).
    func test_given_Task_when_CanInitWithTask_then_SniffedOnce() {
        let task = URLSession.shared.dataTask(with: makeRequest())
        defer { task.cancel() }

        let claimed = NetworkRequestSniffableUrlProtocol.canInit(with: task)

        XCTAssertFalse(claimed)
        XCTAssertEqual(spy.sniffedRequests.count, 1)
        XCTAssertEqual(
            spy.sniffedRequests.first?.url?.absoluteString,
            "https://analytics.example.com/event"
        )
    }

    /// The URL loading system really does route protocol selection through the task
    /// overload — the assumption the capture path rests on — and a request driven through
    /// it end to end is captured exactly once.
    func test_given_UrlSessionLoad_when_ProtocolSelected_then_SniffedOnce() {
        let url = "http://127.0.0.1:9/collect?event=view"

        loadAndWait(makeRequest(url: url), through: makeInterceptingSession())

        XCTAssertEqual(capturedRequests(for: url).count, 1)
    }

    /// The payload survives the task hop. URLSession relocates an httpBody into a stream on
    /// the task's request, so the capture path must still recover it byte for byte through
    /// URLRequestFactory, the same conversion production uses before queueing a track.
    func test_given_RequestWithBody_when_CapturedFromTask_then_BodyIsComplete() throws {
        let url = "http://127.0.0.1:9/collect?event=purchase"
        let body = Data(#"{"event":"purchase","revenue":99.99}"#.utf8)
        var request = makeRequest(url: url)
        request.httpBody = body

        loadAndWait(request, through: makeInterceptingSession())

        let captured = capturedRequests(for: url)
        XCTAssertEqual(captured.count, 1)
        let queued = URLRequestFactory()
            .createURLRequest(originalUrlRequest: try XCTUnwrap(captured.first))
        XCTAssertEqual(queued.httpBody, body)
        XCTAssertNil(
            URLProtocol.property(forKey: "TrackingplanBodyIncomplete", in: queued)
        )
    }

    /// Same guarantee for the registerClass route, which is how the interceptor reaches
    /// URLSession.shared in production. registerClass/unregisterClass is a symmetric pair,
    /// unlike startRecording()'s swizzle toggle, so no global state leaks.
    func test_given_SharedSessionLoad_when_ProtocolRegistered_then_SniffedOnce() {
        URLProtocol.registerClass(NetworkRequestSniffableUrlProtocol.self)
        defer { URLProtocol.unregisterClass(NetworkRequestSniffableUrlProtocol.self) }
        let url = "http://127.0.0.1:9/collect?route=registered"

        loadAndWait(makeRequest(url: url), through: URLSession.shared)

        XCTAssertEqual(capturedRequests(for: url).count, 1)
    }
}
