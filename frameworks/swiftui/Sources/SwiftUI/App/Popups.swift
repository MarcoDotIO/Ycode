import Foundation
import OVPlatform
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// Pop-up windows for menus (round R8; Menu.swift). A control asks its
// window's `WindowServices.popups` to present content; the host measures the
// content at its ideal size, creates a pop-up menu window through OVPlatform
// (a child of the presenting window, placed in its coordinates) and runs the
// content in a graph of its own, like any window. The content keeps the
// presenting view's bindings and actions, so choosing an item writes the
// owner window's state.
//
// Closing (Ycode rules): a menu item closes the whole chain of pop-ups it is
// in; Escape closes the pop-up it is pressed in (Left too, in a submenu); a
// press in any other window closes every pop-up not on that window's chain
// and is not delivered; closing or minimising the owner closes its pop-ups.
//
// When the window system refuses a pop-up window, the content is shown as an
// overlay of the presenting window (the same rules; a press outside it in
// that window closes it).

/// Presents pop-ups for one window.
@MainActor
final class WindowPopupPresenter: PopupPresenting {
    weak var host: AppHost?
    weak var window: WindowHost?

    init(host: AppHost, window: WindowHost) {
        self.host = host
        self.window = window
    }

    func presentPopup(content: AnyView, origin: CGPoint, anchor: CGRect?, minWidth: CGFloat, chrome: PopupChrome,
                      fallbackKeys: ((KeyEvent) -> Bool)?, onDismiss: @escaping () -> Void) -> PopupHandle? {
        guard let host, let window else { return nil }
        return host.presentPopup(from: window, content: content, origin: origin, anchor: anchor, minWidth: minWidth, chrome: chrome,
                                 fallbackKeys: fallbackKeys, onDismiss: onDismiss)
    }

    func presentPopover(content: AnyView, anchor: CGRect, edge: Edge?, geometry: PopoverGeometry,
                        onDismiss: @escaping () -> Void) -> PopupHandle? {
        guard let host, let window else { return nil }
        return host.presentPopup(from: window, content: content, origin: CGPoint(x: anchor.minX, y: anchor.maxY), anchor: anchor,
                                 minWidth: 0, chrome: .plain, popover: (edge, geometry), onDismiss: onDismiss)
    }

    func dismissChildPopups() {
        guard let host, let window else { return }
        for p in host.windows where p.isPopup && p.popupOwner === window { host.closePopup(p) }
    }
}

/// A pop-up shown inside its window.
package struct OverlayPopup: Identifiable {
    package let id: Int
    let content: AnyView
    let origin: CGPoint
    let size: CGSize
}

/// The overlay layer of a window's pop-ups: a press catcher over the window
/// and the pop-ups at their places.
struct OverlayPopupLayer: View {
    let items: [OverlayPopup]
    let windowSize: CGSize
    @Environment(\._dismissPopup) private var dismissAll

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear)
                .contentShape(Rectangle())
                .gesture(ControlPressGesture(onPressed: { p in if p { dismissAll?() } }, onAction: {}))
            ForEach(items) { item in
                item.content
                    .frame(width: item.size.width, height: item.size.height)
                    .offset(x: item.origin.x, y: item.origin.y)
            }
        }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .topLeading)
    }
}

extension AppHost {
    /// The pop-ups on `w`'s chain: `w` and the windows that presented it.
    private func chain(_ w: WindowHost) -> [WindowHost] {
        var out: [WindowHost] = []
        var c: WindowHost? = w
        while let x = c {
            out.append(x)
            c = x.isPopup ? x.popupOwner : nil
        }
        return out
    }

    /// The first pop-up of `w`'s chain (presented by a regular window).
    private func rootPopup(_ w: WindowHost) -> WindowHost {
        var r = w
        while let o = r.popupOwner, o.isPopup { r = o }
        return r
    }

