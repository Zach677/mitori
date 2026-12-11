//
//  PassStackViewModel.swift
//  Mitori
//
//  Created by @Zach677 on 2026/11/30.
//

import AppKit
import Combine
import Foundation

struct PassIssueChip: Equatable, Sendable {
    let label: String
    let symbolName: String
    let tone: PassIssueTone
    let statusLine: String
    let drawerTitle: String
    let drawerSubtitle: String
    let actionTitle: String?
    let action: AccountIssuePresentation.Action?
    let accessibilityHint: String
}

enum PassInlineSheet: Equatable {
    case addAccount
    case signInAgain(accountID: String, requiresCode: Bool)
    case chooseProbeApp(accountID: String)
    case confirmRemove(accountID: String)
}

enum PassDestination: Equatable {
    case deck
    case settings
    case licenses
    case sheet(PassInlineSheet)
}

enum PassCopiedField: Equatable {
    case appleID(String)
    case deviceID(String)
}

@MainActor
final class PassStackViewModel {
    static let intervalChoices: [(shortTitle: String, interval: TimeInterval)] = [
        ("1h", 60 * 60),
        ("3h", 3 * 60 * 60),
        ("6h", 6 * 60 * 60),
        ("12h", 12 * 60 * 60),
        ("24h", 24 * 60 * 60),
    ]

    let model: MitoriModel
    let settings: RefreshSettingsStore
    let probeAppSearch: any ProbeAppSearching
    let onDockIconPolicyChanged: @MainActor () -> Void
    let onRefreshSettingsChanged: @MainActor () -> Void
    let onOpenPrivacyPolicy: @MainActor () -> Void

    var onChange: (@MainActor () -> Void)?
    var onInteractionLockChanged: (@MainActor (Bool) -> Void)?
    var onClosePopover: (@MainActor () -> Void)?
    var onPersistenceError: (@MainActor (String) -> Void)?

    private(set) var accounts: [StoredAccountMeta] = []
    private(set) var loadError: String?
    private(set) var lastPersistenceError: String?
    private(set) var isRefreshingAll = false
    private(set) var hidesPersonalInformation = false
    private(set) var refreshRevision = 0
    private(set) var copiedField: PassCopiedField?
    private(set) var recentlySettledAccountID: String?

    var copiedAccountID: String? {
        if case let .appleID(id) = copiedField { return id }
        return nil
    }

    var activeAccountID: String? {
        didSet {
            if persistActiveSelection, let activeAccountID {
                settings.activeAccountID = activeAccountID
            }
            if activeAccountID != oldValue {
                notifyChange()
            }
        }
    }

    var flippedAccountID: String? {
        didSet {
            if flippedAccountID != oldValue {
                notifyChange()
            }
        }
    }

    private(set) var destination: PassDestination = .deck {
        didSet {
            guard destination != oldValue else { return }
            let wasLocked = isInteractionLocked(oldValue)
            let nowLocked = isInteractionLocked(destination)
            if wasLocked != nowLocked {
                onInteractionLockChanged?(nowLocked)
            }
            notifyChange()
        }
    }

    var inlineSheet: PassInlineSheet? {
        get {
            if case let .sheet(sheet) = destination { return sheet }
            return nil
        }
        set {
            if let newValue {
                destination = .sheet(newValue)
            } else if case .sheet = destination {
                destination = .deck
            }
        }
    }

    var rearScrollOffset = 0 {
        didSet {
            if rearScrollOffset != oldValue {
                notifyChange()
            }
        }
    }

    private let persistActiveSelection: Bool
    private var suppressChangeNotifications = false
    private var modelCancellable: AnyCancellable?
    private var copyResetTask: Task<Void, Never>?
    private var settlePopTask: Task<Void, Never>?
    private var previousRefreshingIDs: Set<String> = []

    init(
        model: MitoriModel,
        settings: RefreshSettingsStore,
        probeAppSearch: any ProbeAppSearching = ProbeAppSearchService(),
        onDockIconPolicyChanged: @escaping @MainActor () -> Void = {},
        onRefreshSettingsChanged: @escaping @MainActor () -> Void = {},
        onOpenPrivacyPolicy: @escaping @MainActor () -> Void = {}
    ) {
        self.model = model
        self.settings = settings
        self.probeAppSearch = probeAppSearch
        self.onDockIconPolicyChanged = onDockIconPolicyChanged
        self.onRefreshSettingsChanged = onRefreshSettingsChanged
        self.onOpenPrivacyPolicy = onOpenPrivacyPolicy
        persistActiveSelection = ProcessInfo.processInfo.environment["MITORI_UI_FIXTURE"] == nil
        if persistActiveSelection {
            activeAccountID = settings.activeAccountID
        }

        syncFromModel()
        modelCancellable = model.changeEvents.sink { [weak self] _ in
            self?.syncFromModel()
        }
    }

