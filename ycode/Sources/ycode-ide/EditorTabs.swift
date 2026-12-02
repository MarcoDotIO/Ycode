import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// The editor tab bar of the Linux IDE (P-063, P-032; `EditorTabBarStyle`),
/// as the macOS IDE's `EditorTabBarView`: OpenViews' `DocumentTabBar` (the
/// toolkit's tab list: capsule tabs sharing the track, the selected capsule
/// sliding to a new selection, × and pin on the selected and the hovered
/// tab, a removed tab collapsing, the bold-title tooltip after 1.1 s) set
/// to Ycode's shared values, inside the recessed track inset 8.5 from the
/// editor's sides.
struct EditorTabStrip: View {
    var model: WorkspaceShellModel
    @Environment(\.colorScheme) private var scheme

    /// `DocumentTabBarStyle.editor` with the shared model's values, so both
    /// IDEs draw one bar (the toolkit's track is the bar's own band: here
    /// the track, its pad being the tabs' inset).
    static var style: DocumentTabBarStyle {
        typealias S = EditorTabBarStyle
        var st = DocumentTabBarStyle.editor
        st.barHeight = CGFloat(S.trackHeight)
        st.tabHeight = CGFloat(S.tabHeight)
        st.trackInset = CGFloat((S.trackHeight - S.tabHeight) / 2)
        st.tabSpacing = CGFloat(S.tabSpacing)
        st.trackFill = DocumentTabBarColor(darkHex: S.darkTrack, lightHex: S.lightTrack)
        st.selectedFill = DocumentTabBarColor(darkHex: S.darkSelected, lightHex: S.lightSelected)
        st.label = DocumentTabBarColor(darkHex: S.labelColor(dark: true, selected: false), lightHex: S.labelColor(dark: false, selected: false))
        st.selectedLabel = DocumentTabBarColor(darkHex: S.labelColor(dark: true, selected: true), lightHex: S.labelColor(dark: false, selected: true))
        st.fontSize = CGFloat(S.labelSize)
        st.closeButtonSize = CGFloat(EditorTabStates.closeButtonSize)
        st.closeBezelSize = CGFloat(EditorTabStates.closeBezelDiameter)
        st.closeDelay = EditorTabMotion.close.start
        st.closeDuration = EditorTabMotion.close.end - EditorTabMotion.close.start
        st.selectionDuration = EditorTabMotion.selectionMove.end - EditorTabMotion.selectionMove.start
        st.tooltipDelay = TooltipTiming.tabDelay
        return st
    }

    var body: some View {
        let t = model.editorTabs
        let s = EditorTabBarStyle.self
        let dark = scheme == .dark
        let descriptors = Dictionary(uniqueKeysWithValues: t.tabs.map { ($0.id, model.editorTabDescriptor($0)) })
        let items = Self.items(t, descriptors: descriptors, model: model)
        DocumentTabBar(items, selection: Binding(get: { t.selectedTab.id }, set: { id in if let id, let i = Self.index(id, in: t) { model.selectEditorTab(i) } }),
                       style: Self.style,
                       onClose: { id in if let i = Self.index(id, in: t) { model.closeEditorTab(i) } },
                       onTogglePin: { id in if let i = Self.index(id, in: t) { model.togglePinEditorTab(i) } }) { item in
            EditorTabGlyph(fileName: descriptors[item.id]?.glyphFileName, isStartPage: descriptors[item.id]?.content == .startPage,
                           isRename: { if case .rename = descriptors[item.id]?.content { true } else { false } }(), dark: dark,
                           tint: EditorTabStrip.hex(s.labelColor(dark: dark, selected: item.id == t.selectedTab.id)))
        }
        // Ycode's pin (`EditorTabPinGlyph`), as the macOS bar draws it.
        .pinGlyph { pinned in
            ZStack {
                if pinned { EditorTabPinShape().fill() } else { EditorTabPinShape().stroke(lineWidth: CGFloat(EditorTabPinGlyph.strokeWidth)) }
            }
            .frame(width: CGFloat(s.pinSide), height: CGFloat(s.pinSide))
        }
        .clipShape(Capsule())
        .padding(.horizontal, CGFloat(s.trackInset))
        .frame(height: CGFloat(s.barHeight))
        .frame(maxWidth: .infinity)
        .background(Self.hex(s.barEdgeColor(dark: dark)))   // the bar's band (§3)
        .shellTarget("editor tab bar")
    }

    /// The bar's items: each tab's title, pin and tooltip.
    static func items(_ t: ShellEditorTabs, descriptors: [Int: EditorTabDescriptor], model: WorkspaceShellModel) -> [DocumentTabItem<Int>] {
        t.tabs.map { tab in
            let d = descriptors[tab.id] ?? EditorTabDescriptor(content: .empty)
            let tip = model.editorTabToolTip(d)
            return DocumentTabItem(id: tab.id, title: d.title, isPinned: d.isPinned, helpTitle: tip?.name ?? d.title, helpDetail: tip?.pathLine)
        }
    }

