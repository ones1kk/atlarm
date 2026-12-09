import AppKit
import SwiftUI

/// Version, project link and the non-affiliation disclaimer.
struct AboutView: View {
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                Spacer()
            }
            .padding(12)

            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text(AppInfo.name).font(.title.bold())
                    Text(versionText)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Text("Native macOS menu bar app for Jira & Confluence notifications.")
                        .multilineTextAlignment(.center)

                    Button("View on GitHub") { NSWorkspace.shared.open(AppInfo.repositoryURL) }
                        .buttonStyle(.link)

                    Divider()

                    Text("Atlarm is an independent open-source project. It is not affiliated with, endorsed by, or sponsored by Atlassian. Atlassian, Jira and Confluence are trademarks of Atlassian Pty Ltd, used here only to describe compatibility.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Notification API usage is adapted from Atlassify (MIT License).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
            }
        }
    }

    private var versionText: String {
        if let build = AppInfo.build {
            return String(localized: "Version \(AppInfo.version) (\(build))")
        }
        return String(localized: "Version \(AppInfo.version)")
    }
}
