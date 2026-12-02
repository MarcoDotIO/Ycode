import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// The rows of a jump-bar menu (P-074, P-076; `JumpBarMenuItem`), as the
/// macOS IDE's `JumpBarMenuBuilder` draws them in an `NSMenu`: items (a
/// check mark on the current one), sub-menus, grey headings (MARK
/// sections) and separators; a symbol row shows its kind tile and is
/// indented by its depth.
struct JumpBarMenuRows: View {
    let items: [JumpBarMenuItem]
    let choose: (JumpBarMenuItem.Action) -> Void

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { pair in
            Self.row(pair.element, choose: choose)
        }
    }

    static func row(_ item: JumpBarMenuItem, choose: @escaping (JumpBarMenuItem.Action) -> Void) -> AnyView {
        switch item.kind {
        case .separator:
            return AnyView(Divider())
        case .heading:
            return AnyView(Button {} label: { Text(verbatim: item.title).font(.system(size: 11, weight: .semibold)) }.disabled(true))
        case .submenu:
            return AnyView(Menu { JumpBarMenuRows(items: item.children, choose: choose) } label: { JumpBarMenuLabel(item: item) }
                .disabled(!item.isEnabled))
        case .item:
            if item.isChecked {
                return AnyView(Toggle(isOn: Binding(get: { true }, set: { _ in choose(item.action) })) { JumpBarMenuLabel(item: item) }
                    .disabled(!item.isEnabled))
            }
            return AnyView(Button { choose(item.action) } label: { JumpBarMenuLabel(item: item) }.disabled(!item.isEnabled))
        }
    }
}

/// A row's label: indent, kind tile, title.
struct JumpBarMenuLabel: View {
    let item: JumpBarMenuItem

    var body: some View {
        HStack(spacing: CGFloat(SymbolTile.gap)) {
            if item.isBold {
                // A MARK section: bold, after a red flag (§7).
                MarkFlagGlyph().frame(width: 10, height: 11)
            }
            if item.glyphName == SourceMark.todoGlyph { TodoGlyphView().frame(width: CGFloat(TodoGlyph.side), height: CGFloat(TodoGlyph.side)) }
            if let tile = item.tile { SymbolTileView(tile: tile) }
            Text(verbatim: item.title).fontWeight(item.isBold ? .bold : .regular)
        }
        .padding(.leading, CGFloat(item.indent) * 12)
    }
}

/// A declaration's kind tile (P-075, `SymbolTile`): its letter in white on
/// a rounded square of its tint.
struct SymbolTileView: View {
    let tile: SymbolTile

    var body: some View {
        Text(verbatim: tile.letter)
            .font(.system(size: CGFloat(SymbolTile.letterSize), weight: .bold))
            .foregroundStyle(Color.white)
            .frame(width: CGFloat(SymbolTile.side), height: CGFloat(SymbolTile.side))
            .background { RoundedRectangle(cornerRadius: CGFloat(SymbolTile.cornerRadius), style: .continuous).fill(EditorTabStrip.hex(tile.color)) }
    }
}

/// The symbol segment (P-074, P-075): the declaration's tile and its name
/// with argument labels, or "No Selection"; a click (or ⌃6) shows the
/// document items with their filter field (§7). OpenViews' menus cannot hold
/// a text field, so the list is a popover under the segment: the field
/// (magnifier, text, clear button) takes the keyboard, typing narrows the
/// rows (`JumpBarSegmentMenus.filtered`), Return opens the first row.
struct JumpBarSymbolMenu: View {
    var model: WorkspaceShellModel
    var isActive = true
    var trigger: MenuTrigger?
    @Environment(\.colorScheme) private var scheme
    @State private var shown = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let c = ShellColors(scheme)
        Button { open() } label: {
            HStack(spacing: CGFloat(SymbolTile.gap)) {
                if let tile = model.caretSymbolTile { SymbolTileView(tile: tile).shellTarget("jump bar symbol tile") }
                Text(verbatim: model.caretSymbolTitle).font(ShellFonts.small)
                    .foregroundStyle(isActive ? c.label : c.secondaryLabel).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Show Document Items")
        .popover(isPresented: $shown, arrowEdge: .bottom) { list(c) }
        .onChange(of: model.jumpBarMenuRequests.last?.serial) { _, _ in
            if model.jumpBarMenuRequests.last?.kind == .documentItems { open() }
        }
        .shellTarget("jump bar symbol")
    }

    /// The filter's text lives in the model (walks set it too).
    var query: String {
        get { model.jumpBarMenuRequests.documentItemsQuery }
        nonmutating set { model.jumpBarMenuRequests.documentItemsQuery = newValue }
    }

    func open() {
        query = ""
        shown = true
        fieldFocused = true
    }

    func list(_ c: ShellColors) -> some View {
        DocumentItemsList(model: model, colors: c, fieldFocused: $fieldFocused) { choose($0) }
    }

    func choose(_ a: JumpBarMenuItem.Action) {
        shown = false
        model.performJumpBarAction(a)
    }
}

/// The document items with their filter field (§7), as a view of its own
/// so it follows the model's query while the popover is up.
struct DocumentItemsList: View {
    var model: WorkspaceShellModel
    let colors: ShellColors
    var fieldFocused: FocusState<Bool>.Binding
    let choose: (JumpBarMenuItem.Action) -> Void

