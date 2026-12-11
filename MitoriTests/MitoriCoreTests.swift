//
//  MitoriCoreTests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/03/25.
//

import Foundation
import Security
import Testing

@testable import Mitori

struct AccountStoreTests {
    @Test
    func persistsAndDeletesAccounts() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let store = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe"
        )

        let savedAccounts = try await store.upsert(meta)
        #expect(savedAccounts.count == 1)

        let loadedAccounts = try await store.loadAccounts()
        #expect(loadedAccounts == [meta])

        let remainingAccounts = try await store.deleteAccount(id: meta.id)
        #expect(remainingAccounts.isEmpty)
    }

    @Test
    func reordersAccountsAndPreservesOrderAcrossUpsert() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let store = AccountStore(baseDirectory: tempDirectory)

        var first = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "A", probeBundleID: "")
        first.email = "alpha@example.com"
        first.appleID = "alpha@example.com"
        var second = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "B", probeBundleID: "")
        second.email = "beta@example.com"
        second.appleID = "beta@example.com"
        var third = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "C", probeBundleID: "")
        third.email = "gamma@example.com"
        third.appleID = "gamma@example.com"

        _ = try await store.upsert(first)
        _ = try await store.upsert(second)
        _ = try await store.upsert(third)

        let reordered = try await store.reorderAccounts(orderedIDs: [third.id, first.id])
        #expect(reordered.map(\.id) == [third.id, first.id, second.id])

        // Updating an existing account keeps its reordered slot instead of sorting alphabetically.
        var updatedFirst = first
        updatedFirst.firstName = "Updated"
        let afterUpsert = try await store.upsert(updatedFirst)
        #expect(afterUpsert.map(\.id) == [third.id, first.id, second.id])
        #expect(try await store.loadAccounts().map(\.id) == [third.id, first.id, second.id])
    }

    @Test
    @MainActor
    func reorderAccountsHandlesCaseDuplicateEmailsWithoutCrashing() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        var upper = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "A", probeBundleID: "")
        upper.email = "Alice@example.com"
        upper.appleID = "Alice@example.com"
        var lower = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "B", probeBundleID: "")
        lower.email = "alice@example.com"
        lower.appleID = "alice@example.com"
        var other = StoredAccountMeta(account: sampleAccount(), deviceIdentifier: "C", probeBundleID: "")
        other.email = "bob@example.com"
        other.appleID = "bob@example.com"

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode([upper, lower, other])
        let fileURL = tempDirectory.appendingPathComponent("accounts.json")
        try data.write(to: fileURL, options: .atomic)

        let store = AccountStore(baseDirectory: tempDirectory)
        let reordered = try await store.reorderAccounts(orderedIDs: ["bob@example.com", "alice@example.com"])
        #expect(reordered.map(\.id) == ["bob@example.com", "alice@example.com"])
        #expect(reordered.last?.email == "Alice@example.com")

        // Rewrite duplicate entries and verify MitoriModel + PassStackViewModel reorder without crashing.
        try data.write(to: fileURL, options: .atomic)
        let suiteName = "test.dup-reorder.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)
        let model = MitoriModel(
            accountStore: store,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await model.loadAccountsIfNeeded()
        try await model.reorderAccounts(orderedIDs: ["bob@example.com", "alice@example.com"])
        #expect(model.accounts.map(\.id) == ["bob@example.com", "alice@example.com"])

        try data.write(to: fileURL, options: .atomic)
        let vmModel = MitoriModel(
            accountStore: store,
            secretStore: SecretStore(backend: InMemorySecretBackend()),
            sessionBridge: SessionBridgeStub(),
            settings: settings
        )
        await vmModel.loadAccountsIfNeeded()
        let viewModel = PassStackViewModel(model: vmModel, settings: settings)
        viewModel.reorderAccounts(orderedIDs: ["bob@example.com", "alice@example.com"])
        #expect(viewModel.accounts.map(\.id) == ["bob@example.com", "alice@example.com"])
        try await Task.sleep(for: .milliseconds(50))
    }
}

struct BundledDocumentTests {
    @Test
    func loadsOpenSourceLicenses() {
        #expect(BundledDocument.openSourceLicenses.text().contains("## ApplePackage"))
    }
}

