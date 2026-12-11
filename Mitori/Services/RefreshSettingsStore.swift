//
//  RefreshSettingsStore.swift
//  Mitori
//
//  Created by @Zach677 on 2026/06/12.
//

import Foundation

// Stateless wrapper over UserDefaults, which is itself thread-safe.
final class RefreshSettingsStore: @unchecked Sendable {
    // Apple may rate-limit or flag accounts that are probed too often,
    // so intervals below this floor are never honored.
    static let minimumInterval: TimeInterval = 15 * 60
    static let defaultInterval: TimeInterval = 60 * 60

    private enum Keys {
        static let isAutoRefreshEnabled = "autoRefresh.enabled"
        static let autoRefreshInterval = "autoRefresh.interval"
        static let refreshOnWakeEnabled = "autoRefresh.refreshOnWake"
        static let refreshOnOpenEnabled = "autoRefresh.refreshOnOpen"
        static let isPersonalInformationHidden = "privacy.hidePersonalInformation"
        static let hidesDockIconWhenClosed = "window.hideDockIconWhenClosed"
        static let activeAccountID = "passStack.activeAccountID"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isAutoRefreshEnabled: Bool {
        get { defaults.bool(forKey: Keys.isAutoRefreshEnabled) }
        set { defaults.set(newValue, forKey: Keys.isAutoRefreshEnabled) }
    }

    var autoRefreshInterval: TimeInterval {
        get {
            let stored = defaults.double(forKey: Keys.autoRefreshInterval)
            guard stored > 0 else { return Self.defaultInterval }
            return max(stored, Self.minimumInterval)
        }
        set { defaults.set(max(newValue, Self.minimumInterval), forKey: Keys.autoRefreshInterval) }
    }

    var refreshOnWakeEnabled: Bool {
        get { (defaults.object(forKey: Keys.refreshOnWakeEnabled) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Keys.refreshOnWakeEnabled) }
    }

    var refreshOnOpenEnabled: Bool {
        get { defaults.bool(forKey: Keys.refreshOnOpenEnabled) }
        set { defaults.set(newValue, forKey: Keys.refreshOnOpenEnabled) }
    }

    var isPersonalInformationHidden: Bool {
        get { defaults.bool(forKey: Keys.isPersonalInformationHidden) }
        set { defaults.set(newValue, forKey: Keys.isPersonalInformationHidden) }
    }

    var hidesDockIconWhenClosed: Bool {
        get { (defaults.object(forKey: Keys.hidesDockIconWhenClosed) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Keys.hidesDockIconWhenClosed) }
    }

    var activeAccountID: String? {
        get { defaults.string(forKey: Keys.activeAccountID) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Keys.activeAccountID)
            } else {
                defaults.removeObject(forKey: Keys.activeAccountID)
            }
        }
    }
}
