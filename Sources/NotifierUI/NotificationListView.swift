import NotifierCore
import SwiftUI

/// Notification rows of every account in stable `order` (plan 2.9).
struct NotificationListView: View {
    let accounts: AccountStore
    let store: NotificationStore
    let actions: AppActions

    var body: some View {
        if !store.hasCompletedInitialLoad && store.isOnline {
            LoadingView()
        } else if let error = store.globalError {
            ErrorStateView(error: error, onRetry: actions.refresh, onSignOut: signOut)
        } else if store.notificationCount == 0 && !store.feeds.contains(where: { $0.error != nil }) {
            AllReadView()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(store.feeds) { feed in
                        if let error = feed.error {
                            AccountErrorBanner(account: feed.account, error: error)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        ForEach(feed.notifications.sorted { $0.order < $1.order }) { notification in
                            NotificationRowView(
                                notification: notification,
                                failure: store.markFailures[notification.id],
                                onOpen: { withAnimation(.easeOut(duration: 0.35)) { store.open(notification) } },
                                onToggleRead: { toggleRead(notification) })
                            .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
                            Divider().padding(.leading, 56)
                        }
                    }
                }
            }
        }
    }

    private func toggleRead(_ notification: AppNotification) {
        // The 350 ms removal animation wraps the optimistic update.
        withAnimation(.easeOut(duration: 0.35)) {
            if notification.readState == .unread {
                _ = store.markRead([notification])
            } else {
                _ = store.markUnread([notification])
            }
        }
    }

    private func signOut() {
        for account in accounts.accounts { accounts.remove(account) }
        store.accountsDidChange()
    }
}
