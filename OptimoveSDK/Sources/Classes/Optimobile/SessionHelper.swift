//  Copyright © 2022 Optimove. All rights reserved.

import Foundation
import UIKit

class SessionHelper {
    private var startNewSession: Bool
    private var becameInactiveAt: Date?
    // Runs on the main queue, where the lifecycle notifications arrive, so the timeout and the
    // lifecycle handlers never touch this state at the same time.
    private var sessionIdleTimer: DispatchWorkItem?
    private var bgTask: UIBackgroundTaskIdentifier
    private var sessionIdleTimeout: UInt
    private let trackBackground: (Date, @escaping SyncCompletedBlock) -> Void
    private let trackForeground: () -> Void
    private let checkNotificationEnablement: () -> Void

    init(sessionIdleTimeout: UInt,
         trackForeground: @escaping () -> Void = { Optimobile.trackEvent(eventType: OptimobileEvent.STATS_FOREGROUND, properties: nil) },
         checkNotificationEnablement: @escaping () -> Void = { Optimobile.reportNotificationEnablementIfChanged() },
         trackBackground: @escaping (Date, @escaping SyncCompletedBlock) -> Void = { date, done in
             Optimobile.trackEvent(eventType: OptimobileEvent.STATS_BACKGROUND.rawValue,
                                   atTime: date,
                                   properties: nil,
                                   immediateFlush: true,
                                   onSyncComplete: done)
         }) {
        startNewSession = true
        sessionIdleTimer = nil
        bgTask = UIBackgroundTaskIdentifier.invalid
        becameInactiveAt = nil
        self.sessionIdleTimeout = sessionIdleTimeout
        self.trackBackground = trackBackground
        self.trackForeground = trackForeground
        self.checkNotificationEnablement = checkNotificationEnablement
    }

    func initialize() {
        registerListeners()
        // The SDK may be configured after the app's first foreground, so don't wait for the next one.
        checkNotificationEnablement()
    }

    private func registerListeners() {
        NotificationCenter.default.addObserver(self, selector: #selector(appBecameActive), name: UIApplication.didBecomeActiveNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(appBecameInactive), name: UIApplication.willResignActiveNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(appBecameBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate), name: UIApplication.willTerminateNotification, object: nil)
    }

    // MARK: App lifecycle delegates

    @objc private func appBecameActive() {
        checkNotificationEnablement()

        if startNewSession {
            trackForeground()
            startNewSession = false
            return
        }

        if sessionIdleTimer != nil {
            sessionIdleTimer?.cancel()
            sessionIdleTimer = nil
        }

        if bgTask != UIBackgroundTaskIdentifier.invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = UIBackgroundTaskIdentifier.invalid
        }
    }

    @objc private func appBecameInactive() {
        becameInactiveAt = Date()

        sessionIdleTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.sessionDidEnd()
        }
        sessionIdleTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(Int(sessionIdleTimeout)), execute: timer)
    }

    @objc private func appBecameBackground() {
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "ksession", expirationHandler: {
            UIApplication.shared.endBackgroundTask(self.bgTask)
            self.bgTask = UIBackgroundTaskIdentifier.invalid
        })

        if becameInactiveAt == nil {
            becameInactiveAt = Date()
        }
    }

    @objc private func appWillTerminate() {
        if becameInactiveAt == nil {
            becameInactiveAt = Date()
        }

        if sessionIdleTimer != nil {
            sessionIdleTimer?.cancel()
            sessionDidEnd()
        }
    }

    func sessionDidEnd() {
        guard let sessionEndTime = becameInactiveAt else {
            return
        }
        
        startNewSession = true
        sessionIdleTimer = nil
        
        trackBackground(sessionEndTime) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.becameInactiveAt = nil
                
                if self.bgTask != UIBackgroundTaskIdentifier.invalid {
                    UIApplication.shared.endBackgroundTask(self.bgTask)
                    self.bgTask = UIBackgroundTaskIdentifier.invalid
                }
            }
        }
    }
}

#if DEBUG
extension SessionHelper {
    func setBecameInactiveAtForTest(_ date: Date) {
        becameInactiveAt = date
    }
}
#endif