    /// The index of the tab with `id`.
    static func index(_ id: Int, in t: ShellEditorTabs) -> Int? { t.tabs.firstIndex { $0.id == id } }

    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// Tab `i`'s frame in the track's frame `track` (the walk points at it).
    static func tabFrame(_ i: Int, count: Int, in track: CGRect) -> CGRect {
        let f = EditorTabBarStyle.tabFrame(i, count: count, trackWidth: Double(track.width))
        return CGRect(x: track.minX + CGFloat(f.x), y: track.midY - CGFloat(EditorTabBarStyle.tabHeight / 2),
                      width: CGFloat(f.width), height: CGFloat(EditorTabBarStyle.tabHeight))
    }
}

/// The Start Page glyph's outline (`StartPageGlyph`) in its box.
struct StartPageGlyphShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, pt) in StartPageGlyph.outline.enumerated() {
            let q = CGPoint(x: r.minX + CGFloat(pt.x) * r.width, y: r.minY + CGFloat(pt.y) * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

/// The pin's outline (`EditorTabPinGlyph`) in its box.
struct EditorTabPinShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, pt) in EditorTabPinGlyph.outline.enumerated() {
            let q = CGPoint(x: r.minX + CGFloat(pt.x) * r.width, y: r.minY + CGFloat(pt.y) * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

/// The file's navigator glyph in its tint (14-point box), or a document glyph.
struct EditorTabGlyph: View {
    let fileName: String?
    var isStartPage = false
    var isRename = false
    let dark: Bool
    let tint: Color

    var body: some View {
        let side = EditorTabBarStyle.glyphSide
        if isRename {
            // Rename mode's pencil (spec §5).
            Image(systemName: EditorTabTitles.renameGlyph).font(.system(size: CGFloat(EditorTabBarStyle.labelSize))).foregroundStyle(tint)
                .frame(width: CGFloat(side), height: CGFloat(side))
        } else if isStartPage {
            // Ycode's Start Page glyph (P-032), as the macOS tab draws it.
            StartPageGlyphShape().stroke(tint, style: StrokeStyle(lineWidth: CGFloat(StartPageGlyph.strokeWidth), lineJoin: .round))
                .padding(1)
                .frame(width: CGFloat(side), height: CGFloat(side))
        } else {
            fileGlyph(side)
        }
    }

    @ViewBuilder func fileGlyph(_ side: Double) -> some View {
        if let name = fileName, case let icon = NavigatorRowIcon.ofFile(name), icon.isGlyph,
           let d = FileGlyphs.drawing(icon, in: FileGlyphs.Size(width: side, height: side)) {
            let c = FileGlyphs.tint(WorkspaceChrome.iconTint(kind: .file, name: name)).map { FileGlyphView.color($0, dark: dark) } ?? tint
            FileGlyphView(drawing: d, color: c)
                .frame(width: CGFloat(side), height: CGFloat(side))
        } else {
            Image(systemName: "doc").font(.system(size: CGFloat(EditorTabBarStyle.labelSize))).foregroundStyle(tint)
                .frame(width: CGFloat(side), height: CGFloat(side))
        }
    }
}

/// The Start Page in an empty pane of a new tab (P-032; `StartPageMetrics`):
/// one Open Quickly field, 702 × 47, focused, with Open Quickly's look; the
/// recent files, or the matches for what is typed, under it when there are
/// any. Return opens the first row; a click opens a row.
struct StartPageView: View {
    var model: WorkspaceShellModel
    let colors: ShellColors
    /// The focused pane's Start Page takes the keyboard; another pane's waits.
    var takesFocus = true
    @FocusState private var focused: Bool

    var body: some View {
        let sp = model.editorTabs.startPage
        let m = StartPageMetrics.self
        let rows = rowsShown
        GeometryReader { geo in
            let w = CGFloat(m.fieldWidth(forEditorWidth: Double(geo.size.width)))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Image(systemName: "magnifyingglass").font(.system(size: CGFloat(m.magnifierSide) - 3))
                        .foregroundStyle(EditorTabStrip.hex(m.magnifier(dark: colors.dark)))
                        .frame(width: CGFloat(m.magnifierSide), height: CGFloat(m.magnifierSide))
                        .padding(.leading, CGFloat(m.magnifierX))
                    TextField("Open Quickly", text: Binding(get: { sp.query }, set: { sp.query = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: CGFloat(m.fieldTextSize)))
                        .focused($focused)
                        .onSubmit { model.openStartPageResult(0) }
                        .padding(.leading, CGFloat(m.textInset - m.magnifierX - m.magnifierSide) + 2)
                        .padding(.trailing, CGFloat(m.trailingInset))
                        .shellTarget("start page field")
                }
                .frame(width: w, height: CGFloat(m.fieldHeight))
                .background(RoundedRectangle(cornerRadius: CGFloat(m.cornerRadius)).fill(EditorTabStrip.hex(m.fill(dark: colors.dark))))
                // The blue focus ring while the field has the keyboard (§4).
                .overlay {
                    if focused {
                        RoundedRectangle(cornerRadius: CGFloat(m.cornerRadius - m.focusRingWidth / 2))
                            .stroke(colors.accent, lineWidth: CGFloat(m.focusRingWidth))
                            .padding(CGFloat(m.focusRingWidth / 2))
                            .shellTarget("start page focus ring")
                    }
                }
                // The heading and the rows always show (§4).
                do {
                    Text(sp.query.isEmpty ? "Recent Files" : "Open Quickly").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(colors.secondaryLabel)
                        .padding(.top, 22)
                        .padding(.bottom, 6)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                                StartPageRow(title: pair.element.title, detail: pair.element.detail, colors: colors)
                                    .contentShape(Rectangle())
                                    .onTapGesture { model.openStartPageResult(pair.offset) }
                                    .shellTarget("start page row \(pair.offset)")
                            }
                        }
                    }
                    .frame(width: w)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, CGFloat(m.fieldTop))
            .frame(width: geo.size.width)
        }
        .onAppear { if takesFocus { focused = true } }
        .onChange(of: sp.focusCount) { _, _ in if takesFocus { focused = true } }
        .shellTarget("start page")
    }