    var body: some View {
        let c = colors
        let r = model.jumpBarMenuRequests
        let query = r.documentItemsQuery
        let rows = JumpBarSegmentMenus.filtered(model.symbolMenuItems, query: query)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(c.secondaryLabel)
                TextField(JumpBarSegmentMenus.filterPlaceholder, text: Binding(get: { r.documentItemsQuery }, set: { r.documentItemsQuery = $0 }))
                    .textFieldStyle(.plain)
                    .font(ShellFonts.small)
                    .focused(fieldFocused)
                    .onAppear { fieldFocused.wrappedValue = true }   // the field takes the keyboard (§7)
                    .onSubmit { if let first = rows.first(where: { $0.action != .none }) { choose(first.action) } }
                    .shellTarget("jump bar filter field")
                if !query.isEmpty {
                    Button { r.documentItemsQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(c.secondaryLabel)
                    }
                    .buttonStyle(.plain)
                    .shellTarget("jump bar filter clear")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                        let item = pair.element
                        if item.kind == .separator {
                            Divider().padding(.vertical, 3)
                        } else {
                            HStack(spacing: 4) {
                                Text(verbatim: item.isChecked ? "✓" : " ").font(ShellFonts.small).frame(width: 10)
                                JumpBarMenuLabel(item: item)
                            }
                            .font(ShellFonts.small)
                            .opacity(item.isEnabled ? 1 : 0.45)
                            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                            .onTapGesture { if item.isEnabled { choose(item.action) } }
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
        }
        .frame(width: 280)
        .padding(.vertical, 4)
    }
}

/// The Related Items button (P-076): Ycode's grid; a click opens the menu
/// at the jump bar's left end.
struct RelatedItemsButton: View {
    var model: WorkspaceShellModel
    var trigger: MenuTrigger?

    var body: some View {
        Menu {
            JumpBarMenuRows(items: model.relatedItems) { model.performJumpBarAction($0) }
        } label: {
            JumpBarGridGlyph()
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
        .fixedSize()
        .modifier(OptionalMenuTrigger(trigger: trigger))
        .help("Navigate to Related Items")
        .shellTarget("related items")
    }
}

/// A MARK section's red flag (OpenViews has no flag artwork): a pole and a
/// filled pennant.
struct MarkFlagGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let c = Color(.sRGB, red: Double(SourceMark.flagColor >> 16 & 0xFF) / 255, green: Double(SourceMark.flagColor >> 8 & 0xFF) / 255,
                          blue: Double(SourceMark.flagColor & 0xFF) / 255)
            var pole = Path()
            pole.addRect(CGRect(x: 1, y: 0, width: 1.5, height: size.height))
            ctx.fill(pole, with: .color(c))
            var flag = Path()
            flag.move(to: CGPoint(x: 2.5, y: 0.5))
            flag.addLine(to: CGPoint(x: size.width, y: size.height * 0.3))
            flag.addLine(to: CGPoint(x: 2.5, y: size.height * 0.6))
            flag.closeSubpath()
            ctx.fill(flag, with: .color(c))
        }
    }
}

/// A to-do row's glyph (`TodoGlyph`): grey bullets with lines.
struct TodoGlyphView: View {
    var body: some View {
        Canvas { ctx, _ in
            let c = EditorTabStrip.hex(TodoGlyph.color)
            for (x, y, w, h) in TodoGlyph.rects {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(w, h) / 2), with: .color(c))
            }
        }
    }
}

/// One jump bar's menu triggers (OpenViews' `MenuTrigger`): ⌃1, ⌃4, ⌃5 and
/// ⌃6 open the focused bar's Related Items, project, group and symbol menus.
@MainActor
final class JumpBarMenuTriggers {
    let relatedItems = MenuTrigger()
    let topLevel = MenuTrigger()
    let groupFiles = MenuTrigger()
    let documentItems = MenuTrigger()

    func trigger(_ k: ShellJumpBarMenuRequests.Kind) -> MenuTrigger {
        switch k {
        case .relatedItems: relatedItems
        case .topLevelItems: topLevel
        case .groupFiles: groupFiles
        case .documentItems: documentItems
        }
    }
}

/// `.menuTrigger(_:)` when there is a trigger.
struct OptionalMenuTrigger: ViewModifier {
    let trigger: MenuTrigger?
    func body(content: Content) -> some View {
        if let trigger { content.menuTrigger(trigger) } else { content }
    }
}