// CI test hosts are signed without entitlements, so the Data Protection Keychain is not available there.
private var testHostHasKeychainEntitlement: Bool {
    guard let task = SecTaskCreateFromSelf(nil) else { return false }
    return SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) != nil
}

@Suite(.enabled(if: testHostHasKeychainEntitlement))
struct KeychainSecretBackendTests {
    @Test
    func roundTripsDataThroughRealKeychain() throws {
        let backend = KeychainSecretBackend(service: "dev.zach.mitori.tests.\(UUID().uuidString)")
        let key = "account.demo@example.com"
        defer { try? backend.removeValue(for: key) }

        #expect(try backend.data(for: key) == nil)

        try backend.set(Data("first".utf8), for: key)
        #expect(try backend.data(for: key) == Data("first".utf8))

        try backend.set(Data("second".utf8), for: key)
        #expect(try backend.data(for: key) == Data("second".utf8))

        try backend.removeValue(for: key)
        #expect(try backend.data(for: key) == nil)

        // Deleting a missing item must stay silent, not throw.
        try backend.removeValue(for: key)
    }
}

struct SecretStoreTests {
    @Test
    func roundTripsSecretsThroughInjectedBackend() async throws {
        let backend = InMemorySecretBackend()
        let store = SecretStore(backend: backend)
        let secret = StoredAccountSecret(account: sampleAccount())
        let accountID = "demo@example.com"

        try await store.save(secret, for: accountID)
        let restored = try await store.loadSecret(for: accountID)

        #expect(restored == secret)
    }

    @Test
    func decodesSecretWrittenByPreviousApplePackageBackedSchema() async throws {
        let account = sampleAccount(cookies: [Cookie(
            name: "session",
            value: "value",
            path: "/",
            domain: ".itunes.apple.com",
            httpOnly: true,
            secure: true
        )])
        let legacy = LegacyStoredAccountSecret(
            password: account.password,
            cookies: account.cookie,
            passwordToken: account.passwordToken,
            directoryServicesIdentifier: account.directoryServicesIdentifier,
            account: account
        )
        let backend = InMemorySecretBackend()
        try backend.set(
            JSONEncoder().encode(legacy),
            for: "account.\(account.email.lowercased())"
        )
        let store = SecretStore(backend: backend)

        let restored = try await store.loadSecret(for: account.email.lowercased())

        #expect(restored == StoredAccountSecret(account: account))
    }
}

@MainActor
struct RefreshSettingsStoreTests {
    @Test
    func defaultsToDisabledHourlyRefresh() {
        let suiteName = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RefreshSettingsStore(defaults: defaults)

        #expect(store.isAutoRefreshEnabled == false)
        #expect(store.autoRefreshInterval == RefreshSettingsStore.defaultInterval)
        #expect(store.isPersonalInformationHidden == false)
    }

    @Test
    func clampsIntervalToMinimum() {
        let suiteName = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RefreshSettingsStore(defaults: defaults)

        store.autoRefreshInterval = 60
        #expect(store.autoRefreshInterval == RefreshSettingsStore.minimumInterval)

        store.autoRefreshInterval = 2 * 60 * 60
        #expect(store.autoRefreshInterval == 2 * 60 * 60)

        // A too-short value written directly to defaults must also be clamped on read.
        defaults.set(120, forKey: "autoRefresh.interval")
        #expect(store.autoRefreshInterval == RefreshSettingsStore.minimumInterval)
    }

    @Test
    func persistsPersonalInformationVisibility() {
        let suiteName = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RefreshSettingsStore(defaults: defaults)
        store.isPersonalInformationHidden = true

        #expect(RefreshSettingsStore(defaults: defaults).isPersonalInformationHidden)
    }
}

struct AccountVisibleIssueTests {
    @Test
    func emptyProbeWithBalanceHasNoVisibleIssue() {
        let snapshot = BalanceSnapshot(
            displayText: "USD 24.90",
            numericValue: Decimal(string: "24.90"),
            currencyCode: "USD",
            fetchedAt: Date(timeIntervalSince1970: 1_743_166_800),
            source: .authentication,
            rawFieldPath: "accountInfo.balance"
        )
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "",
            balanceSnapshot: snapshot,
            lastRefreshAt: snapshot.fetchedAt
        )