    var visualOrderAccounts: [StoredAccountMeta] {
        guard !accounts.isEmpty else { return [] }
        guard let activeID = resolvedActiveAccountID,
              let active = accounts.first(where: { $0.id == activeID })
        else {
            return accounts
        }
        return accounts.filter { $0.id != activeID } + [active]
    }

    var resolvedActiveAccountID: String? {
        if let activeAccountID, accounts.contains(where: { $0.id == activeAccountID }) {
            return activeAccountID
        }
        return accounts.first?.id
    }

    var activeAccount: StoredAccountMeta? {
        guard let id = resolvedActiveAccountID else { return nil }
        return accounts.first(where: { $0.id == id })
    }

    var selectedIntervalIndex: Int {
        let current = settings.autoRefreshInterval
        if let exact = Self.intervalChoices.firstIndex(where: { abs($0.interval - current) < 1 }) {
            return exact
        }
        return Self.intervalChoices.firstIndex(where: { $0.interval >= current })
            ?? (Self.intervalChoices.count - 1)
    }

    func autoRefreshReadinessSummary(at now: Date = .now) -> String {
        guard settings.isAutoRefreshEnabled else {
            return "Manual refresh only"
        }
        guard !accounts.isEmpty else {
            return "No accounts yet"
        }

        let probeConfiguredCount = accounts.filter { !$0.needsProbeBundleID }.count
        guard probeConfiguredCount > 0 else {
            return "No accounts ready · Choose an app"
        }

        let eligibleCount = accounts.filter { !$0.needsProbeBundleID && $0.allowsAutoRefresh }.count
        let readySegment = "\(eligibleCount) of \(accounts.count) ready"
        guard eligibleCount > 0 else {
            return "\(readySegment) · All accounts off"
        }

        if let nextDate = model.nextAutoRefreshDate() {
            let delta = nextDate.timeIntervalSince(now)
            let timing: String
            if delta <= 60 {
                timing = "Next check soon"
            } else if delta < 3600 {
                let minutes = max(1, Int(ceil(delta / 60)))
                timing = "Next check in \(minutes)m"
            } else {
                let totalMinutes = Int(ceil(delta / 60))
                let hours = totalMinutes / 60
                let minutes = totalMinutes % 60
                timing = minutes > 0 ? "Next check in \(hours)h \(minutes)m" : "Next check in \(hours)h"
            }
            return "\(timing) · \(readySegment)"
        }
        return "Paused · \(readySegment)"
    }

    func syncFromModel() {
        accounts = model.accounts
        loadError = model.loadError
        isRefreshingAll = model.isRefreshingAll
        hidesPersonalInformation = settings.isPersonalInformationHidden
        refreshRevision += 1

        if let current = activeAccountID, !accounts.contains(where: { $0.id == current }) {
            activeAccountID = accounts.first?.id
        } else if activeAccountID == nil {
            activeAccountID = accounts.first?.id
        }

        if let flipped = flippedAccountID, !accounts.contains(where: { $0.id == flipped }) {
            flippedAccountID = nil
        }

        let currentRefreshing = Set(accounts.compactMap { account -> String? in
            if case .refreshing = model.refreshState(for: account.id) { return account.id }
            return nil
        })
        let finished = previousRefreshingIDs.subtracting(currentRefreshing)
        previousRefreshingIDs = currentRefreshing
        if let settledID = finished.first(where: { $0 == resolvedActiveAccountID }) {
            triggerBalancePop(for: settledID)
        }

        clampRearScrollOffset()
        notifyChange()
    }

    func selectAccount(id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        flippedAccountID = nil
        activeAccountID = id
        clampRearScrollOffset()
        notifyChange()
    }

    func cycleAccount(step: Int) {
        guard accounts.count > 1,
              let currentID = resolvedActiveAccountID,
              let index = accounts.firstIndex(where: { $0.id == currentID })
        else {
            return
        }
        let nextIndex = (index + step + accounts.count) % accounts.count
        selectAccount(id: accounts[nextIndex].id)
    }

