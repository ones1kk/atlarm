import AppKit
import NotifierCore
import SwiftUI

/// Site + e-mail + API token sign-in (plan 2.16). The site is required: notification calls are
/// always routed to it.
struct LoginView: View {
    let accounts: AccountStore
    let onLogin: () -> Void
    let onQuit: () -> Void

    @State private var siteHostname = ""
    @State private var username = ""
    @State private var token = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 28))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text(AppInfo.name).font(.title2.bold())
                    Text("Sign in with your Atlassian account").foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Atlassian site").font(.caption).foregroundStyle(.secondary)
                TextField("your-site.atlassian.net", text: $siteHostname)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.URL)
                Text("Email").font(.caption).foregroundStyle(.secondary)
                TextField("you@example.com", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.username)
                Text("API token").font(.caption).foregroundStyle(.secondary)
                SecureField("API token", text: $token)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submit)
            }

            // G2 (scoped tokens) has not been verified yet, so a token without scopes is the safe default.
            Text("Create an API token without scopes and paste it here. Tokens expire after at most one year; set a reminder to replace it.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Create API token") { NSWorkspace.shared.open(Links.createToken) }
                Button("Help") { NSWorkspace.shared.open(Links.tokenHelp) }
                    .buttonStyle(.link)
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            HStack {
                Button("Quit", action: onQuit)
                Spacer()
                if isSubmitting { ProgressView().controlSize(.small) }
                Button("Sign In", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSubmitting || siteHostname.isEmpty || username.isEmpty || token.isEmpty)
            }
        }
        .padding(20)
    }

    private func submit() {
        guard !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                try await accounts.login(username: username, token: token, siteHostname: siteHostname)
                token = ""
                onLogin()
            } catch let error as AccountStoreError {
                errorMessage = Self.message(for: error)
            } catch {
                errorMessage = String(localized: "Something went wrong. Please try again.")
            }
        }
    }

    static func message(for error: AccountStoreError) -> String {
        switch error {
        case .emptyUsernameOrToken:
            String(localized: "Enter your email and API token.")
        case .invalidSiteHostname:
            String(localized: "Enter your Atlassian site address, for example your-site.atlassian.net.")
        case .unresolvedSiteHostname:
            String(localized: "Could not find an Atlassian site at this address.")
        case .duplicateAccount:
            String(localized: "This account is already signed in.")
        case .missingAccountID, .api(.unauthorized), .api(.graphQL):
            String(localized: "The email or API token is not valid.")
        case .api(.transport):
            String(localized: "Could not reach Atlassian. Check your network connection.")
        case .api(.rateLimited):
            String(localized: "Too many requests. Try again in a minute.")
        case .tokenStore:
            String(localized: "Could not save the token to the Keychain.")
        case .missingToken, .api:
            String(localized: "Something went wrong. Please try again.")
        }
    }
}
