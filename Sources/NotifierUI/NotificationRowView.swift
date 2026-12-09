import NotifierCore
import SwiftUI

struct NotificationRowView: View {
    let notification: AppNotification
    let failure: FeedError?
    let onOpen: () -> Void
    let onToggleRead: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(url: notification.actor.avatarURL, shape: ProductDisplayRules.avatarShape(notification))

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(notification.message)
                        .font(.callout.weight(notification.readState == .unread ? .semibold : .regular))
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(notification.updatedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                let bodyLine = ProductDisplayRules.bodyLine(notification)
                if !bodyLine.isEmpty {
                    Text(bodyLine)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 4) {
                    Image(systemName: notification.product.symbolName)
                        .help(notification.product.displayName)
                    Text(ProductDisplayRules.footerLine(notification)).lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let summary = GroupSummary(notification.group) {
                    Text(Self.text(for: summary))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let failure {
                    Label(ErrorText.title(failure), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .help(ErrorText.description(failure))
                }
            }

            Button(action: onToggleRead) {
                Image(systemName: notification.readState == .unread ? "checkmark.circle" : "circle.dashed")
                    .font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .help(notification.readState == .unread ? String(localized: "Mark as read") : String(localized: "Mark as unread"))
            .opacity(isHovering ? 1 : 0.35)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .background(isHovering ? Color.primary.opacity(0.06) : .clear)
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    static func text(for summary: GroupSummary) -> String {
        switch summary {
        case let .fromActor(count, name, andOthers):
            switch (count == 1, andOthers) {
            case (true, false): String(localized: "+1 update from \(name)")
            case (true, true): String(localized: "+1 update from \(name) and others")
            case (false, false): String(localized: "+\(count) updates from \(name)")
            case (false, true): String(localized: "+\(count) updates from \(name) and others")
            }
        case let .others(count):
            count == 1 ? String(localized: "+1 other update") : String(localized: "+\(count) other updates")
        }
    }
}

struct AvatarView: View {
    let url: URL?
    let shape: AvatarShape

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(shape == .square ? AnyShape(RoundedRectangle(cornerRadius: 6)) : AnyShape(Circle()))
    }
}
