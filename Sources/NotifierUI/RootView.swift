import NotifierCore
import SwiftUI

/// Switches between login, notifications and about inside the popover.
public struct RootView: View {
    let accounts: AccountStore
    let store: NotificationStore
    let navigation: NavigationModel
    let actions: AppActions

    public init(accounts: AccountStore, store: NotificationStore, navigation: NavigationModel, actions: AppActions) {
        self.accounts = accounts
        self.store = store
        self.navigation = navigation
        self.actions = actions
    }

    public var body: some View {
        Group {
            if navigation.route == .about {
                AboutView(onBack: { navigation.route = .notifications })
            } else if accounts.accounts.isEmpty {
                LoginView(accounts: accounts, onLogin: actions.didLogin, onQuit: actions.quit)
            } else {
                VStack(spacing: 0) {
                    NotificationListView(accounts: accounts, store: store, actions: actions)
                    Divider()
                    ToolbarView(store: store, navigation: navigation, actions: actions)
                }
            }
        }
        .frame(width: 420, height: 560)
    }
}