        #expect(account.visibleIssue == nil)
        #expect(account.needsProbeBundleID)
        #expect(account.balanceDisplayText != nil)
    }

    @Test
    func leftoverProbeConfigurationIssueIsHiddenWhenProbeIsEmpty() {
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "",
            lastIssue: MitoriError.missingProbeBundleID.refreshIssue(
                at: Date(timeIntervalSince1970: 1_743_166_800)
            )
        )

        #expect(account.visibleIssue == nil)
    }

    @Test
    func configuredProbeIssueIsVisible() {
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe",
            probeAppName: "Pages",
            lastIssue: MitoriError.probeAppNotOwned.refreshIssue(
                at: Date(timeIntervalSince1970: 1_743_166_800)
            )
        )

        #expect(account.visibleIssue?.kind == .probeConfigurationMissing)
    }

    @Test
    func unknownRefreshIssueKindRawValueDecodesToUnknown() throws {
        let data = Data("\"futureIssueKind\"".utf8)
        let decoded = try JSONDecoder().decode(RefreshIssueKind.self, from: data)
        #expect(decoded == .unknown)
    }
}

struct AccountPresentationTests {
    @Test
    func hidesPersonalAccountIdentifiers() {
        let account = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF1234567890",
            probeBundleID: "com.example.probe"
        )
        let visible = AccountPresentation(
            account: account,
            accountIndex: 1,
            hidesPersonalInformation: false
        )

        let hidden = AccountPresentation(
            account: account,
            accountIndex: 1,
            hidesPersonalInformation: true
        )

        #expect(visible.name == account.displayName)
        #expect(visible.windowTitle == account.displayName)
        #expect(visible.appleID == account.appleID)
        #expect(visible.deviceIdentifier == "ABCDEF1234567890")
        #expect(hidden.name == "Account 2")
        #expect(hidden.windowTitle == "Account Details")
        #expect(hidden.appleID == "Hidden")
        #expect(hidden.deviceIdentifier == "Hidden")
    }
}

struct MitoriErrorTests {
    @Test(arguments: [
        (StoreAuthError.codeRequired, MitoriError.twoFactorCodeRequired),
        (.invalid2FACode, .invalidTwoFactorCode),
        (.invalidCredentials, .invalidCredentials),
        (.sessionExpired, .sessionExpired),
        (.probeAppNotOwned, .probeAppNotOwned),
        (.probeAppNotFound("com.example.probe"), .probeAppNotFound("com.example.probe")),
        (.unsupportedStorefront("999999"), .unsupportedStorefront("999999")),
        (.badLogin(message: "Wrong password"), .unknown("Authentication failed: Wrong password")),
        (.transport(URLError(.timedOut)), .network(URLError(.timedOut).localizedDescription)),
        (.redirectExhausted(status: 302), .network("Apple returned too many redirects (HTTP 302).")),
        (.untrustedRedirect(host: "example.com"), .network("Apple returned an untrusted redirect URL.")),
        (.malformedResponse("missing accountInfo"), .unknown("Apple returned an unexpected response: missing accountInfo")),
    ])
    func mapsTypedStoreErrors(error: StoreAuthError, expected: MitoriError) {
        #expect(MitoriError.map(error) == expected)
    }

    @Test(arguments: [
        "Authentication requires verification code",
        "invalid or expired 2FA code (failureType: 5005)",
        "password token is expired",
        "Your password has changed.",
        "unsupported store identifier: 999999",
        "keychain storage failed",
    ])
    func messageTextNeverSelectsAState(message: String) {
        let error = NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: message])

        #expect(MitoriError.map(error) == .unknown(message))
    }

    @Test
    func onlyMapsFileBackedCocoaErrorsToStorage() {
        let fileError = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.fileWriteNoPermission.rawValue
        )
        let propertyListError = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.propertyListReadCorrupt.rawValue
        )

        guard case .storage = MitoriError.map(fileError) else {
            Issue.record("Expected a storage error for a file write failure.")
            return
        }
        guard case .unknown = MitoriError.map(propertyListError) else {
            Issue.record("Expected malformed external data to remain an unknown error.")
            return
        }
    }
}

