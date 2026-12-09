import Foundation
import Observation

/// Result of one `refresh()` call, used by `PollingScheduler`.
public struct RefreshOutcome: Sendable, Equatable {
    /// False when the refresh was skipped (already running, offline, no accounts) or discarded.
    public var didRun: Bool
    /// At least one account failed with a network error. The scheduler retries once after 30 s.
    public var hadNetworkError: Bool

    public init(didRun: Bool, hadNetworkError: Bool) {
        self.didRun = didRun
        self.hadNetworkError = hadNetworkError
    }

    public static let skipped = RefreshOutcome(didRun: false, hadNetworkError: false)
}

/// Notifications of every account, read/unread actions and new-notification alerts (plan 6.3).
@MainActor
@Observable
public final class NotificationStore {
    /// Unfiltered data in account order. Rows are drawn sorted by `order`.
    public private(set) var feeds: [AccountFeed] = []
    public private(set) var isRefreshing = false
    /// False until the first refresh finishes. The UI shows a loading state until then.
    public private(set) var hasCompletedInitialLoad = false
    public private(set) var lastSuccessfulRefresh: Date?
    /// Read/unread failures by notification id (plan 2.10 step 5).
    public private(set) var markFailures: [String: FeedError] = [:]
    /// Updated by the network monitor. Refreshes are skipped while offline.
    public var isOnline = true
    public var settings: AppSettings

    @ObservationIgnored private let accountStore: AccountStore
    @ObservationIgnored private let client: any AtlassianClientProtocol
    @ObservationIgnored private let transformer: NotificationTransformer
    @ObservationIgnored private let presenter: any NotificationPresenting
    @ObservationIgnored private let linkOpener: (any LinkOpening)?
    @ObservationIgnored private let appName: String
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Bumped when a read action starts. A refresh that started earlier drops its result.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var detector = NewNotificationDetector()
    @ObservationIgnored private var rateLimitedUntil: [String: Date] = [:]

    public init(
        accountStore: AccountStore,
        client: any AtlassianClientProtocol,
        presenter: any NotificationPresenting,
        linkOpener: (any LinkOpening)? = nil,
        settings: AppSettings = .default,
        transformer: NotificationTransformer = NotificationTransformer(),
        appName: String = "Atlarm",
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.accountStore = accountStore
        self.client = client
        self.presenter = presenter
        self.linkOpener = linkOpener
        self.settings = settings
        self.transformer = transformer
        self.appName = appName
        self.now = now
    }

    // MARK: - Derived state

    public var notificationCount: Int { feeds.reduce(0) { $0 + $1.notifications.count } }

    public var statusSnapshot: StatusSnapshot {
        StatusSnapshot(
            count: notificationCount,
            hasMore: feeds.contains { $0.hasMore },
            hasAnyError: feeds.contains { $0.error != nil },
            isOnline: isOnline)
    }

    /// Error shown over the whole list: offline, or every account failed with the same kind.
    public var globalError: FeedError? {
        if !isOnline { return .offline }
        guard let first = feeds.first?.error else { return nil }
        return feeds.allSatisfy { $0.error?.kind == first.kind } ? first : nil
    }

    // MARK: - Refresh