    func toggleFlip(for accountID: String) {
        guard accountID == resolvedActiveAccountID else { return }
        flippedAccountID = flippedAccountID == accountID ? nil : accountID
    }

    func unflipIfNeeded() {
        if flippedAccountID != nil {
            flippedAccountID = nil
        }
    }

    func reorderAccounts(orderedIDs: [String]) {
        guard !orderedIDs.isEmpty else { return }
        let byID = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var reordered: [StoredAccountMeta] = []
        reordered.reserveCapacity(accounts.count)
        for id in orderedIDs {
            let normalized = id.lowercased()
            if let account = byID[normalized], seen.insert(normalized).inserted {
                reordered.append(account)
            }
        }
        for account in accounts where seen.insert(account.id).inserted {
            reordered.append(account)
        }
        suppressChangeNotifications = true
        accounts = reordered
        if let lastID = reordered.last?.id {
            activeAccountID = lastID
        }
        flippedAccountID = nil
        suppressChangeNotifications = false
        notifyChange()
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.model.reorderAccounts(orderedIDs: orderedIDs)
                self.lastPersistenceError = nil
            } catch {
                self.handlePersistenceError(error)
            }
        }
    }

    func refreshAccount(id: String) {
        Task {
            await model.refreshAccount(id: id, isManualRefresh: true)
        }
    }

    func refreshActiveAccount() {
        guard let id = resolvedActiveAccountID else { return }
        refreshAccount(id: id)
    }

    func refreshAll() {
        Task {
            await model.refreshAll()
        }
    }

    func refreshDueAccountsOnOpenIfNeeded() {
        Task {
            await model.refreshDueAccountsOnOpenIfNeeded()
        }
    }

    func retryLoadAccounts() {
        Task {
            await model.retryLoadAccounts()
            syncFromModel()
        }
    }

    func revealAccountsInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([model.accountsDirectoryURL])
    }

    func copyAppleID(for account: StoredAccountMeta) {
        guard !hidesPersonalInformation else { return }
        copyToPasteboard(account.appleID, field: .appleID(account.id))
    }

    func copyDeviceID(for account: StoredAccountMeta) {
        guard !hidesPersonalInformation else { return }
        copyToPasteboard(account.deviceIdentifier, field: .deviceID(account.id))
    }

    private func copyToPasteboard(_ string: String, field: PassCopiedField) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        copiedField = field
        notifyChange()
        copyResetTask?.cancel()
        copyResetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1350))
            guard !Task.isCancelled, let self, self.copiedField == field else { return }
            self.copiedField = nil
            self.notifyChange()
        }
    }

    // MARK: - Navigation & Settings Mutations

    func presentSettings() {
        flippedAccountID = nil
        destination = .settings
    }

    func presentLicenses() {
        destination = .licenses
    }

    func returnToDeck() {
        destination = .deck
    }

    func presentAddAccount() {
        flippedAccountID = nil
        destination = .sheet(.addAccount)
    }

    func presentSignInAgain(for accountID: String, requiresCode: Bool) {
        flippedAccountID = nil
        destination = .sheet(.signInAgain(accountID: accountID, requiresCode: requiresCode))
    }

    func presentChooseProbe(for accountID: String) {
        destination = .sheet(.chooseProbeApp(accountID: accountID))
    }

    func presentRemoveConfirmation(for accountID: String) {
        destination = .sheet(.confirmRemove(accountID: accountID))
    }

    func dismissInlineSheet() {
        if case .sheet = destination {
            destination = .deck
        }
    }

    func setHideDockIcon(_ hidden: Bool) {
        settings.hidesDockIconWhenClosed = hidden
        onDockIconPolicyChanged()
        notifyChange()
    }

    func setHidePersonalInformation(_ hidden: Bool) {
        settings.isPersonalInformationHidden = hidden
        hidesPersonalInformation = hidden
        notifyChange()
    }

    func setAutoRefreshEnabled(_ enabled: Bool) {
        settings.isAutoRefreshEnabled = enabled
        onRefreshSettingsChanged()
        notifyChange()
    }

    func selectAutoRefreshInterval(at index: Int) {
        guard Self.intervalChoices.indices.contains(index) else { return }
        settings.autoRefreshInterval = Self.intervalChoices[index].interval
        onRefreshSettingsChanged()
        notifyChange()
    }

    func setRefreshOnWakeEnabled(_ enabled: Bool) {
        settings.refreshOnWakeEnabled = enabled
        onRefreshSettingsChanged()
        notifyChange()
    }

    func setRefreshOnOpenEnabled(_ enabled: Bool) {
        settings.refreshOnOpenEnabled = enabled
        notifyChange()
    }

    func setAccountAutoRefresh(_ enabled: Bool, for accountID: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.model.setAutoRefreshEnabled(enabled, for: accountID)
                self.lastPersistenceError = nil
                self.onRefreshSettingsChanged()
            } catch {
                self.handlePersistenceError(error)
            }
        }
    }

    func handleIssueAction(for account: StoredAccountMeta) {
        guard let chip = issueChip(for: account), let action = chip.action else { return }
        switch action {
        case let .signInAgain(requiresCode):
            presentSignInAgain(for: account.id, requiresCode: requiresCode)
        case .chooseApp:
            presentChooseProbe(for: account.id)
        case .refresh:
            refreshAccount(id: account.id)
        }
    }

    func performDelete(accountID: String) async throws {
        try await model.deleteAccount(id: accountID)
        destination = .deck
        flippedAccountID = nil
        syncFromModel()
    }

    // MARK: - Formatting & Presentation

    func refreshState(for accountID: String) -> RefreshState {
        _ = refreshRevision
        return model.refreshState(for: accountID)
    }

    func isRefreshing(_ accountID: String) -> Bool {
        if case .refreshing = refreshState(for: accountID) { return true }
        return false
    }

    func presentation(for account: StoredAccountMeta) -> AccountPresentation {
        let index = accounts.firstIndex(where: { $0.id == account.id }) ?? 0
        return AccountPresentation(
            account: account,
            accountIndex: index,
            hidesPersonalInformation: hidesPersonalInformation
        )
    }

    func probeDisplayName(for account: StoredAccountMeta) -> String {
        let appName = account.probeAppName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bundleID = account.probeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !appName.isEmpty {
            return appName
        }
        if bundleID.isEmpty {
            return "None"
        }
        return hidesPersonalInformation ? "Hidden" : bundleID
    }

    func freshnessLine(for account: StoredAccountMeta) -> String {
        if isRefreshing(account.id) {
            return "Refreshing…"
        }
        if let chip = issueChip(for: account) {
            return chip.statusLine
        }
        let freshness = account.lastRefreshAt?.freshnessText()
        if !settings.isAutoRefreshEnabled || account.needsProbeBundleID || !account.allowsAutoRefresh {
            if let freshness {
                return "Manual refresh only · \(freshness)"
            }
            return "Manual refresh only"
        }
        let appName = account.probeAppName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !appName.isEmpty {
            if let freshness {
                return "Auto via \(appName) · \(freshness)"
            }
            return "Auto via \(appName)"
        }
        if let freshness {
            return "Auto refresh · \(freshness)"
        }
        return "Auto refresh"
    }

    func storeCurrencyTag(for account: StoredAccountMeta) -> String {
        let store = account.storeDisplayName
        if let currency = account.balanceSnapshot?.currencyCode, !currency.isEmpty {
            return "\(store) · \(currency.uppercased())"
        }
        return store
    }

    func regionCode(for account: StoredAccountMeta) -> String {
        if let code = account.countryCode?.trimmingCharacters(in: .whitespacesAndNewlines),
           !code.isEmpty
        {
            return code.uppercased()
        }
        return ""
    }

    func issueChip(for account: StoredAccountMeta) -> PassIssueChip? {
        guard let visibleIssue = account.visibleIssue else { return nil }
        let presentation = AccountIssuePresentation(
            account: account,
            nextAutoRefreshAt: model.nextAutoRefreshDate(for: account.id)
        )
        let sinceText = visibleIssue.updatedAt.shortTimestamp()

        switch visibleIssue.kind {
        case .requiresVerification:
            return PassIssueChip(
                label: "2FA",
                symbolName: "lock",
                tone: .amber,
                statusLine: "Paused · Verification code needed",
                drawerTitle: "Verification code needed",
                drawerSubtitle: "Paused \(sinceText) · Enter trusted device code",
                actionTitle: "Enter Code",
                action: .signInAgain(requiresCode: true),
                accessibilityHint: "Code needed"
            )
        case .sessionExpired:
            return PassIssueChip(
                label: "Expired",
                symbolName: "exclamationmark.circle",
                tone: .crimson,
                statusLine: "Paused · Session expired",
                drawerTitle: "Session expired",
                drawerSubtitle: "Sign in again to resume background checks",
                actionTitle: "Sign In",
                action: .signInAgain(requiresCode: false),
                accessibilityHint: "Session expired"
            )
        case .probeConfigurationMissing:
            return PassIssueChip(
                label: "App",
                symbolName: "app.badge",
                tone: .amber,
                statusLine: "Paused · Background app unavailable",
                drawerTitle: "Background app unavailable",
                drawerSubtitle: "Choose an owned app to resume auto refresh",
                actionTitle: "Change App…",
                action: .chooseApp,
                accessibilityHint: "Refresh app missing"
            )
        case .balanceUnavailable:
            return PassIssueChip(
                label: "No data",
                symbolName: "exclamationmark.triangle",
                tone: .amber,
                statusLine: "Balance unavailable",
                drawerTitle: "Couldn't read balance",
                drawerSubtitle: visibleIssue.message,
                actionTitle: "Refresh",
                action: .refresh,
                accessibilityHint: "No balance data"
            )
        case .network:
            let nextRetry = model.nextAutoRefreshDate(for: account.id)
            let retrySubtitle: String
            let statusLine: String
            if let nextRetry {
                let timeText = nextRetry.formatted(date: .omitted, time: .shortened)
                retrySubtitle = "Cached from \(sinceText) · Retrying at \(timeText)"
                statusLine = "Couldn't reach Apple · Retrying automatically"
            } else {
                retrySubtitle = "Cached from \(sinceText) · Check connection"
                statusLine = "Couldn't reach Apple"
            }
            return PassIssueChip(
                label: "Offline",
                symbolName: "wifi.slash",
                tone: .amber,
                statusLine: statusLine,
                drawerTitle: "Couldn't reach Apple",
                drawerSubtitle: retrySubtitle,
                actionTitle: "Retry",
                action: .refresh,
                accessibilityHint: "Offline"
            )
        case .unknown:
            return PassIssueChip(
                label: "Issue",
                symbolName: "exclamationmark.circle",
                tone: .crimson,
                statusLine: "Paused · \(visibleIssue.message)",
                drawerTitle: presentation?.detailTitle ?? "Refresh failed",
                drawerSubtitle: visibleIssue.message,
                actionTitle: "Refresh",
                action: .refresh,
                accessibilityHint: "Needs attention"
            )
        }
    }

    func rowAccessibilityValue(for account: StoredAccountMeta) -> String {
        let balance = account.balanceDisplayText ?? "No balance"
        if isRefreshing(account.id) {
            return "\(balance), Refreshing"
        }
        if let chip = issueChip(for: account) {
            return "\(balance), \(chip.accessibilityHint)"
        }
        return balance
    }

    func scrollRearFan(delta: Int) {
        let rearCount = max(0, visualOrderAccounts.count - 1)
        let maxOffset = max(0, rearCount - PassDeckMetrics.maxVisibleRearCards)
        rearScrollOffset = min(max(0, rearScrollOffset + delta), maxOffset)
    }

    private func clampRearScrollOffset() {
        let rearCount = max(0, visualOrderAccounts.count - 1)
        let maxOffset = max(0, rearCount - PassDeckMetrics.maxVisibleRearCards)
        if rearScrollOffset > maxOffset {
            rearScrollOffset = maxOffset
        }
    }

    private func triggerBalancePop(for accountID: String) {
        recentlySettledAccountID = accountID
        notifyChange()
        settlePopTask?.cancel()
        settlePopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled, let self, self.recentlySettledAccountID == accountID else { return }
            self.recentlySettledAccountID = nil
            self.notifyChange()
        }
    }

    private func isInteractionLocked(_ destination: PassDestination) -> Bool {
        if case .sheet = destination { return true }
        return false
    }

    private func handlePersistenceError(_ error: Error) {
        syncFromModel()
        let mapped = MitoriError.map(error)
        guard mapped != .operationSuperseded else { return }
        let message = mapped.localizedDescription
        lastPersistenceError = message
        onPersistenceError?(message)
    }

    private func notifyChange() {
        guard !suppressChangeNotifications else { return }
        onChange?()
    }
}
