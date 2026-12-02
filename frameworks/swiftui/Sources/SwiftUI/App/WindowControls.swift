import Foundation
import OVPlatform
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// A window's own commands for an app's menus (B6-OPENVIEWS round 2, for
// B6-TABS and B6-LINUX: View ▸ Enter Full Screen, Window ▸ Minimize, Zoom,
// Bring to Front, and window restoration). OpenViews API, not SwiftUI's
// (on its platform these are AppKit's `NSWindow` methods). A view reads the
// window it is in with `@Environment(\.windowControls)`; inside a menu the
// controls are the window the menu belongs to.
//
// What each back end allows: X11 places, sizes, minimises, maximises and
// raises windows and toggles full screen; Wayland lets no client place its
// windows (`frame`'s origin is nil there and `setFrame` sets the size
// only) and raises a window only when the compositor agrees.

/// The commands of one window.
@MainActor
public final class WindowControls {
    weak var window: WindowHost?

    init() {}

    private var decorations: (any PlatformWindowDecorations)? { window?.platform as? any PlatformWindowDecorations }

    /// Full screen (the window system's own mode).
    public var isFullScreen: Bool { decorations?.isFullscreen ?? false }

    public func toggleFullScreen() {
        guard let d = decorations else { return }
        d.setFullscreen(!d.isFullscreen)
        window?.exposed()
    }

    /// Maximised by Zoom.
    public var isZoomed: Bool { decorations?.isMaximized ?? false }

    /// Window ▸ Zoom: fills the screen's usable area, or back (full screen ends first).
    public func zoom() {
        guard let d = decorations else { return }
        if d.isFullscreen { d.setFullscreen(false) } else { d.setMaximized(!d.isMaximized) }
        window?.exposed()
    }

    public func minimize() { window?.platform.minimize() }

    /// Window ▸ Bring to Front: raises the window and gives it the keyboard.
    public func bringToFront() {
        window?.platform.restoreFromMinimized()
        window?.platform.activate()
    }

    /// The window's frame for restoration: its origin in the window
    /// system's screen coordinates (nil origin where the system does not
    /// tell: Wayland), its size in points.
    public var frame: (origin: CGPoint?, size: CGSize)? {
        guard let w = window, !w.platform.isClosed else { return nil }
        return (w.platform.screenOrigin, w.platform.size)
    }

    /// Restores a saved frame: the size always, the origin where the window
    /// system allows it.
    public func setFrame(origin: CGPoint?, size: CGSize) {
        guard let w = window, !w.platform.isClosed else { return }
        if size.width > 0, size.height > 0 { w.platform.setSize(size) }
        if let origin { w.platform.setScreenOrigin(origin) }
    }

    /// Closes the window as its close button does (the app may ask first).
    public func close() { window?.services.windowChrome.close() }
}

/// The app's windows as a whole (B6-OPENVIEWS round 2, owner decision 17:
/// Ycode ▸ Hide Others and Show All on Linux).
@MainActor
public enum ApplicationWindows {
    /// Whether the window system lets an app hide the other apps' windows.
    /// Neither back end does: Wayland gives a client no access to other
    /// clients' windows, and SDL on X11 has no call for it (it would need
    /// direct Xlib calls on windows the app does not own, which the window
    /// manager may refuse). The menu item shows disabled.
    public static var canHideOthers: Bool { false }

    /// Hides the other apps' windows; false: the window system refused (see
    /// `canHideOthers`).
    @discardableResult
    public static func hideOthers() -> Bool { false }

    /// Show All: shows this app's minimised windows again and raises them
    /// (what the app may do on both back ends; other apps' windows are not
    /// the app's to show).
    public static func showAll() {
        guard let host = AppHost.current ?? AppHost.lastLaunched else { return }
        for w in host.windows where !w.isPopup {
            w.platform.restoreFromMinimized()
        }
    }
}

extension EnvironmentValues {
    /// The window this view is in (inside a menu: the menu's window).
    @MainActor public var windowControls: WindowControls? {
        (_popupOwnerServices ?? _windowServices)?.windowControls
    }
}