    func presentPopup(from owner: WindowHost, content: AnyView, origin requested: CGPoint, anchor: CGRect? = nil, minWidth: CGFloat,
                      chrome kind: PopupChrome = .menu, fallbackKeys: ((KeyEvent) -> Bool)? = nil,
                      popover: (edge: Edge?, geometry: PopoverGeometry)? = nil,
                      onDismiss: @escaping () -> Void) -> PopupHandle? {
        // One pop-up per owner window at a time: a new one replaces the
        // owner's existing pop-ups.
        for p in windows where p.isPopup && p.popupOwner === owner { closePopup(p) }
        let chrome = kind == .menu ? AnyView(MenuChrome(content: content)) : content
        var env = owner.graph.environment
        env._windowServices = nil
        env._dismissPopup = nil
        // (R13) Measured with the services the shown content gets: items
        // that depend on the main window (View > Hide Toolbar, Show Sidebar)
        // were left out of the measurement, and the pop-up came out too
        // small, cutting off its first and last rows.
        var measureMain: WindowHost = owner
        while measureMain.isPopup, let o = measureMain.popupOwner { measureMain = o }
        env._popupOwnerServices = measureMain.services
        // The content's ideal size.
        let symbols = owner.graph.layout?.symbols ?? StubSymbolProvider()
        let began = DispatchTime.now().uptimeNanoseconds
        let measure = ViewGraph(rootView: chrome, environment: env,
                                layout: HostLayout(.proposal(.unspecified), symbols: symbols))
        measure.update()
        var size = measure.layoutResult?.size ?? CGSize(width: 160, height: 100)
        // P-212 (L-003): the measuring tree is taken down after the pop-up
        // is on screen, not before (it cost as much as building it).
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                measure.setRootView(EmptyView())
                measure.update()
            }
        }
        let measured = DispatchTime.now().uptimeNanoseconds
        size.width = max(size.width, minWidth).rounded(.up)
        size.height = size.height.rounded(.up)
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        // Kept inside the area the main window's pop-ups may cover (P-212:
        // the display around it where the window system tells, else the
        // window): the pop-up's owner chain gives its offset there (a
        // submenu's owner is a pop-up).
        var offset = CGPoint.zero
        var main: WindowHost = owner
        while main.isPopup, let o = main.popupOwner {
            offset.x += main.popupOrigin.x
            offset.y += main.popupOrigin.y
            main = o
        }
        var origin: CGPoint
        if let popover, let anchor {
            // B6-OPENVIEWS piece 4: popovers stay inside the window (not
            // the display around it), on the anchor's edge, arrow at it.
            let windowArea = CGRect(origin: .zero, size: main.size)
            let fit = PopoverFit.place(body: size, anchor: anchor.offsetBy(dx: offset.x, dy: offset.y), edge: popover.edge, area: windowArea)
            popover.geometry.fit = fit
            size = CGSize(width: fit.frame.width.rounded(.down), height: fit.frame.height.rounded(.down))
            origin = CGPoint(x: fit.frame.minX.rounded() - offset.x, y: fit.frame.minY.rounded() - offset.y)
            guard size.width > 0, size.height > 0 else { return nil }
        } else {
            let area = main.platform.popupArea ?? CGRect(origin: .zero, size: main.size)
            let placed = PopupPlacement.origin(requested.offsetBy(offset), size: size, anchor: anchor.map { $0.offsetBy(dx: offset.x, dy: offset.y) },
                                               area: area)
            origin = CGPoint(x: placed.x - offset.x, y: placed.y - offset.y)
        }

        let config = WindowConfiguration(title: "", size: size, resizable: false, vulkan: false,
                                         highPixelDensity: true, popupParent: owner.platform.id, popupOrigin: origin)
        guard let pw = try? backend.makeWindow(config) else {
            log?("pop-up window refused; showing it inside the window")
            return presentOverlay(in: owner, content: chrome, origin: origin, size: size, onDismiss: onDismiss)
        }
        log?("pop-up \(pw.id) of \(owner.platform.id) at (\(origin.x), \(origin.y)) \(size.width)x\(size.height)")
        let box = WeakWindowBox()
        env = owner.graph.environment
        // R11: items act on the main window that opened the chain.
        env._popupOwnerServices = main.services
        env._dismissPopup = { [weak self] in
            guard let self, let w = box.window else { return }
            self.closePopup(self.rootPopup(w))
        }
        let w = WindowHost(platform: pw, sceneIndex: owner.sceneIndex, sceneID: nil, content: chrome,
                           environment: env, clock: clock, presenter: makePresenter(pw))
        box.window = w
        w.isPopup = true
        w.popupOwner = owner
        w.popupOrigin = origin
        w.popupOnDismiss = onDismiss
        w.services.clipboard = backend.clipboard
        w.services.popups = WindowPopupPresenter(host: self, window: w)
        w.services.pointerStyles.apply = { [weak backend] c in backend?.setCursor(c) }
        w.onPopupKey = { [weak self, weak w] k in
            guard let self, let w else { return false }
            switch k.key {
            case .escape:
                self.closePopup(w)
            case .leftArrow where w.popupOwner?.isPopup == true:
                self.closePopup(w)
            case .downArrow:
                w.services.focus.focusNext(in: w.graph.root)
            case .upArrow:
                w.services.focus.focusNext(in: w.graph.root, reverse: true)
            default:
                return false
            }
            return true
        }
        let handle = PopupHandle { [weak self, weak w] in
            guard let self, let w else { return }
            self.closePopup(w)
        }
        w.popupHandle = handle
        w.onPopupFallbackKey = fallbackKeys
        addWindow(w)
        w.setPhase(appPhase)
        w.update()
        hoverFromFirstFrame(w, owner: owner, origin: origin, size: size)
        let shown = DispatchTime.now().uptimeNanoseconds
        OpenViewsAutomation.lastPopupTiming = (Double(measured - began) / 1e6, Double(shown - measured) / 1e6)
        return handle
    }

    /// Council row 102 (B5-OPENVIEWS): the item under the pointer is
    /// highlighted from the pop-up's first frame. The window system sends
    /// the new window no pointer event until the pointer moves, so the
    /// pointer's last place in the owner is given to the pop-up as a move.
    private func hoverFromFirstFrame(_ w: WindowHost, owner: WindowHost, origin: CGPoint, size: CGSize) {
        guard let p = owner.services.windowChrome.lastPointer else { return }
        let local = CGPoint(x: p.x - origin.x, y: p.y - origin.y)
        guard CGRect(origin: .zero, size: size).contains(local) else { return }
        w.services.windowChrome.lastPointer = local
        w.gestures.pointer(PointerSample(pointer: 0, phase: .moved, location: local, time: backend.now, isTouch: false),
                           isPressed: false)
        w.update()
    }

    /// Closes a pop-up window and the pop-ups it presented.
    func closePopup(_ w: WindowHost) {
        guard w.isPopup, windows.contains(where: { $0 === w }) else { return }
        for p in windows where p.isPopup && p.popupOwner === w { closePopup(p) }
        log?("pop-up \(w.platform.id) closed")
        removeWindow(w)
        w.popupHandle?.markDismissed()
        w.teardown()
        w.platform.close()
        let action = w.popupOnDismiss
        w.popupOnDismiss = nil
        // Keyboard focus goes back to the window that presented the pop-up.
        if let owner = w.popupOwner, windows.contains(where: { $0 === owner }) { owner.platform.activate() }
        action?()
    }

    /// Closes the pop-ups that are not on the chain of the window pressed in
    /// (and overlays of that window when the press is outside them). True if
    /// anything was closed: the press is not delivered.
    func closePopups(outside id: PlatformWindowID, at point: CGPoint) -> Bool {
        guard let target = window(for: id) else { return false }
        let keep = chain(target)
        var closed = false
        for p in windows where p.isPopup && !keep.contains(where: { $0 === p }) {
            guard windows.contains(where: { $0 === p }) else { continue }
            closePopup(p)
            closed = true
        }
        return closed
    }

    // MARK: Overlay fallback

    private func presentOverlay(in owner: WindowHost, content: AnyView, origin: CGPoint, size: CGSize,
                                onDismiss: @escaping () -> Void) -> PopupHandle {
        let ws = owner.size
        let o = CGPoint(x: max(0, min(origin.x, ws.width - size.width)), y: max(0, min(origin.y, ws.height - size.height)))
        let size = CGSize(width: min(size.width, ws.width), height: min(size.height, ws.height))
        let id = (owner.overlayPopups.map(\.id).max() ?? 0) + 1
        let handle = PopupHandle { [weak owner] in
            guard let owner else { return }
            owner.overlayPopups.removeAll { $0.id == id }
            onDismiss()
        }
        let dismiss: @MainActor () -> Void = { [weak owner] in
            guard let owner, !owner.overlayPopups.isEmpty else { return }
            owner.overlayPopups = []
            handle.markDismissed()
            onDismiss()
        }
        let item = OverlayPopup(id: id, content: AnyView(content.environment(\._dismissPopup, dismiss)), origin: o, size: size)
        owner.overlayPopups.append(item)
        owner.graph.updateEnvironment { $0._dismissPopup = dismiss }
        return handle
    }
}

