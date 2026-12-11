//
//  AccountPresentation.swift
//  Mitori
//
//  Created by @Zach677 on 2026/08/01.
//

import AppKit
import Foundation

struct AccountPresentation {
    let name: String
    let windowTitle: String
    let appleID: String
    let deviceIdentifier: String

    init(
        account: StoredAccountMeta,
        accountIndex: Int,
        hidesPersonalInformation: Bool
    ) {
        guard hidesPersonalInformation else {
            name = account.displayName
            windowTitle = account.displayName
            appleID = account.appleID
            deviceIdentifier = account.deviceIdentifier
            return
        }

        name = "Account \(accountIndex + 1)"
        windowTitle = "Account Details"
        appleID = "Hidden"
        deviceIdentifier = "Hidden"
    }
}

/// Pure presentation mapping for an account's visible issue (spec §4, §5, I-3, I-9, I-10).
struct AccountIssuePresentation: Equatable {
    enum Tone: Equatable {
        case danger
        case warning
        case neutral
    }

    enum Action: Equatable {
        case signInAgain(requiresCode: Bool)
        case chooseApp
        case refresh
    }

    let sidebarHint: String?
    let detailTitle: String
    let message: String
    let metadata: String
    let symbolName: String
    let tone: Tone
    let action: Action?
    let actionTitle: String?

    init?(account: StoredAccountMeta, nextAutoRefreshAt: Date?) {
        guard let issue = account.visibleIssue else { return nil }
        message = issue.message
        let sinceText = issue.updatedAt.shortTimestamp()

        switch issue.kind {
        case .sessionExpired:
            sidebarHint = "Session expired"
            detailTitle = "Session expired"
            metadata = "Since \(sinceText) · Automatic refresh paused"
            symbolName = "lock.fill"
            tone = .danger
            action = .signInAgain(requiresCode: false)
            actionTitle = "Sign In Again…"

        case .requiresVerification:
            sidebarHint = "Code needed"
            detailTitle = "Verification code needed"
            metadata = "Since \(sinceText) · Automatic refresh paused"
            symbolName = "lock.fill"
            tone = .warning
            action = .signInAgain(requiresCode: true)
            actionTitle = "Enter Code…"

        case .probeConfigurationMissing:
            sidebarHint = "Refresh app missing"
            detailTitle = "Background refresh app unavailable"
            metadata = "Since \(sinceText) · Automatic refresh paused"
            symbolName = "app.badge"
            tone = .warning
            action = .chooseApp
            actionTitle = "Choose App…"

        case .balanceUnavailable:
            sidebarHint = "No balance data"
            detailTitle = "No balance data"
            metadata = "Since \(sinceText) · Automatic refresh paused"
            symbolName = "exclamationmark.triangle.fill"
            tone = .warning
            action = .refresh
            actionTitle = "Refresh"

        case .network:
            sidebarHint = nil
            detailTitle = "Couldn't reach Apple"
            symbolName = "wifi.exclamationmark"
            tone = .neutral
            if let nextAutoRefreshAt {
                let retryTime = nextAutoRefreshAt.formatted(date: .omitted, time: .shortened)
                metadata = "Since \(sinceText) · Mitori will try again at \(retryTime)"
                action = nil
                actionTitle = nil
            } else {
                metadata = "Since \(sinceText)"
                action = .refresh
                actionTitle = "Refresh"
            }

        case .unknown:
            sidebarHint = "Needs attention"
            detailTitle = "Needs attention"
            metadata = "Since \(sinceText) · Automatic refresh paused"
            symbolName = "exclamationmark.triangle.fill"
            tone = .warning
            action = .refresh
            actionTitle = "Refresh"
        }
    }

    @MainActor
    var tintColor: NSColor {
        switch tone {
        case .danger:
            return NSColor.systemRed.blended(withFraction: 0.25, of: .labelColor) ?? .systemRed
        case .warning:
            return NSColor.systemOrange.blended(withFraction: 0.3, of: .labelColor) ?? .systemOrange
        case .neutral:
            return .secondaryLabelColor
        }
    }
}

extension Date {
    /// "Nov 21 at 14:02", with the year only when it differs from `now`'s year.
    func shortTimestamp(relativeTo now: Date = .now) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        let sameYear = Calendar.current.isDate(self, equalTo: now, toGranularity: .year)
        return formatted(sameYear ? style : style.year())
    }

    /// "just now" or "4 minutes ago" within a day; `shortTimestamp` otherwise.
    func freshnessText(relativeTo now: Date = .now) -> String {
        let age = now.timeIntervalSince(self)
        guard age >= 0, age < 24 * 60 * 60 else { return shortTimestamp(relativeTo: now) }
        if age < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: self, relativeTo: now)
    }
}
