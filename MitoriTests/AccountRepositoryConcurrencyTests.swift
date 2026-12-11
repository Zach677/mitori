//
//  AccountRepositoryConcurrencyTests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/07/18.
//

import Combine
import Foundation
import Testing

@testable import Mitori

@MainActor
struct AccountRepositoryConcurrencyTests {
    @Test
    func queuedProbeEditPreservesRefreshFieldsFromLatestMetadata() async throws {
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
        let accountStore = AccountStore(baseDirectory: tempDirectory) { data, url in
            writeGate.suspend()
            try data.write(to: url, options: .atomic)
        }
        let secretStore = SecretStore(backend: InMemorySecretBackend())
        let secret = StoredAccountSecret(account: sampleAccount())
        try await secretStore.save(secret, for: meta.id)

        let refreshDate = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = BalanceSnapshot(
            displayText: "USD 42.00",
            numericValue: 42,
            currencyCode: "USD",
            fetchedAt: refreshDate,
            source: .probe,
            rawFieldPath: "creditDisplay"
        )
        var refreshedMeta = meta
        refreshedMeta.balanceSnapshot = snapshot
        refreshedMeta.lastRefreshAt = refreshDate
        let bridge = SessionBridgeStub(refreshResult: SessionRefreshResult(
            meta: refreshedMeta,
            secret: secret
        ))
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: bridge
        )
        await model.loadAccountsIfNeeded()

        let refresh = Task {
            await model.refreshAccount(id: meta.id, isManualRefresh: true)
        }
        await Task.detached {
            writeGate.waitUntilStarted()
        }.value
        defer { writeGate.release() }

        let (mutationStarted, mutationStartedContinuation) = AsyncStream<Void>.makeStream()
        let mutationStartedCancellable = model.changeEvents.sink { _ in
            guard model.refreshState(for: meta.id) != .refreshing else { return }
            mutationStartedContinuation.yield()
            mutationStartedContinuation.finish()
        }
        defer { mutationStartedCancellable.cancel() }

        let probeEdit = Task {
            try await model.saveProbeBundleID("com.example.new-probe", for: meta.id)
        }
        for await _ in mutationStarted {
            break
        }

        writeGate.release()
        await refresh.value
        try await probeEdit.value

        let stored = try #require(model.account(with: meta.id))
        #expect(stored.probeBundleID == "com.example.new-probe")
        #expect(stored.balanceSnapshot == snapshot)
        #expect(stored.lastRefreshAt == refreshDate)
    }

    @Test
    func failedRefreshKeepsProbeEditThatReachedDiskDuringRefresh() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe"
        )
        _ = try await accountStore.upsert(meta)
        let secretStore = SecretStore(backend: InMemorySecretBackend())
        try await secretStore.save(StoredAccountSecret(account: sampleAccount()), for: meta.id)

        let bridge = SessionBridgeStub()
        bridge.beforeRefresh = {
            var edited = meta
            edited.probeBundleID = "com.example.new-probe"
            _ = try? await accountStore.upsert(edited)
        }
        bridge.refreshHandler = { _ in throw MitoriError.network("offline") }
        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: bridge
        )
        await model.loadAccountsIfNeeded()

        await model.refreshAccount(id: meta.id, isManualRefresh: true)

        let stored = try #require(try await accountStore.loadAccounts().first)
        #expect(stored.probeBundleID == "com.example.new-probe")
        #expect(stored.lastIssue?.kind == .network)
        #expect(stored.consecutiveFailureCount == 1)
    }

    @Test
    func concurrentAutoRefreshToggleSurvivesInFlightRefreshCommit() async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let accountStore = AccountStore(baseDirectory: tempDirectory)
        let meta = StoredAccountMeta(
            account: sampleAccount(),
            deviceIdentifier: "ABCDEF123456",
            probeBundleID: "com.example.probe"
        )
        _ = try await accountStore.upsert(meta)
        let secretStore = SecretStore(backend: InMemorySecretBackend())
        let secret = StoredAccountSecret(account: sampleAccount())
        try await secretStore.save(secret, for: meta.id)

        let refreshDate = Date(timeIntervalSince1970: 1_800_000_000)
        let newSnapshot = BalanceSnapshot(
            displayText: "USD 99.00",
            numericValue: 99,
            currencyCode: "USD",
            fetchedAt: refreshDate,
            source: .probe,
            rawFieldPath: "creditDisplay"
        )
        let gate = RefreshGate()
        let bridge = SessionBridgeStub()
        bridge.beforeRefresh = {
            await gate.suspend()
        }
        bridge.refreshHandler = { staleMeta in
            var updated = staleMeta
            updated.balanceSnapshot = newSnapshot
            updated.lastRefreshAt = refreshDate
            return SessionRefreshResult(meta: updated, secret: secret)
        }

        let model = MitoriModel(
            accountStore: accountStore,
            secretStore: secretStore,
            sessionBridge: bridge
        )
        await model.loadAccountsIfNeeded()

        let refreshTask = Task {
            await model.refreshAccount(id: meta.id, isManualRefresh: true)
        }
        await gate.waitUntilStarted()
        defer { gate.release() }

        try await model.setAutoRefreshEnabled(false, for: meta.id)
        #expect(model.account(with: meta.id)?.allowsAutoRefresh == false)

        gate.release()
        await refreshTask.value

        let inMemory = try #require(model.account(with: meta.id))
        #expect(inMemory.allowsAutoRefresh == false)
        #expect(inMemory.balanceSnapshot == newSnapshot)

        let onDisk = try #require(try await accountStore.loadAccounts().first)
        #expect(onDisk.allowsAutoRefresh == false)
        #expect(onDisk.balanceSnapshot == newSnapshot)
    }
}