struct BalanceParserTests {
    @Test(arguments: [
        ("$1,234.56", "1234.56"),
        ("¥1,000", "1000"),
        ("¥1,000,000", "1000000"),
        ("$1,234", "1234"),
        ("1.234,56 €", "1234.56"),
        ("1,50 €", "1.50"),
        ("1.000 €", "1000"),
        ("1.000.000 €", "1000000"),
        ("1 234,56 €", "1234.56"),
        ("1\u{00A0}234,56 €", "1234.56"),
        ("1\u{202F}234,56 €", "1234.56"),
        ("1 000 000 kr", "1000000"),
        ("CHF 1'234.50", "1234.50"),
        ("CHF 1\u{2019}234.50", "1234.50"),
        ("¥0", "0"),
        ("$0.00", "0"),
        ("-12.34", "-12.34"),
    ])
    func parsesAmountSeparators(display: String, expected: String) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["creditDisplay": display],
            format: .xml,
            options: 0
        )

        let snapshot = try BalanceParser.parse(plistData: data, source: .probe)

        #expect(snapshot.numericValue == Decimal(string: expected))
    }

    @Test
    func formatsParsedYenWithThousandsSeparator() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["creditDisplay": "¥1,000"],
            format: .xml,
            options: 0
        )

        let snapshot = try BalanceParser.parse(plistData: data, source: .probe)

        #expect(snapshot.localizedDisplayText(countryCode: "JP") == "¥1,000")
    }

    @Test
    func parsesAuthenticationFixture() throws {
        let data = try FixtureLoader.data(named: "auth_success_balance")
        let snapshot = try BalanceParser.parse(plistData: data, source: .authentication)

        #expect(snapshot.displayText == "USD 24.90")
        #expect(snapshot.currencyCode == "USD")
        #expect(snapshot.numericValue == Decimal(string: "24.90"))
        #expect(snapshot.rawFieldPath == "accountInfo.balance")
    }

    @Test
    func parsesZeroCreditAuthenticationFixture() throws {
        let data = try FixtureLoader.data(named: "auth_success_zero_credit")
        let snapshot = try BalanceParser.parse(plistData: data, source: .authentication)

        #expect(snapshot.numericValue == 0)
        #expect(snapshot.source == .authentication)
        #expect(snapshot.rawFieldPath == "creditDisplay")
    }

    @Test
    func parsesProbeFixture() throws {
        let data = try FixtureLoader.data(named: "probe_success_balance")
        let snapshot = try BalanceParser.parse(plistData: data, source: .probe)

        #expect(snapshot.displayText == "CNY 88.00")
        #expect(snapshot.currencyCode == "CNY")
        #expect(snapshot.numericValue == Decimal(string: "88.00"))
        #expect(snapshot.rawFieldPath == "songList[0].balance")
    }

    @Test
    func treatsEmptyCreditDisplayAsZeroAndIgnoresSentinelBalances() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [
                "creditDisplay": "",
                "creditBalance": "1311811",
                "freeSongBalance": "1311811",
            ],
            format: .xml,
            options: 0
        )

        let snapshot = try BalanceParser.parse(plistData: data, source: .probe)

        #expect(snapshot.displayText == "0")
        #expect(snapshot.numericValue == 0)
        #expect(snapshot.rawFieldPath == "creditDisplay")
    }

    @Test
    func prefersStructuredBalanceOverEmptyCreditDisplay() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [
                "creditDisplay": "",
                "balance": [
                    "display": "USD 4.20",
                    "amount": 4.20,
                    "currency": "USD",
                ],
            ],
            format: .xml,
            options: 0
        )

        let snapshot = try BalanceParser.parse(plistData: data, source: .probe)

        #expect(snapshot.displayText == "USD 4.20")
        #expect(snapshot.numericValue == Decimal(string: "4.2"))
        #expect(snapshot.rawFieldPath == "balance")
    }

    @Test(arguments: [
        (plist(["accountInfo": ["balance": "$1.00"]]), "accountInfo.balance"),
        (plist(["accountInfo": ["creditDisplay": "$1.00"]]), "accountInfo.creditDisplay"),
        (plist(["balance": "$1.00"]), "balance"),
        (plist(["creditDisplay": "$1.00"]), "creditDisplay"),
    ])
    func parsesEachAllowedAuthenticationPath(response: Data, expectedPath: String) throws {
        let snapshot = try BalanceParser.parse(plistData: response, source: .authentication)

        #expect(snapshot.numericValue == 1)
        #expect(snapshot.source == .authentication)
        #expect(snapshot.rawFieldPath == expectedPath)
    }

    @Test(arguments: [
        (plist(["creditDisplay": "$1.00"]), "creditDisplay"),
        (plist(["balance": "$1.00"]), "balance"),
        (plist(["songList": [["creditDisplay": "$1.00"]]]), "songList[0].creditDisplay"),
        (plist(["songList": [["balance": "$1.00"]]]), "songList[0].balance"),
        (plist(["songList": [["metadata": ["creditDisplay": "$1.00"]]]]), "songList[0].metadata.creditDisplay"),
        (plist(["songList": [["metadata": ["balance": "$1.00"]]]]), "songList[0].metadata.balance"),
    ])
    func parsesEachAllowedProbePath(response: Data, expectedPath: String) throws {
        let snapshot = try BalanceParser.parse(plistData: response, source: .probe)

        #expect(snapshot.numericValue == 1)
        #expect(snapshot.source == .probe)
        #expect(snapshot.rawFieldPath == expectedPath)
    }

    @Test
    func authenticationPrefersAccountInfoBalanceOverRootCredit() throws {
        let snapshot = try parse(
            ["creditDisplay": "$1.00", "accountInfo": ["balance": "$2.00"]],
            source: .authentication
        )

        #expect(snapshot.numericValue == 2)
        #expect(snapshot.rawFieldPath == "accountInfo.balance")
    }

    @Test
    func probeIgnoresMisleadingFieldsBeforeAllowedCandidate() throws {
        let snapshot = try parse(
            [
                "accountInfo": ["balance": "$9.00"],
                "aaa": ["balance": "$8.00"],
                "songList": [["balance": "$3.00"]],
            ],
            source: .probe
        )

        #expect(snapshot.numericValue == 3)
        #expect(snapshot.rawFieldPath == "songList[0].balance")
    }

    @Test(arguments: [
        plist(["unrelated": ["balance": "$5.00"]]),
        plist(["unrelated": ["creditDisplay": "$5.00"]]),
        plist(["songList": [["balance": "$5.00"]]]),
        plist(["unrelated": ["creditDisplay": ""]]),
        plist(["accountInfo": ["creditDisplay": ""]]),
        plist(["balance": true]),
        plist([:]),
    ])
    func authenticationWithoutAllowedCandidateHasNoBalance(response: Data) throws {
        #expect(throws: MitoriError.self) {
            try BalanceParser.parse(plistData: response, source: .authentication)
        }
    }

    @Test(arguments: [plist(["creditDisplay": ""]), plist(["creditDisplay": "   "])])
    func emptyAuthenticationCreditMeansZero(response: Data) throws {
        let snapshot = try BalanceParser.parse(plistData: response, source: .authentication)

        #expect(snapshot.numericValue == 0)
        #expect(snapshot.rawFieldPath == "creditDisplay")
    }

    @Test
    func emptyAuthenticationCreditLosesToValidCandidate() throws {
        let snapshot = try parse(
            ["creditDisplay": "", "accountInfo": ["balance": "$5.00"]],
            source: .authentication
        )

        #expect(snapshot.numericValue == 5)
        #expect(snapshot.rawFieldPath == "accountInfo.balance")
    }

    @Test(arguments: [
        plist(["accountInfo": ["balance": "$5.00"]]),
        plist(["unrelated": ["balance": "$5.00"]]),
        plist(["unrelated": ["creditDisplay": "$5.00"]]),
        plist(["unrelated": ["creditDisplay": ""]]),
        plist(["balance": ""]),
        plist(["balance": "   "]),
        plist(["balance": true]),
        plist([:]),
    ])
    func probeWithoutAllowedCandidateHasNoBalance(response: Data) throws {
        #expect(throws: MitoriError.self) {
            try BalanceParser.parse(plistData: response, source: .probe)
        }
    }

    @Test(arguments: [
        (plist(["creditDisplay": " "]), "creditDisplay"),
        (plist(["songList": [["creditDisplay": ""]]]), "songList[0].creditDisplay"),
        (plist(["songList": [["metadata": ["creditDisplay": "\n"]]]]), "songList[0].metadata.creditDisplay"),
    ])
    func emptyProbeCreditMeansZero(response: Data, expectedPath: String) throws {
        let snapshot = try BalanceParser.parse(plistData: response, source: .probe)

        #expect(snapshot.numericValue == 0)
        #expect(snapshot.rawFieldPath == expectedPath)
    }

    @Test
    func emptyProbeCreditLosesToLaterValidCandidate() throws {
        let snapshot = try parse(
            ["creditDisplay": "", "songList": [["metadata": ["balance": "$7.00"]]]],
            source: .probe
        )

        #expect(snapshot.numericValue == 7)
        #expect(snapshot.rawFieldPath == "songList[0].metadata.balance")
    }

    @Test
    func malformedPlistThrows() {
        #expect(throws: (any Error).self) {
            try BalanceParser.parse(plistData: Data("not a plist".utf8), source: .probe)
        }
    }

    private func parse(_ response: [String: Any], source: BalanceSnapshot.Source) throws -> BalanceSnapshot {
        try BalanceParser.parse(plistData: plist(response), source: source)
    }

    @Test
    func formatsBalanceForAccountRegion() {
        let snapshot = BalanceSnapshot(
            displayText: "12.34",
            numericValue: Decimal(string: "12.34"),
            currencyCode: nil,
            fetchedAt: Date(),
            source: .probe,
            rawFieldPath: "creditDisplay"
        )

        #expect(snapshot.localizedDisplayText(countryCode: "TR") == "₺12,34")
        #expect(snapshot.localizedDisplayText(countryCode: "US") == "$12.34")
    }

    @Test
    func preservesAppleCurrencyAndRawFallback() {
        var snapshot = BalanceSnapshot(
            displayText: "USD 12.34",
            numericValue: Decimal(string: "12.34"),
            currencyCode: "USD",
            fetchedAt: Date(),
            source: .probe,
            rawFieldPath: "creditDisplay"
        )

        #expect(snapshot.localizedDisplayText(countryCode: "TR") == "$12,34")

        snapshot.numericValue = nil
        #expect(snapshot.localizedDisplayText(countryCode: "TR") == "USD 12.34")
    }

    @Test
    func ignoresNonISOCurrencyTokensInDisplayText() throws {
        let snapshot = try parse(["creditDisplay": "CDN$ 20.00"], source: .probe)

        #expect(snapshot.numericValue == Decimal(string: "20.00"))
        #expect(snapshot.currencyCode == nil)
    }
}

private func plist(_ object: [String: Any]) -> Data {
    try! PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
}

private final class FixtureBundleToken {}

enum FixtureLoader {
    static func data(named resourceName: String, withExtension fileExtension: String = "plist") throws -> Data {
        guard let url = Bundle(for: FixtureBundleToken.self).url(forResource: resourceName, withExtension: fileExtension) else {
            throw NSError(domain: "FixtureLoader", code: 404)
        }
        return try Data(contentsOf: url)
    }
}

func sampleAccount(cookies: [Cookie] = []) -> Account {
    Account(
        email: "demo@example.com",
        password: "password",
        appleId: "demo@example.com",
        store: "143441",
        firstName: "Demo",
        lastName: "User",
        passwordToken: "token",
        directoryServicesIdentifier: "1234567890",
        cookie: cookies,
        pod: "25"
    )
}

private struct LegacyStoredAccountSecret: Codable {
    var password: String
    var cookies: [Cookie]
    var passwordToken: String
    var directoryServicesIdentifier: String
    var account: Account
}
