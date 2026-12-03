import Foundation
import PolyKit

/// Owns provider polling and persistence inside the launchd-managed process.
actor UsageRecorder {
    private static let backgroundRefreshInterval: TimeInterval = 180
    private static let claudeBackgroundRefreshInterval: TimeInterval = 300
    private static let popoverRefreshInterval: TimeInterval = 60
    private static let defaultRetryDelay: TimeInterval = 300
    private static let schedulerResolution: TimeInterval = 15
    private static let stalenessGrace: TimeInterval = 15 * 60

    private let repository: UsageRepository = .init()
    private var states: Dictionary = .init(uniqueKeysWithValues: Provider.allCases.map { ($0, ProviderState.loading) })
    private var lastAttempt: [Provider: Date] = [:]
    private var retryAfter: [Provider: Date] = [:]
    private var refreshingProviders: Set<Provider> = []
    private var schedulerTask: Task<Void, Never>?

    private static func isFreshEnough(_ snapshot: UsageSnapshot) -> Bool {
        Date.now.timeIntervalSince(snapshot.capturedAt) < self.stalenessGrace
    }

    private nonisolated static func load(_ provider: Provider) async -> ProviderState {
        guard let fetcher = UsageProviderRegistry.shared.fetcher(for: provider) else {
            return .failed(.credentialsUnreadable("No client registered for \(provider.displayName)"))
        }
        do {
            let snapshot = try await fetcher()
            return .loaded(snapshot)
        } catch {
            logger.warning("Usage fetch failed: \(error.message)")
            return .failed(error)
        }
    }

    func start() async {
        guard self.schedulerTask == nil else { return }

        for (provider, snapshot) in await self.repository.snapshots {
            self.states[provider] = .loaded(snapshot)
        }

        self.schedulerTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshDueProviders(forPopover: false)
                try? await Task.sleep(for: .seconds(Self.schedulerResolution))
            }
        }
        logger.info("Background recorder started.")
    }

    func dashboard() async -> AgentDashboard {
        let samples = await self.repository.samples
        return AgentDashboard(
            states: self.states,
            samples: samples,
            refreshingProviders: self.refreshingProviders,
            lastAttempts: self.lastAttempt,
            generatedAt: .now,
            throttledProviders: Set(self.retryAfter.keys),
        )
    }

    func handle(_ operation: AgentOperation) async -> AgentDashboard {
        switch operation {
        case .state:
            break
        case .refresh:
            await self.refresh(Provider.allCases)
        case .refreshForPopover:
            await self.refreshDueProviders(forPopover: true)
        }
        return await self.dashboard()
    }

    private func refreshDueProviders(forPopover: Bool) async {
        let now = Date.now
        let due = Provider.allCases.filter { provider in
            let maximumAge: TimeInterval = if forPopover {
                Self.popoverRefreshInterval
            } else {
                provider == .claude ? Self.claudeBackgroundRefreshInterval : Self.backgroundRefreshInterval
            }
            if let attempted = self.lastAttempt[provider], now.timeIntervalSince(attempted) < maximumAge {
                return false
            }
            guard let capturedAt = self.states[provider]?.snapshot?.capturedAt else { return true }
            return now.timeIntervalSince(capturedAt) >= maximumAge
        }
        await self.refresh(due)
    }

    private func refresh(_ providers: [Provider]) async {
        let attemptedAt = Date.now
        let providers = providers.filter {
            !self.refreshingProviders.contains($0) && (self.retryAfter[$0] ?? .distantPast) <= attemptedAt
        }
        guard !providers.isEmpty else { return }

        for provider in providers {
            self.lastAttempt[provider] = attemptedAt
            self.refreshingProviders.insert(provider)
        }

        await withTaskGroup(of: (Provider, ProviderState).self) { group in
            for provider in providers {
                group.addTask { await (provider, Self.load(provider)) }
            }
            for await (provider, result) in group {
                await self.apply(result, for: provider)
                self.refreshingProviders.remove(provider)
            }
        }
    }

    private func apply(_ result: ProviderState, for provider: Provider) async {
        if case let .failed(.rateLimited(retryAt)) = result {
            let cachedSnapshots = await self.repository.snapshots
            self.retryAfter[provider] = retryAt ?? .now.addingTimeInterval(Self.defaultRetryDelay)
            if let lastGood = self.states[provider]?.snapshot ?? cachedSnapshots[provider] {
                self.states[provider] = .loaded(lastGood)
            } else {
                self.states[provider] = result
            }
            return
        }

        self.retryAfter[provider] = nil
        switch result {
        case let .loaded(snapshot):
            await self.repository.record(snapshot)
            self.states[provider] = .loaded(snapshot)

        case let .failed(error) where error.isTransient:
            let cachedSnapshots = await self.repository.snapshots
            let lastGood = self.states[provider]?.snapshot ?? cachedSnapshots[provider]
            if let lastGood, Self.isFreshEnough(lastGood) {
                self.states[provider] = .loaded(lastGood)
            } else {
                self.states[provider] = .failed(error)
            }

        case let .failed(error):
            self.states[provider] = .failed(error)

        case .loading:
            break
        }
    }
}
