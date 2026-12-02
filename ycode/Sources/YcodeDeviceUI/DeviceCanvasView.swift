// The canvas (device-hub.md §4, §11.2): the device in Ycode's frame,
// centred between the top of the canvas and the control capsules, which
// float at its bottom (8 above the window's bottom edge), and the canvas's
// states — the live screen, a stopped simulator (its picture in the same
// place, with Start in a glass capsule where the controls float; no name or
// OS under it: the toolbar's title and subtitle say them), the problems
// while the display connects, "No Selection",
// "Multiple Devices Selected" — plus the feedback banners ("Screenshot
// Saved", "Capturing Keyboard"), the hinge slider and the debug status
// line. Used by the compact window (the window's size sets the scale) and
// by the hub (Zoom to Fit, Actual Size, Zoom In / Out, scrolling when the
// device is larger than the canvas).

#if os(macOS)
import AppKit
import YcodeDeviceModel
import YcodeDisplayStream

/// A flipped plain view (scroll document, containers).
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
public final class DeviceCanvasView: NSView, DeviceLiveSessionObserver {
    public enum Mode { case compact, hub }
    public let mode: Mode

    public private(set) var session: DeviceLiveSession?
    /// The device drawn when there is no session (a stopped simulator).
    public private(set) var stoppedSpec: DeviceFrameSpec?
    public let frameView = DeviceFrameView(geometry: DeviceFrameGeometry(spec: .iPhoneDuo))
    public let controls = DeviceControlsRow()

    /// View ▸ Show / Hide Bezels.
    public var showsBezels = true { didSet { if showsBezels != oldValue { refreshGeometry() } } }
    /// The hub's zoom (§4.2); the compact window ignores it.
    public var zoom: DeviceZoomMode = .fit { didSet { if zoom != oldValue { needsLayout = true; onZoomChange?() } } }
    /// The debug status line (More Actions ▸ Show Frame Rate).
    public var showsStatistics = false { didSet { statsLabel.isHidden = !showsStatistics; updateStatistics() } }
    /// Space at the top taken by the window's toolbar (content under it).
    public var topInset: CGFloat = 0 { didSet { needsLayout = true } }
    /// Key equivalents of `DeviceCommand` are handled by the canvas (the
    /// IDE's windows); the viewer's menus have them instead.
    public var handlesKeyEquivalents = false
    /// A command the canvas cannot carry out itself (no session: the IDE's
    /// ssh path), or that its owner wants to see (zoom changes).
    public var commandFallback: ((DeviceCommand) -> Bool)?
    /// View in Headset is possible (the hub knows the headset setup); nil: never.
    public var headsetCommandEnabled: (() -> Bool)?
    /// "Back to Desktop" while the headset has the device.
    public var headsetCommandTitle: (() -> String)?
    /// The status view's button (Start) was clicked.
    public var onAction: (() -> Void)?
    /// The geometry (panel, rotation, bezels) changed: the compact window reshapes.
    public var onGeometryChange: (() -> Void)?
    public var onZoomChange: (() -> Void)?
    /// Capture Keyboard changed (the toolbar toggle follows).
    public var onCaptureChange: ((Bool) -> Void)?

    private let scroll = NSScrollView()
    private let document = FlippedView()
    private let messageLabel = NSTextField(labelWithString: "")
    /// A stopped device's capsule where the controls float: Start, or a
    /// spinner and "Starting…" while it starts (Q1).
    private let statusStack = NSStackView()
    private var statusCapsule: GlassCapsule!
    private let statusLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton(title: "Start", target: nil, action: nil)
    private let spinner = NSProgressIndicator()
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    private let statsLabel = NSTextField(labelWithString: "")
    private var banner: GlassCapsule?
    private let bannerLabel = NSTextField(labelWithString: "")
    private var bannerTimer: Timer?
    private var captureBanner: GlassCapsule?
    private var hingeCapsule: GlassCapsule?
    private let hingeSlider = NSSlider(value: 0, minValue: 0, maxValue: 180, target: nil, action: nil)
    private let hingeLabel = NSTextField(labelWithString: "0°")
    private var hingeStartAngle = 0
    private var message: String?
    /// The paired-device capsule (§4.1): "Paired with <name> ›" between the
    /// device and the control row (under the picture of a stopped device);
    /// nil: none. `onPaired` runs when it is clicked.
    public var pairedTitle: String? { didSet { if pairedTitle != oldValue { updatePairedCapsule() } } }
    public var onPaired: (() -> Void)?
    public private(set) var pairedCapsule: GlassCapsule?
    static let pairedHeight: CGFloat = 28
    private var statusAction: String?
    private var statusBusy = false
    /// The stopped device's name (accessibility of its picture).
    private var stoppedName = ""
    /// The headset or another viewer has the display (device-hub.md §I.12):
    /// the last picture dimmed under a capsule with its button.
    public private(set) var takenOverCapsule: GlassCapsule?
    private let takenOverTitle = NSTextField(labelWithString: "")
    private let takenOverButton = NSButton(title: "", target: nil, action: nil)
    /// The capsule's button: Back to Desktop (the hub's switch) or Take Back
    /// (default: the session reconnects).
    public var onTakeBack: (() -> Void)?
    private var restoreCameraOnHello = false
    /// A device whose screen another app shows (a Mac simulator in the
    /// simulator viewer, device-hub.md "Ycode decisions (2026-11-17)"): its
    /// picture, the controls that act here, and a glass capsule naming the
    /// device and its state with a button (Show in Viewer).
    public private(set) var elsewhereCapsule: GlassCapsule?
    private let elsewhereTitle = NSTextField(labelWithString: "")
    private let elsewhereDetail = NSTextField(labelWithString: "")
    private let elsewhereButton = NSButton(title: "", target: nil, action: nil)
    private var elsewhere: (title: String, detail: String, action: String)?
    /// The live picture of a device another app shows (device-hub.md §I.19):
    /// drawn in the screen's place, and a click on it acts as the capsule's
    /// button. Nil: none (the screen stays black).
    public private(set) var elsewherePicture: CGImage?
    private let elsewherePictureTarget = ElsewherePictureTarget()
    /// Controls that act although the device is not live here (their
    /// command goes to `commandFallback`); the others show
    /// `unavailableControlsReason`.
    public var availableControls: Set<DeviceCommand> = []

