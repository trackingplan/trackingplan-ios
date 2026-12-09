//
//  Utils.swift
//
//
//  Created by José Padilla López on 10/7/24.
//

import Foundation
import UIKit

class Utils {
    
    static func startBackgroundTask(
        name: String,
        expirationHandler: (@Sendable () -> Void)? = nil
    ) -> UIBackgroundTaskIdentifier {
        
        // The identifier only exists once beginBackgroundTask returns, so the expiration handler
        // reaches it through a holder it can capture beforehand
        let taskIdHolder = BackgroundTaskIdentifierHolder()
        
        let taskId = UIApplication.shared.beginBackgroundTask(withName: name) {
            // This block is executed if the background task expires
            expirationHandler?()
            Utils.endBackgroundTask(taskIdHolder.taskId)
        }
        
        taskIdHolder.taskId = taskId
        
        return taskId
    }
    
    static func endBackgroundTask(_ taskId: UIBackgroundTaskIdentifier) {
        if taskId != .invalid {
            UIApplication.shared.endBackgroundTask(taskId)
        }
    }
}

// @unchecked Sendable rests on the lock: the expiration handler reads the identifier on the main
// thread while whichever thread started the task writes it
private final class BackgroundTaskIdentifierHolder: @unchecked Sendable {
    
    private let lock = NSLock()
    private var identifier: UIBackgroundTaskIdentifier = .invalid
    
    var taskId: UIBackgroundTaskIdentifier {
        get { lock.withLock { identifier } }
        set { lock.withLock { identifier = newValue } }
    }
}
