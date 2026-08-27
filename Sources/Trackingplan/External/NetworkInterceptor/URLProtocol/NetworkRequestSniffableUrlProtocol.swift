//
//  NetworkRequestSniffableUrlProtocol.swift
//  NetworkInterceptor
//
//  Created by Kenneth Poon on 26/8/18.
//  Copyright © 2018 Kenneth Poon. All rights reserved.
//

import Foundation

class NetworkRequestSniffableUrlProtocol: URLProtocol {

    // The URL loading system consults this protocol through two entry points: once per
    // connection a task establishes, and once per URLRequest every time the URL cache
    // compares requests for equivalence (both sides of each comparison). Only the task
    // variant maps 1:1 to requests that reach the wire, so sniffing happens here. Each
    // redirect hop establishes its own connection and is captured as the separate request
    // it is.
    open override class func canInit(with task: URLSessionTask) -> Bool {
        guard let request = task.currentRequest else {
            return false
        }
        if NetworkInterceptor.shared.isRequestRedirectable(urlRequest: request) {
            return false
        }
        let headers = request.allHTTPHeaderFields
        if headers?.isEmpty == true {
            return false
        }
        if headers?["Refired"] == "true" {
            return false
        }
        NetworkInterceptor.shared.sniffRequest(urlRequest: request)
        return false
    }

    // Required because URLProtocol declares it abstract, and must stay side-effect free: the
    // cache probes described above would report one request as several.
    //
    // The trade-off is deliberate: a load path with no URLSessionTask is only ever consulted
    // here, so it goes uncaptured. That is NSURLConnection, deprecated since iOS 9.
    open override class func canInit(with request: URLRequest) -> Bool {
        return false
    }
}