    public init(mode: Mode) {
        self.mode = mode
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 700))
        wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = mode == .hub
        scroll.hasHorizontalScroller = mode == .hub
        scroll.autohidesScrollers = true
        // The canvas sits under the toolbar already (topInset): no automatic
        // inset, so a fitted device never brings up scroll bars.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.documentView = document
        scroll.contentView.drawsBackground = false
        addSubview(scroll)
        document.addSubview(frameView)
        problemLabel.alignment = .center
        problemLabel.textColor = .white.withAlphaComponent(0.8)
        problemLabel.font = .systemFont(ofSize: 12)
        frameView.addSubview(problemLabel)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.font = .systemFont(ofSize: 15)
        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 0
        messageLabel.lineBreakMode = .byWordWrapping
        addSubview(messageLabel)
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        // On the capsule's glass, so no bezel of its own: the accent says it acts.
        actionButton.isBordered = false
        actionButton.font = .systemFont(ofSize: 13, weight: .semibold)
        actionButton.contentTintColor = .controlAccentColor
        actionButton.identifier = .init("canvas-action-button")
        actionButton.target = self
        actionButton.action = #selector(actionClicked)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        statusStack.orientation = .horizontal
        statusStack.spacing = 8
        statusStack.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
        for v in [spinner, statusLabel, actionButton] { statusStack.addArrangedSubview(v) }
        statusCapsule = GlassCapsule(content: statusStack, height: DeviceControlsRow.height)
        statusCapsule.identifier = .init("canvas-status-capsule")
        statusCapsule.translatesAutoresizingMaskIntoConstraints = true
        addSubview(statusCapsule)
        statsLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        statsLabel.textColor = .secondaryLabelColor
        statsLabel.isHidden = true
        statsLabel.lineBreakMode = .byTruncatingTail
        addSubview(statsLabel)
        addSubview(controls)
        controls.onCommand = { [weak self] c in self?.perform(c) }
        controls.onHingeDrag = { [weak self] d in self?.hingeDrag(d) }
        frameView.onButton = { [weak self] kind, down in self?.frameButton(kind, down: down) }
        frameView.onHingeDrag = { [weak self] d in self?.hingeDrag(d) }
        frameView.screen.onCaptureCancelled = { [weak self] in self?.setCapturesKeyboard(false) }
        hingeSlider.isContinuous = true
        hingeSlider.target = self
        hingeSlider.action = #selector(hingeSlid(_:))
        hingeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        showMessage("No Selection")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }

    // MARK: What is shown

    /// The live device.
    public func show(session s: DeviceLiveSession) {
        if session !== s {
            session?.removeObserver(self)
            session = s
            s.addObserver(self)
        }
        frameView.screen.input = s
        frameView.screen.image = s.image
        stoppedSpec = nil
        message = nil
        statusAction = nil
        elsewhere = nil
        refreshGeometry()
        refreshState()
    }

    /// A device that is not running: its picture where the live device
    /// shows, and the action button where the controls float (`action` nil:
    /// none; `busy`: a spinner and "Starting…" instead, Q1). `name` and `os`
    /// are the toolbar's title and subtitle, not drawn on the canvas (§11.2).
    /// With no action and not starting (a device Ycode does not operate, or
    /// one whose display is not reachable), the control capsules float in
    /// their place with every control disabled (Ycode's choice for
    /// `device-hub.md` §12.1 question 2: the canvas keeps the reference's
    /// layout, the device centred between the toolbar and the capsules).
    public func showStopped(spec: DeviceFrameSpec, name: String, os: String, action: String?, busy: Bool = false) {
        detachSession()
        elsewhere = nil
        stoppedSpec = spec
        message = nil
        stoppedName = name
        statusLabel.stringValue = busy ? "Starting…" : ""
        statusAction = action
        statusBusy = busy
        refreshGeometry()
        refreshState()
    }

    /// A running device whose screen another app shows: its picture where
    /// the live device shows, the control capsules (those in
    /// `availableControls` act, the others say `unavailableControlsReason`),
    /// and over the device a glass capsule with `title` (the device's name),
    /// `detail` (its state) and a button `action` (`onAction` runs).
    public func showElsewhere(spec: DeviceFrameSpec, title: String, detail: String, action: String) {
        detachSession()
        stoppedSpec = spec
        message = nil
        stoppedName = title
        statusLabel.stringValue = ""
        statusAction = nil
        statusBusy = false
        elsewhere = (title, detail, action)
        elsewherePicture = nil
        refreshGeometry()
        refreshState()
    }

    /// The live picture of the device `showElsewhere` shows (nil: none).
    public func setElsewherePicture(_ image: CGImage?) {
        guard elsewhere != nil else { return }
        elsewherePicture = image
        frameView.screen.image = image
        updateElsewherePictureTarget()
    }

    /// The capsule's second line (the device's state) changes in place.
    public func setElsewhereDetail(_ detail: String) {
        guard var e = elsewhere, e.detail != detail else { return }
        e.detail = detail
        elsewhere = e
        updateElsewhere()
        needsLayout = true
    }

    /// A centred message ("No Selection", "Multiple Devices Selected").
    public func showMessage(_ text: String) {
        detachSession()
        elsewhere = nil
        stoppedSpec = nil
        message = text
        refreshState()
    }

    private func detachSession() {
        session?.removeObserver(self)
        session = nil
        frameView.screen.input = nil
        frameView.screen.image = nil
        setCapturesKeyboard(false)
    }

    /// The stopped device's capsule and its button (tests).
    public var statusActionCapsule: GlassCapsule { statusCapsule }
    public var statusActionButton: NSButton { actionButton }

    /// The canvas's current state, for tests: "message: …", "stopped",
    /// "live", "connecting: …".
    public var stateDescription: String {
        if let message { return "message: \(message)" }
        if let e = elsewhere { return "elsewhere: \(e.detail)" }
        if stoppedSpec != nil { return statusBusy ? "starting" : "stopped" }
        if let s = session, s.isTakenOver || s.isHeldForHeadset && takenOverCapsule != nil { return s.isHeldForHeadset ? "in headset" : "taken over" }
        if let s = session { return s.hasImage ? "live" : "connecting: \(s.problemText ?? "")" }
        return "empty"
    }

    /// The control capsules are shown, every control disabled, for a
    /// device that cannot be driven (§12.1).
    public var showsDisabledControls: Bool { session == nil && stoppedSpec != nil && statusAction == nil && !statusBusy }

    /// Why the controls of a device that cannot be driven do nothing: their
    /// tooltips and the banner a press shows (§15.6, row 175: the glyphs stay
    /// at full contrast, a disabled look only for a control that cannot act,
    /// with its reason). The hub sets it per device.
    public var unavailableControlsReason = DeviceCanvasView.notOperatedReason
    public static let notOperatedReason = "Ycode doesn\u{2019}t run this device."

    private func refreshState() {
        let hasDevice = session != nil || stoppedSpec != nil
        messageLabel.stringValue = message ?? ""
        messageLabel.isHidden = message == nil
        scroll.isHidden = !hasDevice
        statusCapsule.isHidden = stoppedSpec == nil || (statusAction == nil && !statusBusy)
        actionButton.title = statusAction ?? ""
        actionButton.setAccessibilityLabel(statusAction)
        actionButton.isHidden = statusAction == nil || statusBusy
        statusLabel.isHidden = !statusBusy
        frameView.setAccessibilityLabel(stoppedSpec != nil ? stoppedName : nil)
        if statusBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        controls.isHidden = session == nil && !showsDisabledControls
        let problem = session.flatMap { $0.hasImage ? nil : $0.problemText }
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil
        if let s = session {
            controls.configure(.init(foldable: s.isFoldable, canRotate: s.canRotate, recording: s.isRecording, posture: s.posture,
                                     enabled: s.isLive, showsRotate: s.spec.rotates, showsHome: s.spec.family != .watch,
                                     spatial: s.isSpatial || s.spec.family == .vision, watch: s.spec.family == .watch))
        } else if showsDisabledControls, let spec = stoppedSpec {
            // A foldable keeps Rotate │ the three postures, closed current
            // (§13.1); the glyphs at full contrast with the reason in their
            // tooltips, a press showing it (§15.6, row 175).
            controls.configure(.init(foldable: spec.isFoldable, posture: spec.isFoldable ? .closed : nil, enabled: true,
                                     showsRotate: spec.rotates, showsHome: spec.family != .watch, spatial: spec.family == .vision,
                                     watch: spec.family == .watch, unavailableReason: unavailableControlsReason,
                                     availableCommands: availableControls))
        }
        statsLabel.isHidden = !showsStatistics || session == nil
        updateStatistics()
        updateTakenOver()
        updateElsewhere()
        needsLayout = true
    }

    /// The capsule over a device another app shows (`showElsewhere`).
    private func updateElsewhere() {
        updateElsewherePictureTarget()
        guard let e = elsewhere else {
            elsewhereCapsule?.removeFromSuperview()
            elsewhereCapsule = nil
            return
        }
        elsewhereTitle.stringValue = e.title
        elsewhereTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        elsewhereTitle.lineBreakMode = .byTruncatingTail
        elsewhereDetail.stringValue = e.detail
        elsewhereDetail.font = .systemFont(ofSize: 11)
        elsewhereDetail.textColor = .secondaryLabelColor
        elsewhereDetail.lineBreakMode = .byTruncatingTail
        elsewhereButton.title = e.action
        // On the capsule's glass, so no bezel of its own (liquid-glass-ycode.md §3): the accent says it acts.
        elsewhereButton.isBordered = false
        elsewhereButton.font = .systemFont(ofSize: 13, weight: .semibold)
        elsewhereButton.contentTintColor = .controlAccentColor
        elsewhereButton.identifier = .init("elsewhere-button")
        elsewhereButton.target = self
        elsewhereButton.action = #selector(actionClicked)
        elsewhereButton.setAccessibilityLabel(e.action)
        elsewhereCapsule?.setAccessibilityLabel("\(e.title), \(e.detail)")
        guard elsewhereCapsule == nil else { return }
        let text = NSStackView(views: [elsewhereTitle, elsewhereDetail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let stack = NSStackView(views: [text, elsewhereButton])
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 14)
        let c = GlassCapsule(content: stack, height: Self.elsewhereHeight)
        c.identifier = .init("elsewhere-capsule")
        c.setAccessibilityElement(true)
        c.setAccessibilityRole(.group)
        c.setAccessibilityLabel("\(e.title), \(e.detail)")
        addSubview(c)
        elsewhereCapsule = c
    }

    static let elsewhereHeight: CGFloat = 48

    /// The click target over the live picture: there while one is shown.
    private func updateElsewherePictureTarget() {
        guard let e = elsewhere, elsewherePicture != nil else {
            if elsewhere == nil { elsewherePicture = nil }
            elsewherePictureTarget.removeFromSuperview()
            return
        }
        elsewherePictureTarget.describe(action: e.action)
        elsewherePictureTarget.onClick = { [weak self] in self?.actionClicked() }
        if elsewherePictureTarget.superview !== frameView.screen {
            elsewherePictureTarget.frame = frameView.screen.bounds
            frameView.screen.addSubview(elsewherePictureTarget)
        }
    }

    /// The live picture's click target, while one is shown (tests).
    var elsewherePictureClickTarget: ElsewherePictureTarget? { elsewherePictureTarget.superview == nil ? nil : elsewherePictureTarget }

    /// The capsule's texts and button title (tests).
    public var elsewhereTexts: (title: String, detail: String, action: String)? { elsewhere }
    public var elsewhereActionButton: NSButton { elsewhereButton }

    /// The capsule while the headset (or another viewer) has the display.
    private func updateTakenOver() {
        let s = session
        let shown = s?.isTakenOver == true
        // Dimmed, not gone: the capsule's glass reads against the picture.
        frameView.alphaValue = shown ? 0.55 : 1
        guard shown, let s else {
            takenOverCapsule?.removeFromSuperview()
            takenOverCapsule = nil
            return
        }
        restoreCameraOnHello = true
        takenOverTitle.stringValue = s.isHeldForHeadset ? "In Headset" : "Another viewer has this device"
        takenOverTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        takenOverButton.title = s.isHeldForHeadset ? "Back to Desktop" : "Take Back"
        // On the capsule's glass, so no bezel of its own (liquid-glass-ycode.md §3): the accent says it acts.
        takenOverButton.isBordered = false
        takenOverButton.font = .systemFont(ofSize: 13, weight: .semibold)
        takenOverButton.contentTintColor = .controlAccentColor
        takenOverButton.identifier = .init("taken-over-button")
        takenOverButton.target = self
        takenOverButton.action = #selector(takeBackClicked)
        takenOverButton.setAccessibilityLabel(takenOverButton.title)
        guard takenOverCapsule == nil else { return }
        let glyph = NSImageView(image: NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: nil) ?? NSImage())
        let stack = NSStackView(views: [glyph, takenOverTitle, takenOverButton])
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 14)
        let c = GlassCapsule(content: stack, height: 40)
        c.identifier = .init("taken-over-capsule")
        addSubview(c)
        takenOverCapsule = c
    }

    @objc private func takeBackClicked() {
        if let onTakeBack, session?.isHeldForHeadset == true { onTakeBack() } else { session?.takeBack() }
    }

    private func refreshGeometry() {
        let g: DeviceFrameGeometry
        if let s = session {
            g = s.frameGeometry(bezels: showsBezels)
            frameView.screen.pointSize = s.shownPointSize
            frameView.allowsHingeDrag = s.isFoldable
        } else if let spec = stoppedSpec {
            g = DeviceFrameGeometry(spec: spec, bezels: showsBezels)
            frameView.allowsHingeDrag = false
        } else {
            return
        }
        if g != frameView.geometry {
            frameView.geometry = g
            onGeometryChange?()
        }
        needsLayout = true
    }

    // MARK: DeviceLiveSessionObserver

    public func session(_ s: DeviceLiveSession, changed: DeviceSessionChange) {
        guard s === session else { return }
        switch changed {
        case .image:
            frameView.screen.image = s.image
            if !problemLabel.isHidden { refreshState() }
        case .hello, .displayState:
            frameView.screen.cancelInput()
            refreshGeometry()
            refreshState()
            // Back from the headset: the desktop's own camera again (§I.12).
            if changed == .hello, restoreCameraOnHello {
                restoreCameraOnHello = false
                frameView.screen.restoreSpatialCamera()
            }
        case .phase:
            if s.phase == "disconnected", s.isRecording {
                s.stopRecording()
                showBanner("Screen recording was stopped because the device disconnected.", seconds: 4)
            }
            refreshState()
        case .recording:
            refreshState()
        case .notice(let text):
            showBanner(text, seconds: 3)
        case .statistics:
            updateStatistics()
        }
    }

    private func updateStatistics() {
        guard showsStatistics, let s = session else { return }
        statsLabel.stringValue = s.statisticsText
    }

    // MARK: Scale and layout

    /// The device's size in device points (frame included).
    public var deviceSize: CGSize { frameView.geometry.size }

    /// The area the device is centred in (§11.2): from the toolbar's bottom
    /// to the floating capsules' top, less the paired-device capsule above
    /// them. A stopped device takes the same place as a running one.
    var deviceArea: CGRect {
        let b = bounds
        if mode == .compact { return CGRect(x: 0, y: topInset, width: b.width, height: max(1, b.height - topInset)) }
        var area = DeviceControlsLayout.deviceArea(canvasWidth: Double(b.width), canvasHeight: Double(b.height), top: Double(topInset))
        if pairedCapsule != nil { area.size.height = max(1, area.height - Self.pairedHeight - CompactWindowLayout.controlsGap) }
        return area
    }

    /// Points per inch of the screen the canvas is on (nil: unknown).
    var displayPointsPerInch: Double? {
        guard let screen = window?.screen ?? NSScreen.main,
              let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let mm = CGDisplayScreenSize(CGDirectDisplayID(n.uint32Value))
        return DeviceZoom.displayPointsPerInch(pointWidth: Double(screen.frame.width), millimetresWide: Double(mm.width))
    }

    /// The scale used now (view points per device point).
    public var effectiveScale: Double {
        let size = deviceSize
        switch mode {
        case .compact:
            return CompactWindowLayout.scale(device: size, windowWidth: Double(bounds.width))
        case .hub:
            switch zoom {
            // The silhouette to the free height less 8 + 1 % above and below
            // (§15.2, row 170; the rule is DeviceZoom's), a foldable through
            // its 1269-point box.
            case .fit:
                let foldable = session?.isFoldable ?? stoppedSpec?.isFoldable ?? false
                return DeviceZoom.hubFit(geometry: frameView.geometry, foldable: foldable, in: deviceArea.size)
            case .scale(let s): return s
            case .actual:
                let spec = session?.spec ?? stoppedSpec ?? .iPhoneDuo
                let panel = spec.panels[min(session?.panelIndex ?? 0, spec.panels.count - 1)]
                return DeviceZoom.physical(panel: panel, displayPointsPerInch: displayPointsPerInch ?? 110)
            }
        }
    }

    public override func layout() {
        super.layout()
        let b = bounds
        messageLabel.frame.size = messageLabel.sizeThatFits(NSSize(width: min(b.width - 48, 480), height: .greatestFiniteMagnitude))
        messageLabel.frame.origin = CGPoint(x: ((b.width - messageLabel.frame.width) / 2).rounded(),
                                            y: (topInset + (b.height - topInset - messageLabel.frame.height) / 2).rounded())
        let area = deviceArea
        let scale = effectiveScale
        frameView.scale = scale
        let size = CGSize(width: (deviceSize.width * scale).rounded(), height: (deviceSize.height * scale).rounded())
        scroll.frame = area
        // Larger than the area only when the device does not fit (zoomed in):
        // a fitted device never scrolls (Zoom to Fit keeps its own margin,
        // §15.2, so it needs none here).
        let roomAround = mode == .hub && zoom == .fit ? 0 : DeviceZoom.fitMargin
        let need = CGSize(width: size.width + 2 * roomAround, height: size.height + 2 * roomAround)
        // At Zoom to Fit the document is the area: the drawing's clear margin
        // round a watch (the room its crown takes on every side) may pass the
        // area's edge, but the fitted silhouette never does (row 231).
        let fitted = mode == .hub && zoom == .fit
        let doc = fitted ? area.size
            : CGSize(width: need.width > area.width + 1 ? need.width : area.width, height: need.height > area.height + 1 ? need.height : area.height)
        document.frame = CGRect(origin: .zero, size: doc)
        var origin = CGPoint(x: ((doc.width - size.width) / 2).rounded(), y: ((doc.height - size.height) / 2).rounded())
        if mode == .compact {
            origin = CGPoint(x: ((b.width - size.width) / 2).rounded(), y: CompactWindowLayout.topGap)
        }
        frameView.frame = CGRect(origin: origin, size: size)
        frameView.needsLayout = true
        let screenRect = frameView.screen.frame
        problemLabel.frame = screenRect.insetBy(dx: 12, dy: max(0, screenRect.height / 2 - 30))
        // The capsules float at the bottom of the canvas, centred, 8 above
        // the window's bottom edge (§11.1); the stopped device's Start
        // capsule takes their place.
        let cs = controls.intrinsicContentSize
        let cy = b.height - CGFloat(DeviceControlsLayout.bottomMargin) - DeviceControlsRow.height
        controls.frame = CGRect(x: ((b.width - cs.width) / 2).rounded(), y: cy, width: cs.width, height: DeviceControlsRow.height)
        if let pairedCapsule {
            let w = pairedCapsule.fittingSize.width
            let py = cy - CompactWindowLayout.controlsGap - Self.pairedHeight
            pairedCapsule.frame = CGRect(x: ((b.width - w) / 2).rounded(), y: py.rounded(), width: w, height: Self.pairedHeight)
            pairedCapsule.isHidden = session == nil && stoppedSpec == nil
        }
        if stoppedSpec != nil {
            // The capsule's content sits 4 inside each end (GlassCapsule).
            let w = statusStack.fittingSize.width + 8
            statusCapsule.frame = CGRect(x: ((b.width - w) / 2).rounded(), y: cy, width: w, height: DeviceControlsRow.height)
        }
        statsLabel.frame = CGRect(x: 10, y: b.height - 18, width: max(10, b.width - 20), height: 16)
        if let banner {
            let s = banner.fittingSize
            banner.frame = CGRect(x: ((b.width - s.width) / 2).rounded(), y: topInset + 12, width: s.width, height: 32)
        }
        if let captureBanner {
            let s = captureBanner.fittingSize
            captureBanner.frame = CGRect(x: ((b.width - s.width) / 2).rounded(), y: topInset + (banner == nil ? 12 : 50), width: s.width, height: 44)
        }
        if let c = elsewhereCapsule {
            let w = min(c.fittingSize.width, max(120, b.width - 32))
            c.frame = CGRect(x: ((b.width - w) / 2).rounded(), y: (deviceArea.midY - Self.elsewhereHeight / 2).rounded(), width: w,
                             height: Self.elsewhereHeight)
        }
        if let c = takenOverCapsule {
            let s = c.fittingSize
            c.frame = CGRect(x: ((b.width - s.width) / 2).rounded(), y: (deviceArea.midY - 20).rounded(), width: s.width, height: 40)
        }
        if let hingeCapsule {
            let w: CGFloat = 220
            hingeCapsule.frame = CGRect(x: ((b.width - w) / 2).rounded(), y: controls.frame.minY - 44, width: w, height: 34)
        }
    }

    // MARK: Paired device (§4.1)

    private func updatePairedCapsule() {
        pairedCapsule?.removeFromSuperview()
        pairedCapsule = nil
        if let title = pairedTitle {
            let b = NSButton(title: title, target: self, action: #selector(pairedClicked))
            b.isBordered = false
            b.font = .systemFont(ofSize: 12, weight: .medium)
            b.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
            b.imagePosition = .imageTrailing
            b.imageHugsTitle = true
            b.setAccessibilityLabel(title)
            b.identifier = .init("paired-capsule-button")
            let c = GlassCapsule(content: b, height: Self.pairedHeight)
            c.identifier = .init("paired-capsule")
            addSubview(c)
            pairedCapsule = c
        }
        needsLayout = true
    }

    @objc private func pairedClicked() { onPaired?() }

    // MARK: Zoom

    public func zoomIn() { zoom = .scale(DeviceZoom.zoomIn(from: effectiveScale)) }
    public func zoomOut() { zoom = .scale(DeviceZoom.zoomOut(from: effectiveScale)) }
    public func zoomToFit() { zoom = .fit }
    public func zoomToActualSize() { zoom = .actual }

    // MARK: Commands

    /// Whether a command can be carried out now (menu validation).
    public func canPerform(_ c: DeviceCommand) -> Bool {
        if c == .viewInHeadset { return headsetCommandEnabled?() ?? false }
        guard let s = session else {
            switch c {
            case .zoomIn, .zoomOut, .zoomToFit, .physicalSize, .toggleBezels: return stoppedSpec != nil
            default: return false
            }
        }
        switch c {
        case .rotateLeft, .rotateRight: return s.isLive && s.canRotate
        case .poseClosed, .posePartiallyOpen, .poseOpen: return s.isLive && s.isFoldable
        case .actionButton: return s.isLive && s.spec.hasActionButton
        case .sideButton, .digitalCrown: return s.isLive && s.spec.family == .watch
        case .volumeUp, .volumeDown: return s.isLive && s.spec.hasVolumeButtons
        case .appSwitcher: return s.isLive && s.spec.family != .watch
        case .resetCamera: return s.isLive && s.isSpatial
        case .physicalSize: return s.spec.family != .vision
        case .toggleBezels: return s.spec.hasFrame
        case .zoomIn, .zoomOut, .zoomToFit, .captureKeyboard: return true
        case .start, .restart, .shutDown, .forceShutDown: return false
        default: return s.isLive
        }
    }

    /// Carries out a command (controls, menus, key equivalents).
    public func perform(_ c: DeviceCommand) {
        switch c {
        case .zoomIn: zoomIn(); return
        case .zoomOut: zoomOut(); return
        case .zoomToFit: zoomToFit(); return
        case .physicalSize: zoomToActualSize(); return
        case .toggleBezels: showsBezels.toggle(); return
        case .captureKeyboard: setCapturesKeyboard(!capturesKeyboard); return
        case .viewInHeadset: if commandFallback?(c) != true { NSSound.beep() }; return
        default: break
        }
        guard let s = session, s.isLive else {
            if commandFallback?(c) == true { return }
            // A control of a device that cannot be driven says why (row 175).
            if showsDisabledControls, controls.groups.joined().contains(c) { showBanner(unavailableControlsReason, seconds: 3) } else { NSSound.beep() }
            return
        }
        switch c {
        case .home: s.press(.home)
        case .lock: s.press(.lock)
        case .volumeUp: s.press(.volumeUp)
        case .volumeDown: s.press(.volumeDown)
        case .actionButton: s.press(s.displayButton(for: .action))
        // A watch's capsule (row 234): the frame's buttons, pressed.
        case .sideButton: s.press(s.displayButton(for: .sideButton))
        case .digitalCrown: s.press(s.displayButton(for: .crown))
        case .appSwitcher: s.appSwitcher()
        case .resetCamera: frameView.screen.resetSpatialCamera()
        case .rotateLeft: s.rotate(left: true)
        case .rotateRight: s.rotate(left: false)
        case .poseClosed: s.fold(to: DevicePosture.closed.angle)
        case .posePartiallyOpen: s.fold(to: DevicePosture.halfOpen.angle)
        case .poseOpen: s.fold(to: DevicePosture.openFlat.angle)
        case .screenshot:
            s.saveScreenshot { [weak self] r in
                switch r {
                case .success: self?.showBanner("Screenshot Saved")
                case .failure(let e): self?.showBanner("Screenshot Failed: \(e.localizedDescription)", seconds: 4)
                }
            }
        case .recordScreen:
            if s.isRecording {
                s.stopRecording { [weak self] url in self?.showBanner(url == nil ? "Recording Failed" : "Recording Saved") }
            } else {
                do { try s.startRecording() } catch { showBanner("Cannot Record: \(error.localizedDescription)", seconds: 4) }
            }
        default:
            if commandFallback?(c) != true { NSSound.beep() }
        }
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard handlesKeyEquivalents, window?.isKeyWindow == true, !capturesKeyboard,
              let chars = event.charactersIgnoringModifiers else { return super.performKeyEquivalent(with: event) }
        var mods: DeviceKeyModifiers = []
        let f = event.modifierFlags
        if f.contains(.command) { mods.insert(.command) }
        if f.contains(.shift) { mods.insert(.shift) }
        if f.contains(.option) { mods.insert(.option) }
        if f.contains(.control) { mods.insert(.control) }
        // Shift changes the character of some keys ("S" for "s").
        guard let c = DeviceCommand.bound(to: chars, modifiers: mods), canPerform(c) else { return super.performKeyEquivalent(with: event) }
        perform(c)
        return true
    }

    private func frameButton(_ kind: DeviceFrameGeometry.ButtonKind, down: Bool) {
        guard let s = session, s.isLive else {
            if !down {
                let c: DeviceCommand = kind == .volumeUp ? .volumeUp : kind == .volumeDown ? .volumeDown : kind == .action ? .actionButton
                    : kind == .crown ? .home : .lock
                if commandFallback?(c) != true { NSSound.beep() }
            }
            return
        }
        let b = s.displayButton(for: kind)
        if down { s.buttonDown(b) } else { s.buttonUp(b) }
    }

    @objc private func actionClicked() { onAction?() }

    // MARK: Keyboard capture

    public private(set) var capturesKeyboard = false

    /// Capture Keyboard (§4.6): keys, shortcuts included, go to the device
    /// while on; a notice says so; holding Escape ends it.
    public func setCapturesKeyboard(_ on: Bool) {
        let on = on && session != nil
        guard on != capturesKeyboard else { return }
        capturesKeyboard = on
        frameView.screen.capturesKeyboard = on
        if on {
            window?.makeFirstResponder(frameView.screen)
            let title = NSTextField(labelWithString: "Capturing Keyboard")
            title.font = .systemFont(ofSize: 12, weight: .semibold)
            let sub = NSTextField(labelWithString: "Hold Escape to cancel")
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .secondaryLabelColor
            let stack = NSStackView(views: [title, sub])
            stack.orientation = .vertical
            stack.spacing = 1
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
            let c = GlassCapsule(content: stack, height: 44)
            c.identifier = .init("capture-banner")
            captureBanner?.removeFromSuperview()
            captureBanner = c
            addSubview(c)
        } else {
            captureBanner?.removeFromSuperview()
            captureBanner = nil
        }
        needsLayout = true
        onCaptureChange?(on)
    }

    /// The capture notice is shown (tests).
    public var showsCaptureNotice: Bool { captureBanner != nil }

    // MARK: Banners

    /// The feedback banner's text (tests; nil: none shown).
    public var bannerText: String? { banner == nil ? nil : bannerLabel.stringValue }
    /// The last banner's text, after it has gone too (tests on a loaded machine
    /// may look after its few seconds are over).
    public private(set) var lastBannerText: String?

    /// A glass banner over the top of the canvas for a few seconds (Q9,
    /// Ycode decision: "Screenshot Saved" this way).
    public func showBanner(_ text: String, seconds: TimeInterval = 2) {
        bannerTimer?.invalidate()
        banner?.removeFromSuperview()
        bannerLabel.stringValue = text
        lastBannerText = text
        bannerLabel.font = .systemFont(ofSize: 12, weight: .medium)
        bannerLabel.lineBreakMode = .byTruncatingTail
        let box = NSStackView(views: [bannerLabel])
        box.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        let c = GlassCapsule(content: box, height: 32)
        c.identifier = .init("feedback-banner")
        banner = c
        addSubview(c)
        needsLayout = true
        bannerTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.banner?.removeFromSuperview()
                self?.banner = nil
            }
        }
    }

    // MARK: The hinge slider (Option-drag, §4.4; Q12: it shows the angle)

    /// Points of drag per degree.
    static let pointsPerDegree: CGFloat = 1.2

    /// The slider is shown (tests).
    public var showsHingeSlider: Bool { hingeCapsule != nil }

    func hingeDrag(_ d: CGFloat?) {
        guard let s = session, s.isFoldable else { return }
        guard let d else {
            // Released: the hinge sweeps to the angle.
            s.fold(to: hingeSlider.integerValue)
            hingeCapsule?.removeFromSuperview()
            hingeCapsule = nil
            return
        }
        if hingeCapsule == nil {
            hingeStartAngle = s.hingeTarget ?? 0
            let stack = NSStackView(views: [hingeSlider, hingeLabel])
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
            hingeSlider.widthAnchor.constraint(equalToConstant: 140).isActive = true
            let c = GlassCapsule(content: stack, height: 34)
            c.identifier = .init("hinge-slider")
            hingeCapsule = c
            addSubview(c)
            needsLayout = true
        }
        let angle = min(180, max(0, hingeStartAngle + Int((d / Self.pointsPerDegree).rounded())))
        hingeSlider.integerValue = angle
        hingeLabel.stringValue = "\(angle)°"
    }

    @objc private func hingeSlid(_ sender: NSSlider) { hingeLabel.stringValue = "\(sender.integerValue)°" }
}
#endif