    /// The rows: the recent files for an empty query, else the matches.
    var rowsShown: [(title: String, detail: String)] {
        let sp = model.editorTabs.startPage
        if sp.query.trimmingCharacters(in: .whitespaces).isEmpty {
            return model.startPageRecentFiles.map { (($0 as NSString).lastPathComponent, (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent) }
        }
        return sp.results.map { ($0.title, $0.detail) }
    }
}

/// A Start Page row: the name and, under it, where it is.
struct StartPageRow: View {
    let title: String
    let detail: String
    let colors: ShellColors

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title).font(.system(size: 12, weight: .medium)).foregroundStyle(colors.label).lineLimit(1)
            Text(verbatim: detail).font(.system(size: 10)).foregroundStyle(colors.secondaryLabel).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

#if !os(Linux)
// On macOS `ycode-ide` builds against Apple's SwiftUI (the comparison
// build): stand-ins for OpenViews' `DocumentTabBar` and `splitDividerColor`
// so the file compiles; the macOS product's tab bar is `EditorTabBarView`.

struct DocumentTabBarColor {
    init(darkHex: UInt32, lightHex: UInt32) {}
}

struct DocumentTabBarStyle {
    var barHeight: CGFloat = 30, tabHeight: CGFloat = 24, trackInset: CGFloat = 3, tabSpacing: CGFloat = 2
    var trackFill = DocumentTabBarColor(darkHex: 0, lightHex: 0), selectedFill = DocumentTabBarColor(darkHex: 0, lightHex: 0)
    var label = DocumentTabBarColor(darkHex: 0, lightHex: 0), selectedLabel = DocumentTabBarColor(darkHex: 0, lightHex: 0)
    var fontSize: CGFloat = 12, closeButtonSize: CGFloat = 18, closeBezelSize: CGFloat = 16
    var closeDuration: TimeInterval = 0.25, selectionDuration: TimeInterval = 5.0 / 60, tooltipDelay: TimeInterval = 1.1
    var closeDelay: TimeInterval = 0.07
    static let editor = DocumentTabBarStyle()
}

struct DocumentTabItem<ID: Hashable>: Identifiable {
    var id: ID
    var title: String
    var isPinned: Bool
    var helpTitle: String?
    var helpDetail: String?
}

struct DocumentTabBar<ID: Hashable, Icon: View>: View {
    let items: [DocumentTabItem<ID>]
    let selection: Binding<ID?>
    let icon: (DocumentTabItem<ID>) -> Icon

    init(_ items: [DocumentTabItem<ID>], selection: Binding<ID?>, style: DocumentTabBarStyle, onClose: ((ID) -> Void)?,
         onTogglePin: ((ID) -> Void)?, @ViewBuilder icon: @escaping (DocumentTabItem<ID>) -> Icon) {
        self.items = items
        self.selection = selection
        self.icon = icon
    }

    func pinGlyph<G: View>(@ViewBuilder _ glyph: @escaping (Bool) -> G) -> Self { self }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                HStack(spacing: 5) { icon(item); Text(verbatim: item.title) }
                    .frame(maxWidth: .infinity)
                    .onTapGesture { selection.wrappedValue = item.id }
            }
        }
    }
}

extension View {
    func splitDividerColor(_ color: Color?) -> some View { self }
    func menuTrigger(_ trigger: MenuTrigger) -> some View { self }
}

/// Stand-in for OpenViews' `MenuTrigger`.
@MainActor
final class MenuTrigger {
    func open() {}
}
#endif
