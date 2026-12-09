//
//  TrackingplanTrack.swift
//  Trackingplan
//

import Foundation
import UIKit

class TrackingplanQueue {

    public static let sharedInstance = TrackingplanQueue()

    let storageQueue = DispatchQueue(label: "com.trackingplan.storage", attributes: .concurrent)
    let logger: TrackingPlanLogger

    private var _storage: [TrackingplanTrack]

    var storage: [TrackingplanTrack] {
        get {
            storageQueue.sync {
                return _storage
            }
        }
        set {
            storageQueue.async(flags: .barrier) {
                self._storage = newValue
            }
        }
    }

    private let semaphore = DispatchSemaphore(value: 1)

    init() {
        self._storage = [TrackingplanTrack]()
        logger = TrackingplanManager.logger
    }

    func taskCount() -> Int {
        return self.storage.count
    }

    func enqueue(_ element: TrackingplanTrack) -> Void {
        semaphore.wait()
        self.storage.append(element)
        semaphore.signal()
    }

    func retrieveRaw() -> [[String:Any]] {
        defer {
            semaphore.signal()
        }
        semaphore.wait()
        let tracks = storage.compactMap { $0.dictionary }
        storage.removeAll()
        return tracks
    }

    func cleanUp() {
        semaphore.wait()
        storage.removeAll()
        semaphore.signal()
    }
}


struct TrackingplanTrack: Encodable {

    let provider: String
    let request: TrackingplanTrackRequest?
    let context: TrackingplanTrackContext
    let tp_id: String
    let source_alias: String
    let environment: String
    let tags: Dictionary<String, String>?
    let ts: Int64
    let sdk: String
    let sdk_version: String
    let sampling_rate: Int?
    let adaptive_sampling_mode: String?
    let session_id: String
    let debug: Bool

    private enum CodingKeys: String, CodingKey {
        case provider, request, context, tp_id, source_alias, environment
        case tags, ts, sdk, sdk_version, sampling_rate, adaptive_sampling_mode, session_id, debug
    }

    init(request: TrackingplanTrackRequest, provider: String, sampleRate: Int?, samplingMode: String?, sessionId: String, config: TrackingplanConfig) {
        self.provider = provider
        self.request = request
        self.context = TrackingplanTrackContext()
        self.tp_id = config.tp_id
        self.source_alias = config.sourceAlias
        self.environment = config.environment
        self.ts = Int64(Date().timeIntervalSince1970 * 1000) // Assume that raw track is created when the request is intercepted
        self.sdk = TrackingplanManager.sdk
        self.sdk_version = TrackingplanManager.sdkVersion
        self.sampling_rate = sampleRate
        self.adaptive_sampling_mode = samplingMode
        self.session_id = sessionId
        self.debug = config.debug

        // Optional tags
        if !config.tags.isEmpty {
            self.tags = config.tags
        } else {
            self.tags = nil
        }
    }

    // Custom encoding to omit nil values (JSONEncoder includes null by default)
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(provider, forKey: .provider)
        try container.encodeIfPresent(request, forKey: .request)
        try container.encode(context, forKey: .context)
        try container.encode(tp_id, forKey: .tp_id)
        try container.encode(source_alias, forKey: .source_alias)
        try container.encode(environment, forKey: .environment)
        try container.encodeIfPresent(tags, forKey: .tags)
        try container.encode(ts, forKey: .ts)
        try container.encode(sdk, forKey: .sdk)
        try container.encode(sdk_version, forKey: .sdk_version)
        // Note: If sampling_rate is nil, it's intentionally omitted to signal a bug in the SDK.
        // Ingest will log this case and use a default value of 1.
        try container.encodeIfPresent(sampling_rate, forKey: .sampling_rate)
        try container.encodeIfPresent(adaptive_sampling_mode, forKey: .adaptive_sampling_mode)
        try container.encode(session_id, forKey: .session_id)
        try container.encode(debug, forKey: .debug)
    }
}

struct TrackingplanTrackContext: Codable {

    let app_version: String
    let app_name: String
    let app_build_number: String
    let language: String
    let platform: String
    let device: String

    init() {
        self.app_version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
        self.app_name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String
        self.app_build_number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
        self.language = Locale.preferredLanguages.first ?? "unknown"
        self.platform = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"

        if ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == nil {
            self.device = UIDevice.current.name
        } else {
            self.device = "\(UIDevice.current.name) (simulator)"
        }
    }
}

struct TrackingplanTrackRequest: Codable {

    public enum RequestDataType: String, Codable {
        case string
        case gzip_base64
        case unknown
    }

    let endpoint: String
    let method: String?
    let post_payload: String?
    var post_payload_type: String = RequestDataType.string.rawValue
    let request_id: String
    // Only set to true when the request couldn't read the body
    let isBodyIncomplete: Bool?

    init(urlRequest: URLRequest) {
        // The original provider endpoint URL
        self.endpoint = urlRequest.url!.absoluteString
        // The request method. It’s not just POST & GET, but the info needed to inform the parsers how to decode the payload within that provider, e.g. Beacon.
        self.method = urlRequest.httpMethod!
        // The payload, in its original form. If it’s a POST request, the raw payload, if it’s a GET, the querystring (are there other ways?).
        let requestHttpBody = urlRequest.getHttpBody()
        self.post_payload = requestHttpBody?.body
        self.post_payload_type =  requestHttpBody?.dataType.rawValue ?? RequestDataType.string.rawValue
        self.request_id = UUID().uuidString.lowercased()
        self.isBodyIncomplete = URLProtocol.property(forKey: "TrackingplanBodyIncomplete", in: urlRequest) != nil ? true : nil
    }

    /// A copy of `request` carrying another payload, as a request of its own.
    init(copying request: TrackingplanTrackRequest, postPayload: String) {
        self.endpoint = request.endpoint
        self.method = request.method
        self.post_payload = postPayload
        self.post_payload_type = request.post_payload_type
        self.request_id = UUID().uuidString.lowercased()
        self.isBodyIncomplete = request.isBodyIncomplete
    }

    // Used to create Trackingplan events
    init?(eventName: String) {
        let jsonObject: [String: String] = ["event_name": eventName]
        if let jsonData = try? JSONSerialization.data(withJSONObject: jsonObject, options: []),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            self.post_payload = jsonString
            self.post_payload_type = RequestDataType.string.rawValue
        } else {
            return nil
        }
        self.endpoint = "TRACKINGPLAN"
        self.method = "POST"
        self.request_id = UUID().uuidString.lowercased()
        self.isBodyIncomplete = nil
    }
}
