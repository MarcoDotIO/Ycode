import AppKit
import YcodeIDECore

/// The Settings window keeps its size across launches (beta 6,
/// `WindowSizeMemory.settings`): it opens at the size it was left at
/// (within 710 × 452 and its maximum), and the size is kept when a resize
/// ends and when the window closes.
extension SettingsWindowController {
    /// Where the size is kept (test runs keep none unless a test sets its own).
    static var sizeDefaults: UserDefaults? = WorkspaceWindowController.isTestProcess ? nil : Preferences.shared.defaults

    /// Opens at the kept size and keeps it from now on. Called once from `init`.
    func installSizeMemory() {
        guard let window else { return }
        if let defaults = Self.sizeDefaults, let size = WindowSizeMemory.settings.load(from: defaults) {
            window.setContentSize(size)
        }
        let save: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.keepSize() } }
        let center = NotificationCenter.default
        sizeMemoryTokens = [center.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main, using: save),
                            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main, using: save)]
    }

    /// Keeps the window's content size now.
    public func keepSize() {
        guard let window, let defaults = Self.sizeDefaults, let content = window.contentView else { return }
        WindowSizeMemory.settings.save(content.frame.size, to: defaults)
    }

    private static var tokensKey = 0
    private var sizeMemoryTokens: [NSObjectProtocol] {
        get { objc_getAssociatedObject(self, &Self.tokensKey) as? [NSObjectProtocol] ?? [] }
        set { objc_setAssociatedObject(self, &Self.tokensKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