/// A weak reference to a window created after the closures that need it.
@MainActor
final class WeakWindowBox {
    weak var window: WindowHost?
}

/// Where a pop-up goes so that it stays inside its main window (points of
/// that window). Below its anchor (at the requested origin) when it fits;
/// otherwise above the anchor when it fits there, else as far up as it
/// must go. A pop-up beside its anchor (a submenu, origin at the anchor's
/// trailing edge) moves up to fit, and to the anchor's leading side when it
/// does not fit on the trailing one. Never past the left or top edge.
enum PopupPlacement {
    /// The pop-up's origin: `o` moved so that a pop-up of `size` stays in
    /// `area` (above its anchor when it does not fit below; on the anchor's
    /// other side when a submenu does not fit beside it).
    static func origin(_ o: CGPoint, size: CGSize, anchor: CGRect?, area: CGRect) -> CGPoint {
        var p = o
        let beside = anchor.map { o.x >= $0.maxX - 4 && o.y < $0.maxY } ?? false
        if p.y + size.height > area.maxY {
            if let a = anchor, !beside {
                let gap = max(0, o.y - a.maxY)
                let above = a.minY - gap - size.height
                p.y = above >= area.minY ? above : max(area.minY, area.maxY - size.height)
            } else {
                p.y = max(area.minY, area.maxY - size.height)
            }
        }
        if p.x + size.width > area.maxX {
            if let a = anchor, beside, a.minX - size.width + 2 >= area.minX {
                p.x = a.minX - size.width + 2
            } else {
                p.x = max(area.minX, area.maxX - size.width)
            }
        }
        return CGPoint(x: max(area.minX, p.x), y: max(area.minY, p.y))
    }

    static func origin(_ o: CGPoint, size: CGSize, anchor: CGRect?, bounds: CGSize) -> CGPoint {
        origin(o, size: size, anchor: anchor, area: CGRect(origin: .zero, size: bounds))
    }
}

private extension CGPoint {
    func offsetBy(_ d: CGPoint) -> CGPoint { CGPoint(x: x + d.x, y: y + d.y) }
}
