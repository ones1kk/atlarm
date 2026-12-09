import AppKit
import NotifierCore

/// Opens URLs with the default browser.
@MainActor
public final class WorkspaceLinkOpener: LinkOpening {
    public init() {}

    public func open(_ url: URL, activate: Bool) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activate
        NSWorkspace.shared.open(url, configuration: configuration)
    }
}
