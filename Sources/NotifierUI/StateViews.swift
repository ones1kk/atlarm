import NotifierCore
import SwiftUI

struct LoadingView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Loading notifications…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AllReadView: View {
    var body: some View {
        ContentUnavailableView {
            Label("All caught up", systemImage: "checkmark.circle")
        } description: {
            Text("No unread notifications.")
        }
    }
}

/// Full-screen error (every account has the same error, or offline).
struct ErrorStateView: View {
    let error: FeedError
    let onRetry: () -> Void
    let onSignOut: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(ErrorText.title(error), systemImage: ErrorText.symbol(error))
        } description: {
            Text(ErrorText.description(error))
        } actions: {
            HStack {
                if error == .badCredentials || error == .missingSite, let onSignOut {
                    Button("Sign Out", action: onSignOut)
                }
                if error != .offline && error != .missingSite {
                    Button("Try Again", action: onRetry)
                }
            }
        }
    }
}

/// Short banner for one account when other accounts are fine.
struct AccountErrorBanner: View {
    let account: Account
    let error: FeedError

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(account.username).font(.caption.bold())
                Text(ErrorText.title(error)).font(.caption)
            }
        } icon: {
            Image(systemName: ErrorText.symbol(error)).foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }
}

enum ErrorText {
    static func title(_ error: FeedError) -> String {
        switch error {
        case .badCredentials: String(localized: "Invalid credentials")
        case .missingSite: String(localized: "Site address needed")
        case .badRequest: String(localized: "Request failed")
        case .network: String(localized: "Network error")
        case .offline: String(localized: "You are offline")
        case .rateLimited: String(localized: "Too many requests")
        case .unknown: String(localized: "Something went wrong")
        }
    }

    static func description(_ error: FeedError) -> String {
        switch error {
        case .badCredentials:
            String(localized: "The API token was rejected or is missing. It may have expired or been revoked.")
        case .missingSite:
            String(localized: "This account has no Atlassian site. Sign out and sign in again with your site address (your-site.atlassian.net).")
        case .badRequest:
            String(localized: "Atlassian returned an error for the notifications request.")
        case .network:
            String(localized: "Could not reach Atlassian. Retrying shortly.")
        case .offline:
            String(localized: "Notifications will refresh when the connection is back.")
        case .rateLimited:
            String(localized: "Atlassian asked to slow down. Retrying automatically.")
        case .unknown:
            String(localized: "An unexpected error occurred. Retrying on the next refresh.")
        }
    }

    static func symbol(_ error: FeedError) -> String {
        switch error {
        case .badCredentials: "key.slash"
        case .missingSite: "globe"
        case .offline: "wifi.slash"
        case .network: "network.slash"
        case .rateLimited: "hourglass"
        case .badRequest, .unknown: "exclamationmark.triangle"
        }
    }
}