    /// Fetches every account. Only one refresh runs at a time; extra calls return `.skipped`.
    @discardableResult
    public func refresh() async -> RefreshOutcome {
        guard !isRefreshing else { return .skipped }
        let accounts = accountStore.accounts
        guard !accounts.isEmpty else {
            feeds = []
            return .skipped
        }
        guard isOnline else { return .skipped }

        isRefreshing = true
        defer { isRefreshing = false }
        let startGeneration = generation
        let startedAt = now()
        let settings = self.settings
        let previousFeeds = Dictionary(feeds.map { ($0.account.key, $0) }, uniquingKeysWith: { a, _ in a })

        // Prepare per-account work on the main actor, then fetch in parallel.
        enum Work: Sendable {
            case fetch(Account, Credentials)
            case skipRateLimited(Account, Date)
            case fail(Account, FeedError)
        }
        let work: [Work] = accounts.map { account in
            if let until = rateLimitedUntil[account.key], until > startedAt {
                return .skipRateLimited(account, until)
            }
            do {
                return .fetch(account, try accountStore.credentials(for: account))
            } catch {
                // Keychain errors and missing tokens both need the user to re-enter the token.
                return .fail(account, .badCredentials)
            }
        }

        let fetcher = AccountFeedFetcher(client: client)
        let transformer = self.transformer
        let results = await withTaskGroup(of: (Int, AccountFeed).self) { group in
            for (index, item) in work.enumerated() {
                group.addTask {
                    switch item {
                    case let .fetch(account, credentials):
                        do {
                            let result = try await fetcher.fetch(
                                account: account, credentials: credentials,
                                flat: settings.flat, readState: settings.fetchReadState)
                            let notifications = await transformer.transform(
                                result.nodes, accountKey: account.key, cloudIDs: result.cloudIDByNotificationID)
                            return (index, AccountFeed(account: account, notifications: notifications, hasMore: result.hasMore))
                        } catch {
                            return (index, AccountFeed(account: account, error: FeedError(error)))
                        }
                    case let .skipRateLimited(account, until):
                        let previous = previousFeeds[account.key]
                        return (index, AccountFeed(
                            account: account, notifications: previous?.notifications ?? [],
                            hasMore: previous?.hasMore ?? false, error: .rateLimited(until: until)))
                    case let .fail(account, error):
                        return (index, AccountFeed(account: account, error: error))
                    }
                }
            }
            var collected: [(Int, AccountFeed)] = []
            for await item in group { collected.append(item) }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }

        // A read action started while fetching: this result may undo its optimistic update.
        guard generation == startGeneration else { return .skipped }

        var newFeeds = results
        // Accounts may have been removed while fetching.
        let currentKeys = Set(accountStore.accounts.map(\.key))
        newFeeds.removeAll { !currentKeys.contains($0.account.key) }
        OrderStabilizer.assignOrder(&newFeeds, groupByProduct: settings.groupNotificationsByProduct,
                                    alphabetical: settings.groupNotificationsByProductAlphabetically)

        var hadNetworkError = false
        var anySuccess = false
        var newNotifications: [AppNotification] = []
        for feed in newFeeds {
            switch feed.error {
            case .none:
                anySuccess = true
                newNotifications += detector.detect(accountKey: feed.account.key, notifications: feed.notifications)
            case .rateLimited(let until)?:
                // Skip this account until Retry-After, or 60 s when the header was missing.
                if (rateLimitedUntil[feed.account.key] ?? .distantPast) <= startedAt {
                    rateLimitedUntil[feed.account.key] = until ?? startedAt.addingTimeInterval(60)
                }
            case .network?:
                hadNetworkError = true
            default:
                break
            }
        }
        rateLimitedUntil = rateLimitedUntil.filter { $0.value > startedAt }

        feeds = newFeeds
        hasCompletedInitialLoad = true
        if anySuccess { lastSuccessfulRefresh = startedAt }

        // Drop failure marks of notifications that are gone.
        let presentIDs = Set(newFeeds.flatMap { $0.notifications.map(\.id) })
        markFailures = markFailures.filter { presentIDs.contains($0.key) }

        // Do not alert when every account failed (plan 2.11).
        if anySuccess, settings.showSystemNotifications,
           let content = SystemNotificationContent.make(
               for: newNotifications,
               accountID: newFeeds.first { $0.account.key == newNotifications.first?.accountKey }?.account.id ?? "",
               appName: appName) {
            presenter.present(content)
        }

        return RefreshOutcome(didRun: true, hadNetworkError: hadNetworkError)
    }

    /// Call after accounts were added or removed.
    public func accountsDidChange() {
        let keys = Set(accountStore.accounts.map(\.key))
        for feed in feeds where !keys.contains(feed.account.key) {
            detector.forget(accountKey: feed.account.key)
            rateLimitedUntil[feed.account.key] = nil
        }
        feeds.removeAll { !keys.contains($0.account.key) }
    }

    /// Asks for notification permission. Called right after the first successful login.
    public func requestNotificationAuthorization() {
        presenter.requestAuthorization()
    }

    // MARK: - Open

    /// Opens the notification's link, marking it read first when `markAsReadOnOpen` is on.
    public func open(_ notification: AppNotification) {
        if settings.markAsReadOnOpen, notification.readState == .unread {
            markRead([notification])
        }
        linkOpener?.open(NotificationLinkResolver.url(for: notification), activate: settings.openLinks == .foreground)
    }

    public func openMyNotifications() {
        linkOpener?.open(NotificationLinkResolver.myNotificationsURL, activate: settings.openLinks == .foreground)
    }

    // MARK: - Read state

    /// Optimistically updates the list right away; the returned task finishes when the server
    /// calls are done and failed batches have been rolled back.
    @discardableResult
    public func markRead(_ notifications: [AppNotification]) -> Task<Void, Never> {
        setReadState(notifications, to: .read)
    }

    @discardableResult
    public func markUnread(_ notifications: [AppNotification]) -> Task<Void, Never> {
        setReadState(notifications, to: .unread)
    }

