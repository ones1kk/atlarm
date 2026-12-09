import NotifierCore
import SwiftUI

/// Bottom toolbar: count (opens My Notifications), refresh, about, quit.
struct ToolbarView: View {
    let store: NotificationStore
    let navigation: NavigationModel
    let actions: AppActions

    var body: some View {
        HStack(spacing: 12) {
            Button {
                store.openMyNotifications()
            } label: {
                Label(countText, systemImage: "bell")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Open My Notifications on the web"))

            Spacer()

            Button(action: actions.refresh) {
                Image(systemName: "arrow.clockwise")
                    .symbolEffect(.pulse, isActive: store.isRefreshing)
            }
            .buttonStyle(.borderless)
            .disabled(store.isRefreshing)
            .help(String(localized: "Refresh"))

            Button {
                navigation.route = .about
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "About"))

            Button(action: actions.quit) {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Quit"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var countText: String {
        let count = store.notificationCount
        let hasMore = store.feeds.contains { $0.hasMore }
        if hasMore { return String(localized: "\(count)+ notifications") }
        return count == 1 ? String(localized: "1 notification") : String(localized: "\(count) notifications")
    }
}
