//
//  MainWindowViewTests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/08/02.
//

import AppKit
import Foundation
import QuartzCore
import Testing

@testable import Mitori

@Suite(.serialized)
@MainActor
struct MainWindowViewTests {
    @Test
    func passStackViewModelMapsIssuesProbeAndInteractionLock() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages",
            lastIssue: MitoriError.sessionExpired.refreshIssue(at: Date())
        )
        _ = try await accountStore.upsert(meta)

        let suiteName = "test.main.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        var lockStates: [Bool] = []
        viewModel.onInteractionLockChanged = { lockStates.append($0) }

        let active = try #require(viewModel.activeAccount)
        #expect(active.id == meta.id)
        #expect(viewModel.probeDisplayName(for: active) == "Pages")

        let chip = try #require(viewModel.issueChip(for: active))
        #expect(chip.label == "Expired")
        #expect(chip.tone == .crimson)
        #expect(chip.action == .signInAgain(requiresCode: false))

        viewModel.toggleFlip(for: active.id)
        #expect(viewModel.flippedAccountID == active.id)

        viewModel.presentAddAccount()
        #expect(viewModel.flippedAccountID == nil)
        #expect(viewModel.inlineSheet == .addAccount)
        viewModel.dismissInlineSheet()
        #expect(lockStates == [true, false])

        // Inline Settings and Licenses stay transient (do not lock the popover).
        viewModel.presentSettings()
        #expect(viewModel.destination == .settings)
        #expect(viewModel.autoRefreshReadinessSummary() == "Manual refresh only")

        viewModel.setAutoRefreshEnabled(true)
        viewModel.selectAutoRefreshInterval(at: 3) // 12h
        #expect(settings.autoRefreshInterval == 12 * 60 * 60)
        #expect(viewModel.selectedIntervalIndex == 3)
        #expect(viewModel.autoRefreshReadinessSummary().contains("1 of 1 ready"))

        viewModel.presentLicenses()
        #expect(viewModel.destination == .licenses)
        viewModel.returnToDeck()
        #expect(viewModel.destination == .deck)
        #expect(lockStates == [true, false])
    }

    @Test
    func passStackViewModelReordersAndPersistsAccountOrder() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)

        func makeAccount(_ email: String) -> Account {
            var account = sampleAccount()
            account.email = email
            account.appleId = email
            return account
        }

        let first = StoredAccountMeta(
            account: makeAccount("first@example.com"),
            deviceIdentifier: "DEV1",
            probeBundleID: "com.example.one"
        )
        let second = StoredAccountMeta(
            account: makeAccount("second@example.com"),
            deviceIdentifier: "DEV2",
            probeBundleID: "com.example.two"
        )
        let third = StoredAccountMeta(
            account: makeAccount("third@example.com"),
            deviceIdentifier: "DEV3",
            probeBundleID: "com.example.three"
        )
        _ = try await accountStore.upsert(first)
        _ = try await accountStore.upsert(second)
        _ = try await accountStore.upsert(third)

        let suiteName = "test.reorder.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let newOrder = [third.id, first.id, second.id]
        try await model.reorderAccounts(orderedIDs: newOrder)
        viewModel.selectAccount(id: second.id)

        #expect(viewModel.visualOrderAccounts.map(\.id) == newOrder)
        let persisted = try await accountStore.loadAccounts()
        #expect(persisted.map(\.id) == newOrder)
    }

    @Test
    func networkIssueWithoutAutoRefreshOffersRefreshActionAndNoRetryCountdown() {
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            lastIssue: MitoriError.network("offline").refreshIssue(at: Date())
        )

        let manualPresentation = AccountIssuePresentation(account: account, nextAutoRefreshAt: nil)
        #expect(manualPresentation?.action == .refresh)
        #expect(manualPresentation?.metadata.contains("try again") == false)

        let scheduledPresentation = AccountIssuePresentation(
            account: account,
            nextAutoRefreshAt: Date().addingTimeInterval(600)
        )
        #expect(scheduledPresentation?.action == nil)
        #expect(scheduledPresentation?.metadata.contains("try again") == true)
    }

    @Test
    func unknownIssueRemainsVisibleWithRefreshAction() {
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            lastIssue: MitoriError.unknown("Unexpected server state").refreshIssue(at: Date())
        )

        let presentation = AccountIssuePresentation(account: account, nextAutoRefreshAt: nil)
        #expect(presentation?.sidebarHint == "Needs attention")
        #expect(presentation?.message == "Unexpected server state")
        #expect(presentation?.action == .refresh)
    }

    @Test
    func passMotionSelectsAxisAdaptiveDurationAndNonSnappingExitTiming() {
        let deckToSettings = PassMotion.routeTransition(from: .deck, to: .settings, heightDelta: 240)
        #expect(deckToSettings.axis == .horizontal(direction: 1))
        #expect(deckToSettings.enterOffset.x > 0)
        #expect(deckToSettings.exitOffset.x < 0)
        #expect(deckToSettings.exitSlideDuration >= deckToSettings.exitFadeDuration)
        #expect(deckToSettings.duration > PassMotion.minRouteDuration)
        #expect(deckToSettings.duration <= PassMotion.maxRouteDuration)

        let settingsToDeck = PassMotion.routeTransition(from: .settings, to: .deck, heightDelta: -240)
        #expect(settingsToDeck.axis == .horizontal(direction: -1))
        #expect(settingsToDeck.enterOffset.x < 0)
        #expect(settingsToDeck.exitOffset.x > 0)
        #expect(settingsToDeck.exitSlideDuration >= settingsToDeck.exitFadeDuration)

        let settingsToLicenses = PassMotion.routeTransition(from: .settings, to: .licenses, heightDelta: -80)
        #expect(settingsToLicenses.axis == .horizontal(direction: 1))

        let licensesToSettings = PassMotion.routeTransition(from: .licenses, to: .settings, heightDelta: 80)
        #expect(licensesToSettings.axis == .horizontal(direction: -1))

        let openSheet = PassMotion.routeTransition(from: .deck, to: .sheet(.addAccount), heightDelta: 20)
        #expect(openSheet.axis == .vertical(direction: 1))
        #expect(openSheet.enterOffset.y > 0)
        #expect(openSheet.exitOffset.y < 0)
        #expect(openSheet.exitSlideDuration >= openSheet.exitFadeDuration)

        let closeSheet = PassMotion.routeTransition(from: .sheet(.addAccount), to: .deck, heightDelta: -20)
        #expect(closeSheet.axis == .vertical(direction: -1))
        #expect(closeSheet.exitOffset.y > 0)

        let zeroDelta = PassMotion.routeDuration(heightDelta: 0)
        let hugeDelta = PassMotion.routeDuration(heightDelta: 1200)
        #expect(zeroDelta == PassMotion.minRouteDuration)
        #expect(hugeDelta == PassMotion.maxRouteDuration)
    }

    @Test
    func passStackRootTransitionsSurviveRapidSwitchingAndCleanUpOutgoingViews() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        )
        _ = try await accountStore.upsert(meta)

        let suiteName = "test.transitions.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.allowsAnimationWithoutVisibleWindowForTesting = true
        controller.shouldReduceMotion = { false }

        var sizeEvents: [(size: NSSize, animated: Bool, duration: TimeInterval)] = []
        controller.onPreferredSizeChanged = { size, animated, duration in
            sizeEvents.append((size, animated, duration))
        }

        controller.loadViewIfNeeded()
        let initialDeckHeight = controller.preferredContentSize.height
        #expect(controller.stageSubviewCountForTesting == 1)
        #expect(controller.outgoingDestinationViewForTesting == nil)
        let deckView = try #require(controller.activeDestinationViewForTesting)

        // Deck -> Settings starts a live transition with synchronized animated popover resize.
        viewModel.presentSettings()
        let settingsView = try #require(controller.activeDestinationViewForTesting)
        #expect(settingsView !== deckView)
        #expect(controller.outgoingDestinationViewForTesting === deckView)
        #expect(controller.stageSubviewCountForTesting == 2)
        #expect(sizeEvents.last?.animated == true)
        #expect((sizeEvents.last?.duration ?? 0) >= PassMotion.minRouteDuration)

        // Rapid mid-flight push Settings -> Licenses detaches Deck and never stacks > 2 views.
        viewModel.presentLicenses()
        let licensesView = try #require(controller.activeDestinationViewForTesting)
        #expect(licensesView !== settingsView)
        #expect(controller.outgoingDestinationViewForTesting === settingsView)
        #expect(controller.stageSubviewCountForTesting == 2)

        // Rapid mid-flight reversal Licenses -> Settings -> Deck -> Add Account -> Deck.
        viewModel.presentSettings()
        #expect(controller.activeDestinationViewForTesting === settingsView)
        #expect(controller.stageSubviewCountForTesting == 2)

        viewModel.returnToDeck()
        #expect(controller.activeDestinationViewForTesting === deckView)
        #expect(controller.stageSubviewCountForTesting == 2)

        viewModel.presentAddAccount()
        let sheetView = try #require(controller.activeDestinationViewForTesting)
        #expect(sheetView !== deckView)
        #expect(controller.stageSubviewCountForTesting == 2)

        viewModel.dismissInlineSheet()
        #expect(controller.activeDestinationViewForTesting === deckView)
        #expect(controller.stageSubviewCountForTesting == 2)

        // Finishing the transition detaches the outgoing view and restores clean model state & height.
        controller.finishPendingTransition()
        #expect(controller.outgoingDestinationViewForTesting == nil)
        #expect(controller.stageSubviewCountForTesting == 1)
        #expect(deckView.alphaValue == 1)
        #expect(CATransform3DEqualToTransform(deckView.layer?.sublayerTransform ?? CATransform3DIdentity, CATransform3DIdentity))
        #expect(abs(controller.preferredContentSize.height - initialDeckHeight) < 1)
    }

    @Test
    func passStackRootReduceMotionSwitchesImmediatelyWithoutOutgoingViews() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe"
        ))

        let suiteName = "test.reduce-motion.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.allowsAnimationWithoutVisibleWindowForTesting = true
        controller.shouldReduceMotion = { true }

        var sizeEvents: [(size: NSSize, animated: Bool, duration: TimeInterval)] = []
        controller.onPreferredSizeChanged = { size, animated, duration in
            sizeEvents.append((size, animated, duration))
        }

        controller.loadViewIfNeeded()
        sizeEvents.removeAll()

        viewModel.presentSettings()
        #expect(controller.outgoingDestinationViewForTesting == nil)
        #expect(controller.stageSubviewCountForTesting == 1)
        #expect(sizeEvents.allSatisfy { !$0.animated && $0.duration == 0 })

        viewModel.presentLicenses()
        #expect(controller.outgoingDestinationViewForTesting == nil)
        #expect(controller.stageSubviewCountForTesting == 1)

        viewModel.presentAddAccount()
        #expect(controller.outgoingDestinationViewForTesting == nil)
        #expect(controller.stageSubviewCountForTesting == 1)

        viewModel.dismissInlineSheet()
        #expect(controller.outgoingDestinationViewForTesting == nil)
        #expect(controller.stageSubviewCountForTesting == 1)
        let active = try #require(controller.activeDestinationViewForTesting)
        #expect(active.alphaValue == 1)
        #expect(CATransform3DEqualToTransform(active.layer?.sublayerTransform ?? CATransform3DIdentity, CATransform3DIdentity))
        #expect(sizeEvents.allSatisfy { !$0.animated && $0.duration == 0 })
    }

    @Test
    func statusLinesReflectDisabledAutoRefreshHonestState() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)

        let ready = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages",
            lastRefreshAt: Date(timeIntervalSinceNow: -300)
        )
        var offlineAccount = sampleAccount()
        offlineAccount.email = "offline@example.com"
        offlineAccount.appleId = "offline@example.com"
        let offline = StoredAccountMeta(
            account: offlineAccount,
            deviceIdentifier: "ABCDEF123457",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages",
            lastIssue: MitoriError.network("offline").refreshIssue(at: Date(timeIntervalSinceNow: -120)),
            lastRefreshAt: Date(timeIntervalSinceNow: -300)
        )
        _ = try await accountStore.upsert(ready)
        _ = try await accountStore.upsert(offline)

        let suiteName = "test.honest-status.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        settings.isAutoRefreshEnabled = false

        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()
        let viewModel = PassStackViewModel(model: model, settings: settings)

        #expect(viewModel.freshnessLine(for: ready).contains("Manual refresh only"))
        #expect(!viewModel.freshnessLine(for: ready).contains("Auto via"))

        let offlineChip = try #require(viewModel.issueChip(for: offline))
        #expect(!offlineChip.statusLine.contains("Retrying automatically"))

        settings.isAutoRefreshEnabled = true
        #expect(viewModel.freshnessLine(for: ready).contains("Auto via Pages"))
    }

    @Test
    func savingUnchangedProbeDoesNotTriggerRefreshOrClearIssue() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let secretStore = SecretStore(backend: InMemorySecretBackend())
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages",
            lastIssue: RefreshIssue(kind: .probeConfigurationMissing, message: "Not owned", updatedAt: Date())
        )
        _ = try await accountStore.upsert(meta)
        try await secretStore.save(StoredAccountSecret(account: sampleAccount()), for: meta.id)

        let suiteName = "test.unchanged-probe.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let bridge = SessionBridgeStub()
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: bridge,
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let chooseView = InlineChooseProbeAppView(viewModel: viewModel, accountID: meta.id)
        let saveButton = try #require(findSubview(in: chooseView, identifier: "account-detail.save-probe") as? NSButton)
        saveButton.performClick(nil)
        try await Task.sleep(for: .milliseconds(100))

        #expect(bridge.refreshCallCount == 0)
        #expect(model.account(with: meta.id)?.lastIssue?.kind == .probeConfigurationMissing)
    }

    @Test
    func interruptedDragResetsWhenDeckLeavesWindowAndAllowsReload() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)

        var firstAccount = sampleAccount()
        firstAccount.email = "alpha@example.com"
        firstAccount.appleId = "alpha@example.com"
        var secondAccount = sampleAccount()
        secondAccount.email = "beta@example.com"
        secondAccount.appleId = "beta@example.com"

        _ = try await accountStore.upsert(StoredAccountMeta(
            account: firstAccount,
            deviceIdentifier: "DEV1",
            probeBundleID: "com.example.one",
            balanceSnapshot: BalanceSnapshot(displayText: "$1.00", numericValue: 1, currencyCode: "USD", fetchedAt: Date(), source: .probe, rawFieldPath: "creditDisplay")
        ))
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: secondAccount,
            deviceIdentifier: "DEV2",
            probeBundleID: "com.example.two",
            balanceSnapshot: BalanceSnapshot(displayText: "$2.00", numericValue: 2, currencyCode: "USD", fetchedAt: Date(), source: .probe, rawFieldPath: "creditDisplay")
        ))

        let suiteName = "test.drag-interrupt.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        viewModel.selectAccount(id: firstAccount.email)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 392, height: 340),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let container = FlippedView(frame: NSRect(x: 0, y: 0, width: 392, height: 340))
        window.contentView = container
        let deck = PassDeckView(viewModel: viewModel)
        container.addSubview(deck)
        deck.reload(animated: false)
        container.layoutSubtreeIfNeeded()

        let strip = try #require(findSubview(in: deck, identifier: "account-row.\(firstAccount.email)") as? PassHeaderStripView)
        let downEvent = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: 100, y: 120),
            modifierFlags: [],
            timestamp: 1.0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let dragEvent = try #require(NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: NSPoint(x: 100, y: 150),
            modifierFlags: [],
            timestamp: 1.05,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 1
        ))
        strip.mouseDown(with: downEvent)
        strip.mouseDragged(with: dragEvent)

        // Detach deck mid-drag without sending mouseUp (e.g., Esc / Cmd+, / popover close).
        deck.removeFromSuperview()
        container.addSubview(deck)
        viewModel.selectAccount(id: secondAccount.email)
        deck.reload(animated: false)

        let balance = try #require(findSubview(in: deck, identifier: "account-detail.balance"))
        #expect(balance.accessibilityValue() as? String == "$2.00")
    }

    @Test
    func cancelledCardFlipDoesNotRevertToStaleBackFace() async throws {
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 362, height: 220),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let card = PassCardView(
            accountID: meta.id,
            callbacks: .init(
                onSelect: {},
                onToggleFlip: {},
                onRefresh: {},
                onCopyAppleID: {},
                onCopyDeviceID: {},
                onChooseProbe: {},
                onReauthenticate: {},
                onRequestRemove: {},
                onHeaderMouseDown: { _ in },
                onHeaderMouseDragged: { _ in },
                onHeaderMouseUp: { _ in }
            )
        )
        window.contentView = card

        let presentation = AccountPresentation(account: meta, accountIndex: 0, hidesPersonalInformation: false)
        func config(flipped: Bool) -> PassCardView.Configuration {
            PassCardView.Configuration(
                account: meta,
                presentation: presentation,
                regionCode: "US",
                storefrontName: "United States",
                probeDisplayName: "Pages",
                freshnessText: "just now",
                issueChip: nil,
                rowAccessibilityValue: "$10.00",
                depthFromFront: 0,
                isFront: true,
                isFlipped: flipped,
                isRefreshing: false,
                isHeld: false,
                canReorder: true,
                copiedAppleID: false,
                copiedDeviceID: false,
                hidesPersonalInformation: false,
                recentlySettled: false
            )
        }

        card.apply(config(flipped: false), animatedFlip: false)
        card.apply(config(flipped: true), animatedFlip: true)
        card.apply(config(flipped: false), animatedFlip: false)

        try await Task.sleep(for: .milliseconds(320))

        let balance = try #require(findSubview(in: card, identifier: "account-detail.balance"))
        let backButton = try #require(findSubview(in: card, identifier: "account-detail.back"))
        #expect(!isHiddenInHierarchy(balance))
        #expect(isHiddenInHierarchy(backButton))
    }

    @Test
    func activeAccountPersistenceStaysIsolatedInSettingsDefaults() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)

        var isolatedAccount = sampleAccount()
        isolatedAccount.email = "isolated-\(UUID().uuidString.lowercased())@example.com"
        isolatedAccount.appleId = isolatedAccount.email
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: isolatedAccount,
            deviceIdentifier: "DEV-ISO",
            probeBundleID: "com.example.iso"
        ))

        let suiteName = "test.isolated-active.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let previousStandard = UserDefaults.standard.string(forKey: "passStack.activeAccountID")
        let viewModel = PassStackViewModel(model: model, settings: settings)
        viewModel.selectAccount(id: isolatedAccount.email)

        #expect(UserDefaults.standard.string(forKey: "passStack.activeAccountID") == previousStandard)
        #expect(UserDefaults.standard.string(forKey: "passStack.activeAccountID") != isolatedAccount.email)
    }

    @Test
    func popoverShowSafelyIgnoresStatusButtonWithoutWindow() throws {
        let suiteName = "test.popover-window.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        let controller = PassPopoverController(model: model, settings: settings)
        let orphanButton = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        controller.show(relativeTo: orphanButton)
        #expect(!controller.isShown)
    }

    @Test
    func clickingOneHourSegmentRewritesLegacyShortIntervalToOneHour() throws {
        let suiteName = "test.legacy-interval.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        settings.isAutoRefreshEnabled = true
        settings.autoRefreshInterval = 15 * 60

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: tempDirectory),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        let viewModel = PassStackViewModel(model: model, settings: settings)
        #expect(viewModel.selectedIntervalIndex == 0)
        #expect(settings.autoRefreshInterval == 900)

        let settingsView = PassSettingsView(viewModel: viewModel)
        let oneHourButton = try #require(findSubview(in: settingsView, identifier: "settings.interval.1h") as? NSButton)
        oneHourButton.performClick(nil)

        #expect(settings.autoRefreshInterval == 60 * 60)
    }

    @Test
    func escapeKeyIsNotPreemptedByPerformKeyEquivalent() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let suiteName = "test.escape-ime.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: tempDirectory),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.loadViewIfNeeded()

        viewModel.presentAddAccount()
        #expect(viewModel.destination == .sheet(.addAccount))

        let escapeEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 1.0,
            windowNumber: 0,
            context: nil,
            characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false,
            keyCode: 53
        ))
        #expect(controller.view.performKeyEquivalent(with: escapeEvent) == false)
        #expect(viewModel.destination == .sheet(.addAccount))

        controller.view.cancelOperation(nil)
        #expect(viewModel.destination == .deck)
    }

    @Test
    func autoRefreshReadinessSummaryDistinguishesMissingProbeFromAllAccountsOff() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)

        var first = sampleAccount()
        first.email = "first@example.com"
        first.appleId = "first@example.com"
        var second = sampleAccount()
        second.email = "second@example.com"
        second.appleId = "second@example.com"

        _ = try await accountStore.upsert(StoredAccountMeta(
            account: first,
            deviceIdentifier: "DEV1",
            probeBundleID: ""
        ))
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: second,
            deviceIdentifier: "DEV2",
            probeBundleID: ""
        ))

        let suiteName = "test.readiness.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        settings.isAutoRefreshEnabled = true

        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()
        let viewModel = PassStackViewModel(model: model, settings: settings)

        #expect(viewModel.autoRefreshReadinessSummary() == "No accounts ready · Choose an app")

        try await model.saveProbeBundleID("com.example.one", appName: "Pages", for: first.email)
        try await model.setAutoRefreshEnabled(false, for: first.email)
        viewModel.syncFromModel()

        #expect(viewModel.autoRefreshReadinessSummary() == "0 of 2 ready · All accounts off")
    }

    @Test
    func cancellingAddAccountInlineFlowCancelsInFlightLoginAndSkipsSave() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let suiteName = "test.cancel-add.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)

        let gate = RefreshGate()
        var observedCancellation = false
        let bridge = SessionBridgeStub(loginResult: SessionRefreshResult(
            meta: StoredAccountMeta(
                account: sampleAccount(),
                deviceIdentifier: "ABCDEF123456",
                probeBundleID: ""
            ),
            secret: StoredAccountSecret(account: sampleAccount())
        ))
        bridge.beforeLogin = {
            await gate.suspend()
            observedCancellation = Task.isCancelled
        }

        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: bridge,
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.allowsAnimationWithoutVisibleWindowForTesting = true
        controller.shouldReduceMotion = { false }
        controller.loadViewIfNeeded()

        viewModel.presentAddAccount()
        let addView = try #require(controller.activeDestinationViewForTesting as? InlineAddAccountView)
        let emailField = try #require(findSubview(in: addView, identifier: "add-account.email") as? NSTextField)
        let passwordField = try #require(findSubview(in: addView, identifier: "add-account.password") as? NSTextField)
        let submitButton = try #require(findSubview(in: addView, identifier: "add-account.submit") as? NSButton)
        let cancelButton = try #require(findSubview(in: addView, identifier: "add-account.cancel") as? NSButton)

        emailField.stringValue = "demo@example.com"
        emailField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: emailField))
        passwordField.stringValue = "secret"
        passwordField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: passwordField))

        submitButton.performClick(nil)
        await gate.waitUntilStarted()
        defer { gate.release() }

        cancelButton.performClick(nil)
        #expect(viewModel.destination == .deck)

        gate.release()
        try await Task.sleep(for: .milliseconds(80))

        #expect(observedCancellation == true)
        #expect(model.accounts.isEmpty)
        #expect(try await accountStore.loadAccounts().isEmpty)
    }

    @Test
    func confirmRemoveDisablesBothCancelButtonsAndBlocksEscapeWhileDeleting() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let seedStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe"
        )
        _ = try await seedStore.upsert(meta)

        let writeGate = BlockingWriteGate()
        let accountStore = AccountStore(baseDirectory: tempDirectory) { _, _ in
            writeGate.suspend()
            throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue)
        }
        let secretStore = SecretStore(backend: InMemorySecretBackend())
        try await secretStore.save(StoredAccountSecret(account: sampleAccount()), for: meta.id)

        let suiteName = "test.remove-block.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.loadViewIfNeeded()

        viewModel.presentRemoveConfirmation(for: meta.id)
        let removeView = try #require(controller.activeDestinationViewForTesting as? InlineConfirmRemoveView)
        let topCancel = try #require(findSubview(in: removeView, identifier: "account-detail.remove-back") as? NSButton)
        let bottomCancel = try #require(findSubview(in: removeView, identifier: "account-detail.cancel-remove") as? NSButton)
        let confirmButton = try #require(findSubview(in: removeView, identifier: "account-detail.confirm-remove") as? NSButton)

        #expect(removeView.isDismissBlocked == false)
        #expect(topCancel.isEnabled == true)
        #expect(bottomCancel.isEnabled == true)

        confirmButton.performClick(nil)
        await Task.detached {
            writeGate.waitUntilStarted()
        }.value
        defer { writeGate.release() }

        #expect(removeView.isDismissBlocked == true)
        #expect(topCancel.isEnabled == false)
        #expect(bottomCancel.isEnabled == false)
        #expect(confirmButton.isEnabled == false)

        controller.view.cancelOperation(nil)
        #expect(viewModel.destination == .sheet(.confirmRemove(accountID: meta.id)))

        writeGate.release()
        try await Task.sleep(for: .milliseconds(80))

        #expect(removeView.isDismissBlocked == false)
        #expect(topCancel.isEnabled == true)
        #expect(bottomCancel.isEnabled == true)
        #expect(confirmButton.isEnabled == true)
    }

    @Test
    func dismissingInlineSheetCancelsInFlightAddAccountImmediatelyBeforeTransitionCompletes() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let suiteName = "test.dismiss-add.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)

        let gate = RefreshGate()
        var observedCancellation = false
        let bridge = SessionBridgeStub(loginResult: SessionRefreshResult(
            meta: StoredAccountMeta(
                account: sampleAccount(),
                deviceIdentifier: "ABCDEF123456",
                probeBundleID: ""
            ),
            secret: StoredAccountSecret(account: sampleAccount())
        ))
        bridge.beforeLogin = {
            await gate.suspend()
            observedCancellation = Task.isCancelled
        }

        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: bridge,
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.allowsAnimationWithoutVisibleWindowForTesting = true
        controller.shouldReduceMotion = { false }
        controller.loadViewIfNeeded()

        viewModel.presentAddAccount()
        let addView = try #require(controller.activeDestinationViewForTesting as? InlineAddAccountView)
        let emailField = try #require(findSubview(in: addView, identifier: "add-account.email") as? NSTextField)
        let passwordField = try #require(findSubview(in: addView, identifier: "add-account.password") as? NSTextField)
        let submitButton = try #require(findSubview(in: addView, identifier: "add-account.submit") as? NSButton)

        emailField.stringValue = "demo@example.com"
        emailField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: emailField))
        passwordField.stringValue = "secret"
        passwordField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: passwordField))

        submitButton.performClick(nil)
        await gate.waitUntilStarted()
        defer { gate.release() }

        // Dismiss via viewModel while exit animation keeps addView mounted as outgoingDestinationViewForTesting.
        viewModel.dismissInlineSheet()
        #expect(controller.outgoingDestinationViewForTesting === addView)

        gate.release()
        try await Task.sleep(for: .milliseconds(80))

        #expect(observedCancellation == true)
        #expect(model.accounts.isEmpty)
        #expect(try await accountStore.loadAccounts().isEmpty)
        controller.finishPendingTransition()
    }

    @Test
    func passStackViewModelSurfacesPersistenceErrorAndRollsBackOnWriteFailure() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let seedStore = AccountStore(baseDirectory: tempDirectory)

        var firstAccount = sampleAccount()
        firstAccount.email = "alpha@example.com"
        firstAccount.appleId = "alpha@example.com"
        var secondAccount = sampleAccount()
        secondAccount.email = "beta@example.com"
        secondAccount.appleId = "beta@example.com"

        let first = StoredAccountMeta(account: firstAccount, deviceIdentifier: "DEV1", probeBundleID: "com.example.one")
        let second = StoredAccountMeta(account: secondAccount, deviceIdentifier: "DEV2", probeBundleID: "com.example.two")
        _ = try await seedStore.upsert(first)
        _ = try await seedStore.upsert(second)

        let suiteName = "test.persist-err.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: tempDirectory, writeData: failingWrite),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        var reportedErrors: [String] = []
        viewModel.onPersistenceError = { reportedErrors.append($0) }

        viewModel.reorderAccounts(orderedIDs: [second.id, first.id])
        try await Task.sleep(for: .milliseconds(80))
        #expect(reportedErrors.count == 1)
        #expect(viewModel.lastPersistenceError == reportedErrors.first)
        #expect(viewModel.accounts.map(\.id) == [first.id, second.id])

        viewModel.setAccountAutoRefresh(false, for: first.id)
        try await Task.sleep(for: .milliseconds(80))
        #expect(reportedErrors.count == 2)
        #expect(viewModel.lastPersistenceError == reportedErrors.last)
        #expect(viewModel.accounts.first(where: { $0.id == first.id })?.allowsAutoRefresh == true)
    }

    @Test
    func passIconButtonKeepsIconCenteredAcrossSpinToggle() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let host = FlippedView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
        window.contentView = host
        let button = PassIconButton(
            symbolName: "arrow.clockwise",
            accessibilityLabel: "Refresh",
            dimension: 28
        )
        host.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 20),
            button.topAnchor.constraint(equalTo: host.topAnchor, constant: 20),
        ])
        host.layoutSubtreeIfNeeded()

        let iconView = try #require(button.subviews.first as? NSImageView)
        let initialMidX = iconView.layer?.frame.midX ?? 0
        let initialMidY = iconView.layer?.frame.midY ?? 0

        button.isSpinning = true
        let spinningFrame = try #require(iconView.layer?.frame)
        #expect(abs(spinningFrame.midX - initialMidX) < 0.5)
        #expect(abs(spinningFrame.midY - initialMidY) < 0.5)

        button.isSpinning = false
        host.layoutSubtreeIfNeeded()
        let settledFrame = try #require(iconView.layer?.frame)
        #expect(abs(settledFrame.midX - initialMidX) < 0.5)
        #expect(abs(settledFrame.midY - initialMidY) < 0.5)
    }

    @Test
    func passCardAnimatedFlipAddsTransformAnimationToSurfaceLayer() throws {
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 362, height: 220),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let card = PassCardView(
            accountID: meta.id,
            callbacks: .init(
                onSelect: {},
                onToggleFlip: {},
                onRefresh: {},
                onCopyAppleID: {},
                onCopyDeviceID: {},
                onChooseProbe: {},
                onReauthenticate: {},
                onRequestRemove: {},
                onHeaderMouseDown: { _ in },
                onHeaderMouseDragged: { _ in },
                onHeaderMouseUp: { _ in }
            )
        )
        card.shouldReduceMotion = { false }
        window.contentView = card
        card.layoutSubtreeIfNeeded()

        let presentation = AccountPresentation(account: meta, accountIndex: 0, hidesPersonalInformation: false)
        func config(flipped: Bool) -> PassCardView.Configuration {
            PassCardView.Configuration(
                account: meta,
                presentation: presentation,
                regionCode: "US",
                storefrontName: "United States",
                probeDisplayName: "Pages",
                freshnessText: "just now",
                issueChip: nil,
                rowAccessibilityValue: "$10.00",
                depthFromFront: 0,
                isFront: true,
                isFlipped: flipped,
                isRefreshing: false,
                isHeld: false,
                canReorder: true,
                copiedAppleID: false,
                copiedDeviceID: false,
                hidesPersonalInformation: false,
                recentlySettled: false
            )
        }

        card.apply(config(flipped: false), animatedFlip: false)
        card.apply(config(flipped: true), animatedFlip: true)

        let surfaceLayer = try #require(card.subviews.first?.layer)
        let animKeys = surfaceLayer.animationKeys() ?? []
        #expect(animKeys.contains("transform"))

        card.shouldReduceMotion = { true }
        card.apply(config(flipped: false), animatedFlip: true)
        #expect(!(surfaceLayer.animationKeys() ?? []).contains("transform"))
    }

    @Test
    func inlineAddAccountClearsStaleVerificationCodeFieldWhenEmailChanges() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let suiteName = "test.stale-code.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let bridge = SessionBridgeStub()
        bridge.loginError = MitoriError.twoFactorCodeRequired
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: tempDirectory),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: bridge,
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let addView = InlineAddAccountView(viewModel: viewModel)
        let emailField = try #require(findSubview(in: addView, identifier: "add-account.email") as? NSTextField)
        let passwordField = try #require(findSubview(in: addView, identifier: "add-account.password") as? NSTextField)
        let codeField = try #require(findSubview(in: addView, identifier: "add-account.code") as? NSTextField)
        let submitButton = try #require(findSubview(in: addView, identifier: "add-account.submit") as? NSButton)

        emailField.stringValue = "first@example.com"
        emailField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: emailField))
        passwordField.stringValue = "secret"
        passwordField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: passwordField))
        submitButton.performClick(nil)
        try await Task.sleep(for: .milliseconds(80))

        codeField.stringValue = "123456"
        codeField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: codeField))

        emailField.stringValue = "second@example.com"
        emailField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: emailField))
        #expect(codeField.stringValue.isEmpty)
    }

    @Test
    func failedAutoRefreshToggleRollbackPreservesSiblingAccountUpdates() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let seedStore = AccountStore(baseDirectory: tempDirectory)

        var firstAccount = sampleAccount()
        firstAccount.email = "alpha@example.com"
        firstAccount.appleId = "alpha@example.com"
        var secondAccount = sampleAccount()
        secondAccount.email = "beta@example.com"
        secondAccount.appleId = "beta@example.com"

        let firstMeta = StoredAccountMeta(account: firstAccount, deviceIdentifier: "DEV1", probeBundleID: "com.example.one")
        let secondMeta = StoredAccountMeta(account: secondAccount, deviceIdentifier: "DEV2", probeBundleID: "com.example.two")
        _ = try await seedStore.upsert(firstMeta)
        _ = try await seedStore.upsert(secondMeta)

        final class FailureBox: @unchecked Sendable {
            var failNext = false
        }
        final class BlockingSecretBackend: SecretKeyValueStore, @unchecked Sendable {
            let gate: BlockingWriteGate
            init(gate: BlockingWriteGate) { self.gate = gate }
            func data(for _: String, allowsAuthenticationUI _: Bool) throws -> Data? {
                gate.suspend()
                throw CancellationError()
            }

            func set(_: Data, for _: String, allowsAuthenticationUI _: Bool) throws {}
            func removeValue(for _: String, allowsAuthenticationUI _: Bool) throws {}
        }

        let secretGate = BlockingWriteGate()
        let failureBox = FailureBox()
        let accountStore = AccountStore(baseDirectory: tempDirectory) { data, url in
            if failureBox.failNext {
                failureBox.failNext = false
                throw CocoaError(.fileWriteNoPermission)
            }
            try data.write(to: url, options: .atomic)
        }
        let secretStore = SecretStore(backend: BlockingSecretBackend(gate: secretGate))
        let suiteName = "test.sibling-rollback.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: SessionBridgeStub(),
            settings: RefreshSettingsStore(defaults: defaults)
        )
        await model.loadAccountsIfNeeded()

        // Hold AccountRepository's per-account lock on firstMeta without blocking AccountStore.
        let lockHolder = Task {
            await model.refreshAccount(id: firstMeta.id, isManualRefresh: true)
        }
        await Task.detached { secretGate.waitUntilStarted() }.value
        defer { secretGate.release() }

        let failingToggle = Task {
            try await model.setAutoRefreshEnabled(false, for: firstMeta.id)
        }
        while model.account(with: firstMeta.id)?.allowsAutoRefresh == true {
            await Task.yield()
        }

        // Update sibling account while failingToggle is suspended waiting for firstMeta's lock.
        try await model.saveProbeBundleID("com.example.updated", for: secondMeta.id)
        #expect(model.account(with: secondMeta.id)?.probeBundleID == "com.example.updated")

        failureBox.failNext = true
        secretGate.release()
        await lockHolder.value
        await #expect(throws: MitoriError.self) {
            try await failingToggle.value
        }

        #expect(model.account(with: firstMeta.id)?.allowsAutoRefresh == true)
        #expect(model.account(with: secondMeta.id)?.probeBundleID == "com.example.updated")
    }

    @Test
    func reorderAccountsNormalizesActiveAccountID() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let seedStore = AccountStore(baseDirectory: tempDirectory)

        var firstAccount = sampleAccount()
        firstAccount.email = "alpha@example.com"
        firstAccount.appleId = "alpha@example.com"
        var secondAccount = sampleAccount()
        secondAccount.email = "beta@example.com"
        secondAccount.appleId = "beta@example.com"

        let firstMeta = StoredAccountMeta(account: firstAccount, deviceIdentifier: "DEV1", probeBundleID: "com.example.one")
        let secondMeta = StoredAccountMeta(account: secondAccount, deviceIdentifier: "DEV2", probeBundleID: "com.example.two")
        _ = try await seedStore.upsert(firstMeta)
        _ = try await seedStore.upsert(secondMeta)

        let suiteName = "test.reorder-active.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: AccountStore(baseDirectory: tempDirectory),
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        viewModel.reorderAccounts(orderedIDs: ["BETA@EXAMPLE.COM", "ALPHA@EXAMPLE.COM"])
        #expect(viewModel.activeAccountID == "alpha@example.com")
    }

    @Test
    func confirmRemoveBlocksCmdWCloseWhileDeleting() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let seedStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "DEV1",
            probeBundleID: "com.example.one"
        )
        _ = try await seedStore.upsert(meta)

        let writeGate = BlockingWriteGate()
        let accountStore = AccountStore(baseDirectory: tempDirectory) { data, url in
            writeGate.suspend()
            try data.write(to: url, options: .atomic)
        }
        let suiteName = "test.remove-cmdw.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        var closeRequested = false
        viewModel.onClosePopover = { closeRequested = true }

        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.loadViewIfNeeded()
        viewModel.presentRemoveConfirmation(for: meta.id)

        let confirmButton = try #require(findSubview(in: controller.view, identifier: "account-detail.confirm-remove") as? NSButton)
        confirmButton.performClick(nil)
        await Task.detached { writeGate.waitUntilStarted() }.value
        defer { writeGate.release() }

        let cmdW = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "w",
            charactersIgnoringModifiers: "w",
            isARepeat: false,
            keyCode: 13
        ))
        _ = controller.view.performKeyEquivalent(with: cmdW)
        #expect(!closeRequested)
    }

    @Test
    func passPopoverAnimatedResizeKeepsActiveViewTopAnchored() async throws {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        ))

        let suiteName = "test.popover-top-anchor.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        settings.isAutoRefreshEnabled = true
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let anchorWindow = NSWindow(
            contentRect: NSRect(x: 400, y: 800, width: 40, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let anchorButton = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 40, height: 24))
        anchorWindow.contentView = anchorButton
        anchorWindow.orderFrontRegardless()
        defer { anchorWindow.close() }

        let popoverController = PassPopoverController(model: model, settings: settings)
        popoverController.allowsTransientClose = false
        defer { popoverController.closeImmediately() }
        popoverController.show(relativeTo: anchorButton)
        try await Task.sleep(for: .milliseconds(350))
        #expect(popoverController.isShown)

        let popWindow = try #require(popoverController.window)
        let rootVC = try #require(popWindow.contentViewController as? PassStackRootViewController)
        let stageView = try #require(rootVC.view.subviews.first)
        let initialDeckView = try #require(rootVC.activeDestinationViewForTesting)
        func topOffsetFromWindowTop(_ view: NSView) -> CGFloat {
            popWindow.frame.height - view.convert(view.bounds, to: nil).maxY
        }
        let expectedTopOffset = topOffsetFromWindowTop(initialDeckView)
        let deckWindowHeight = popWindow.frame.height

        // Grow transition: Deck -> Settings (large height expansion when auto-refresh is enabled)
        popoverController.viewModel.presentSettings()
        let settingsView = try #require(rootVC.activeDestinationViewForTesting)
        var maxGrowDrift: CGFloat = 0
        var maxGrowStageLag: CGFloat = 0
        for _ in 0 ..< 24 {
            try await Task.sleep(for: .milliseconds(15))
            let topOffset = topOffsetFromWindowTop(settingsView)
            maxGrowDrift = max(maxGrowDrift, abs(topOffset - expectedTopOffset))
            maxGrowStageLag = max(maxGrowStageLag, abs(stageView.frame.height - rootVC.view.frame.height))
        }
        let settingsWindowHeight = popWindow.frame.height
        #expect(
            settingsWindowHeight - deckWindowHeight > 100,
            "isShown=\(popoverController.isShown) deckH=\(deckWindowHeight) settingsH=\(settingsWindowHeight) expectedTop=\(expectedTopOffset)"
        )
        #expect(
            maxGrowDrift <= 2.0,
            "isShown=\(popoverController.isShown) maxGrowDrift=\(maxGrowDrift) deckH=\(deckWindowHeight) settingsH=\(settingsWindowHeight)"
        )
        #expect(
            maxGrowStageLag <= 2.0,
            "maxGrowStageLag=\(maxGrowStageLag) stageH=\(stageView.frame.height) shellH=\(rootVC.view.frame.height)"
        )

        // Shrink transition: Settings -> Deck
        popoverController.viewModel.returnToDeck()
        let returnedDeckView = try #require(rootVC.activeDestinationViewForTesting)
        var maxShrinkDrift: CGFloat = 0
        var maxShrinkStageLag: CGFloat = 0
        for _ in 0 ..< 24 {
            try await Task.sleep(for: .milliseconds(15))
            let topOffset = topOffsetFromWindowTop(returnedDeckView)
            maxShrinkDrift = max(maxShrinkDrift, abs(topOffset - expectedTopOffset))
            maxShrinkStageLag = max(maxShrinkStageLag, abs(stageView.frame.height - rootVC.view.frame.height))
        }
        #expect(maxShrinkDrift <= 2.0, "maxShrinkDrift=\(maxShrinkDrift)")
        #expect(maxShrinkStageLag <= 2.0, "maxShrinkStageLag=\(maxShrinkStageLag)")
    }

    @Test
    func outgoingViewNeverFlashesOpaqueWhileStillMountedDuringCleanup() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        _ = try await accountStore.upsert(StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        ))

        let suiteName = "test.no-detach-flash.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()

        let viewModel = PassStackViewModel(model: model, settings: settings)
        let controller = PassStackRootViewController(viewModel: viewModel)
        controller.allowsAnimationWithoutVisibleWindowForTesting = true
        controller.shouldReduceMotion = { false }
        controller.loadViewIfNeeded()

        viewModel.presentSettings()
        let outgoingView = try #require(controller.outgoingDestinationViewForTesting)
        #expect(outgoingView.superview != nil)
        #expect(outgoingView.alphaValue == 0)

        final class FlashTracker: @unchecked Sendable {
            var flashedOpaqueWhileMounted = false
        }
        let tracker = FlashTracker()
        let observation = outgoingView.observe(\.alphaValue, options: [.new]) { view, change in
            let newAlpha = change.newValue ?? 0
            MainActor.assumeIsolated {
                if newAlpha > 0.01, view.superview != nil {
                    tracker.flashedOpaqueWhileMounted = true
                }
            }
        }
        defer { observation.invalidate() }

        controller.finishPendingTransition()
        #expect(tracker.flashedOpaqueWhileMounted == false)
        #expect(outgoingView.superview == nil)
        #expect(outgoingView.alphaValue == 1)
    }

    @Test
    func passMotionExitFadeClearsBeforeEnterFadeStarts() {
        let spec = PassMotion.routeTransition(from: .deck, to: .settings, heightDelta: 210)
        #expect(spec.exitFadeDuration <= spec.duration * 0.35)
        #expect(spec.enterFadeDelay > 0)
        #expect(spec.enterFadeDelay < spec.exitFadeDuration)
        #expect(spec.exitSlideDuration > spec.exitFadeDuration)
        #expect(PassMotion.evaluateRouteCurve(0) == 0)
        #expect(PassMotion.evaluateRouteCurve(1) == 1)
        #expect(PassMotion.evaluateRouteCurve(0.5) > 0.8)
    }

    @Test
    func rearCardHidesBodyAtRestAndRevealsDuringDragPeek() {
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages"
        )
        let card = PassCardView(
            accountID: meta.id,
            callbacks: .init(
                onSelect: {},
                onToggleFlip: {},
                onRefresh: {},
                onCopyAppleID: {},
                onCopyDeviceID: {},
                onChooseProbe: {},
                onReauthenticate: {},
                onRequestRemove: {},
                onHeaderMouseDown: { _ in },
                onHeaderMouseDragged: { _ in },
                onHeaderMouseUp: { _ in }
            )
        )
        let presentation = AccountPresentation(account: meta, accountIndex: 0, hidesPersonalInformation: false)
        func makeConfig(isFront: Bool, showsRearBody: Bool) -> PassCardView.Configuration {
            PassCardView.Configuration(
                account: meta,
                presentation: presentation,
                regionCode: "US",
                storefrontName: "United States",
                probeDisplayName: "Pages",
                freshnessText: "just now",
                issueChip: nil,
                rowAccessibilityValue: "$10.00",
                depthFromFront: isFront ? 0 : 1,
                isFront: isFront,
                isFlipped: false,
                isRefreshing: false,
                isHeld: false,
                canReorder: true,
                copiedAppleID: false,
                copiedDeviceID: false,
                hidesPersonalInformation: false,
                recentlySettled: false,
                showsRearBody: showsRearBody
            )
        }

        card.apply(makeConfig(isFront: true, showsRearBody: false), animatedFlip: false)
        let balanceLabel = findSubview(in: card, identifier: "account-detail.balance")
        #expect(balanceLabel != nil)
        #expect(balanceLabel.map { !isHiddenInHierarchy($0) } == true)

        card.apply(makeConfig(isFront: false, showsRearBody: false), animatedFlip: false)
        #expect(balanceLabel.map { isHiddenInHierarchy($0) } == true)

        card.apply(makeConfig(isFront: false, showsRearBody: true), animatedFlip: false)
        #expect(balanceLabel.map { !isHiddenInHierarchy($0) } == true)
    }

    private func findSubview(in root: NSView, identifier: String) -> NSView? {
        if root.accessibilityIdentifier() == identifier { return root }
        for subview in root.subviews {
            if let match = findSubview(in: subview, identifier: identifier) {
                return match
            }
        }
        return nil
    }

    private func isHiddenInHierarchy(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let candidate = current {
            if candidate.isHidden { return true }
            current = candidate.superview
        }
        return false
    }
}

struct TimestampTextTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test
    func freshnessIsRelativeWithinADay() {
        #expect(now.addingTimeInterval(-20).freshnessText(relativeTo: now) == "just now")
        #expect(now.addingTimeInterval(-240).freshnessText(relativeTo: now).contains("4"))
        #expect(now.addingTimeInterval(-25 * 60 * 60).freshnessText(relativeTo: now)
            == now.addingTimeInterval(-25 * 60 * 60).shortTimestamp(relativeTo: now))
    }

    @Test
    func shortTimestampShowsYearOnlyForAnotherYear() {
        let year = String(Calendar.current.component(.year, from: now))
        #expect(!now.addingTimeInterval(-60 * 60).shortTimestamp(relativeTo: now).contains(year))
        let lastYear = Calendar.current.date(byAdding: .year, value: -1, to: now)!
        #expect(lastYear.shortTimestamp(relativeTo: now).contains(String(Calendar.current.component(.year, from: lastYear))))
    }
}