    private func setReadState(_ targets: [AppNotification], to state: ReadState) -> Task<Void, Never> {
        guard let accountKey = targets.first?.accountKey,
              targets.allSatisfy({ $0.accountKey == accountKey }),
              let account = feeds.first(where: { $0.account.key == accountKey })?.account
        else { return Task {} }

        generation += 1

        // Use the current copies so rollback restores what was on screen.
        let current = Dictionary(feeds.flatMap(\.notifications).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let originals = targets.map { current[$0.id] ?? $0 }
        let remove = state == .read && !settings.delayNotificationState && settings.fetchOnlyUnreadNotifications
        applyOptimistic(originals, state: state, remove: remove)
        for n in originals { markFailures[n.id] = nil }

        let credentials: Credentials
        do {
            credentials = try accountStore.credentials(for: account)
        } catch {
            rollback(originals, errors: Dictionary(originals.map { ($0.id, FeedError.badCredentials) }, uniquingKeysWith: { a, _ in a }))
            return Task {}
        }

        let batches = Self.batchesByCloudID(originals, account: account)
        let client = self.client
        // Unread actions look up every group member; read actions follow the fetch filter.
        let groupReadState: ReadState? = state == .read ? settings.fetchReadState : nil

        return Task { @MainActor [weak self] in
            let failures = await withTaskGroup(of: [String: FeedError].self) { group in
                for (cloudID, notifications) in batches {
                    group.addTask {
                        await Self.send(state, notifications, cloudID: cloudID, groupReadState: groupReadState,
                                        credentials: credentials, client: client)
                    }
                }
                var all: [String: FeedError] = [:]
                for await failed in group { all.merge(failed) { a, _ in a } }
                return all
            }
            guard let self, !failures.isEmpty else { return }
            self.rollback(originals.filter { failures[$0.id] != nil }, errors: failures)
        }
    }

    private func applyOptimistic(_ targets: [AppNotification], state: ReadState, remove: Bool) {
        let ids = Set(targets.map(\.id))
        for index in feeds.indices {
            if remove {
                feeds[index].notifications.removeAll { ids.contains($0.id) }
            } else {
                for i in feeds[index].notifications.indices where ids.contains(feeds[index].notifications[i].id) {
                    feeds[index].notifications[i].readState = state
                }
            }
        }
    }

    /// Puts failed notifications back the way they were and records why.
    private func rollback(_ originals: [AppNotification], errors: [String: FeedError]) {
        for original in originals {
            guard let feedIndex = feeds.firstIndex(where: { $0.account.key == original.accountKey }) else { continue }
            var list = feeds[feedIndex].notifications
            if let i = list.firstIndex(where: { $0.id == original.id }) {
                list[i].readState = original.readState
            } else {
                list.append(original)
                list.sort { $0.order < $1.order }
            }
            feeds[feedIndex].notifications = list
            markFailures[original.id] = errors[original.id] ?? .unknown
        }
    }

    /// Splits notifications by site: the host of `url` matched case-insensitively against the
    /// account's resolved sites, otherwise the site the notification was fetched from, otherwise
    /// the account's first site. Mutations stay routed like the fetch; nil only when the account
    /// has no resolved site at all.
    static func batchesByCloudID(_ notifications: [AppNotification], account: Account) -> [(String?, [AppNotification])] {
        var order: [String?] = []
        var batches: [String?: [AppNotification]] = [:]
        for n in notifications {
            let host = n.url.flatMap(URL.init(string:))?.host()?.lowercased()
            let matched = host.flatMap { host in
                account.hostnameHints.first { $0.hostname.lowercased() == host && $0.cloudID != nil }?.cloudID
            }
            let cloudID = matched ?? n.cloudID ?? account.cloudIDs.first
            if batches[cloudID] == nil { order.append(cloudID) }
            batches[cloudID, default: []].append(n)
        }
        return order.map { ($0, batches[$0]!) }
    }

    /// Sends one batch. Returns failures by notification id; empty means success.
    ///
    /// A failed group lookup fails only that notification, and no mutation is sent when there
    /// are no ids left (plan 3.2), so the screen never shows "read" for something the server
    /// did not change.
    private nonisolated static func send(
        _ state: ReadState, _ notifications: [AppNotification], cloudID: String?, groupReadState: ReadState?,
        credentials: Credentials, client: any AtlassianClientProtocol
    ) async -> [String: FeedError] {
        var failures: [String: FeedError] = [:]
        var ids: [String] = []
        var included: [AppNotification] = []
        for n in notifications {
            if n.group.isGroup {
                do {
                    ids += try await client.notificationIDs(
                        credentials, groupID: n.group.id, groupSize: n.group.size, readState: groupReadState, cloudID: cloudID)
                    included.append(n)
                } catch {
                    failures[n.id] = FeedError(error)
                }
            } else {
                ids.append(n.id)
                included.append(n)
            }
        }
        guard !ids.isEmpty else { return failures }
        do {
            switch state {
            case .read: try await client.markAsRead(credentials, ids: ids, cloudID: cloudID)
            case .unread: try await client.markAsUnread(credentials, ids: ids, cloudID: cloudID)
            }
        } catch {
            for n in included { failures[n.id] = FeedError(error) }
        }
        return failures
    }
}
