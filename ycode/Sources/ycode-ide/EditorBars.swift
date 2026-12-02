import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell

/// The find bar's place under the jump bar (P-079, `FindBarMetrics`): it
/// slides out from under the jump bar on ⌘F (+111 → +295 ms, ease-out),
/// grows by the replace row on ⌥⌘F (+76 → +259 ms) and slides away on
/// Escape or Done (+60 → +260 ms); the text below moves with it. The bar's
/// rows hang from its bottom edge.
struct EditorFindBarSlot: View {
    var model: WorkspaceShellModel
    /// The bar's height now (0 = gone).
    @State private var height: Double = 0
    /// In the view tree: shown, or still sliding away.
    @State private var presented = false
    @State private var generation = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let bar = model.findBar
        let target = bar.isShown ? FindBarMetrics.height(replace: bar.showsReplace) : 0
        Group {
            if presented {
                VStack(spacing: 0) {
                    EditorFindBarView(bar: bar, model: model)
                        .frame(height: FindBarMetrics.height(replace: bar.showsReplace))
                        .frame(height: CGFloat(height), alignment: .bottom)
                        .clipped()
                    if height > 0 { Hairline(color: ShellColors(scheme).separator) }
                }
            }
        }
        .onAppear {
            // A pane that takes the focus with the bar open shows it at once.
            presented = bar.isShown
            height = target
        }
        .onChange(of: target) { old, new in slide(from: old, to: new) }
    }

    private func slide(from: Double, to: Double) {
        generation += 1
        let g = generation
        let curve = FindBarMetrics.curve(from: from, to: to)
        if to > 0 { presented = true }
        let b = curve.bezier
        DispatchQueue.main.asyncAfter(deadline: .now() + curve.delay) {
            guard g == generation else { return }
            withAnimation(.timingCurve(b.x1, b.y1, b.x2, b.y2, duration: curve.duration)) { height = to }
            DispatchQueue.main.asyncAfter(deadline: .now() + curve.duration + 0.02) {
                guard g == generation else { return }
                if to == 0 { presented = false }
            }
        }
    }
}

/// Find and Replace in the open file (P-079, `FindBarModel.swift`): the
/// Find / Replace pop-up, the query field after its magnifier menu (Insert
/// Pattern ▸, Regular Expression), the result count ("48 matches"), Aa,
/// the match style pop-up, the ‹ › stepper and Done; with Replace a second
/// row: "With", the replacement, Replace and All. Return steps to the next
/// match; Tab walks the controls in that order.
struct EditorFindBarView: View {
    @Bindable var bar: EditorFindBar
    var model: WorkspaceShellModel
    @FocusState private var queryFocused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        let m = FindBarMetrics.self
        VStack(spacing: 0) {
            HStack(spacing: CGFloat(m.spacing)) {
                // §9: magnifier, Find ▾, the field (the count inside it), +,
                // Aa, Contains ▾ (and Regular Expression), ‹ ›, Done.
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(c.secondaryLabel)
                Picker("", selection: Binding(get: { bar.showsReplace }, set: { bar.showsReplace = $0 })) {
                    ForEach(FindBarMode.allCases, id: \.rawValue) { mode in Text(mode.title).tag(mode == .replace) }
                }
                .labelsHidden()
                .frame(width: CGFloat(m.modeColumnWidth))
                .accessibilityLabel(FindBarControl.mode.label)
                .shellTarget("find mode")
                HStack(spacing: 4) {
                    TextField("Find", text: $bar.query)
                        .textFieldStyle(.plain)
                        .font(ShellFonts.row)
                        .focused($queryFocused)
                        .onSubmit { bar.step(forward: true); queryFocused = true }
                        .accessibilityLabel(FindBarControl.query.label)
                        .shellTarget("find field")
                    Text(verbatim: bar.countText).font(ShellFonts.small).foregroundStyle(c.secondaryLabel).lineLimit(1)
                        .fixedSize()
                        .shellTarget("find count")
                }
                .padding(.horizontal, 6)
                .frame(minWidth: CGFloat(m.fieldMinimumWidth), maxWidth: .infinity)
                .frame(height: 22)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(c.fieldFill)
                        .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(c.fieldStroke, lineWidth: 1) }
                }
                patternMenu(c)
                Toggle(isOn: Binding(get: { !bar.options.ignoreCase }, set: { bar.options.ignoreCase = !$0 })) {
                    Text("Aa").font(.system(size: 11, weight: .medium))
                }
                .toggleStyle(.button)
                .help("Match Case")
                .accessibilityLabel(FindBarControl.matchCase.label)
                .shellTarget("find case")
                Menu {
                    ForEach(FindBarMatchStyle.allCases, id: \.rawValue) { s in
                        Button {
                            bar.options = s.applied(to: bar.options)
                        } label: {
                            if FindBarMatchStyle(bar.options) == s { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                        }
                    }
                    Divider()
                    Button {
                        bar.options.regularExpression.toggle()
                    } label: {
                        if bar.options.regularExpression {
                            Label(FindBarPattern.regularExpressionTitle, systemImage: "checkmark")
                        } else {
                            Text(FindBarPattern.regularExpressionTitle)
                        }
                    }
                } label: {
                    Text(FindBarMatchStyle(bar.options).title).font(ShellFonts.small)
                }
                .fixedSize()
                .accessibilityLabel(FindBarControl.matchStyle.label)
                .shellTarget("find style")
                HStack(spacing: 0) {
                    Button { bar.step(forward: false) } label: { Image(systemName: "chevron.left").font(.system(size: 11)).frame(width: 22, height: 20) }
                        .buttonStyle(.plain).help("Find Previous").shellTarget("find previous")
                    Rectangle().fill(c.separator).frame(width: 1, height: 14)
                    Button { bar.step(forward: true) } label: { Image(systemName: "chevron.right").font(.system(size: 11)).frame(width: 22, height: 20) }
                        .buttonStyle(.plain).help("Find Next").shellTarget("find next")
                }
                .background { RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(c.fieldStroke, lineWidth: 1) }
                .accessibilityLabel(FindBarControl.stepper.label)
                Button("Done") { bar.isShown = false }.font(ShellFonts.small).shellTarget("find done")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, CGFloat(m.horizontalInset))
            .frame(height: CGFloat(m.findRowHeight))
            if bar.showsReplace {
                HStack(spacing: CGFloat(m.spacing)) {
                    // §9: pencil, With, the field ("Text"), then Replace and All at the right.
                    Image(systemName: "pencil").font(.system(size: 11)).foregroundStyle(c.secondaryLabel)
                    Text("With").font(ShellFonts.small).foregroundStyle(c.secondaryLabel)
                        .frame(width: CGFloat(m.modeColumnWidth) - 22, alignment: .trailing)
                        .shellTarget("replace with")
                    TextField(FindBarPattern.replacementPlaceholder, text: $bar.replacement)
                        .textFieldStyle(.roundedBorder)
                        .font(ShellFonts.row)
                        .onSubmit { bar.replaceCurrent() }
                        .frame(minWidth: CGFloat(m.fieldMinimumWidth), maxWidth: .infinity)
                        .accessibilityLabel(FindBarControl.replacement.label)
                        .shellTarget("replace field")
                    Spacer(minLength: 0)
                    Button("Replace") { bar.replaceCurrent() }.font(ShellFonts.small).shellTarget("replace one")
                    Button("All") { bar.replaceAll() }.font(ShellFonts.small).accessibilityLabel(FindBarControl.replaceAll.label).shellTarget("replace all")
                }
                .padding(.horizontal, CGFloat(m.horizontalInset))
                .frame(height: CGFloat(m.replaceRowHeight))
            }
        }
        .background(c.content)
        .onChange(of: bar.query) { _, _ in bar.refresh() }
        .onChange(of: bar.options) { _, _ in bar.refresh() }
        // After the bar is in the window (a focus request made while it is
        // being built finds no field yet).
        .task(id: bar.focusCount) { queryFocused = true }
        .onDisappear { model.focusEditor() }
        .onKeyPress(.escape) {
            bar.isShown = false
            return .handled
        }
        .accessibilityLabel("Find Bar")
        .shellTarget("find bar")
    }

    /// "+": Insert Pattern's patterns (§9).
    private func patternMenu(_ c: ShellColors) -> some View {
        Menu {
            ForEach(Array(FindBarPattern.allCases.enumerated()), id: \.offset) { pair in
                Button(pair.element.title) { insert(pair.element) }
            }
        } label: {
            Text(FindBarPattern.buttonTitle).font(.system(size: 13, weight: .medium)).foregroundStyle(c.secondaryLabel)
                .frame(width: 20, height: 20)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .help(FindBarPattern.menuTitle)
        .shellTarget("find patterns")
    }

    /// Inserts a pattern at the query's end (the field's caret is the
    /// toolkit's); Regular Expression turns on.
    private func insert(_ p: FindBarPattern) {
        let r = FindBarPattern.insert(p, into: bar.query, at: bar.query.utf16.count, wasRegularExpression: bar.options.regularExpression)
        bar.options.regularExpression = true
        bar.query = r.query
        queryFocused = true
    }
}

/// A file that changed on disk, was deleted there, or can't be edited.
struct EditorBanner: View {
    var model: WorkspaceShellModel
    let document: EditorDocument
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        if let reason = document.readOnlyReason {
            bar(c, Text(verbatim: reason)) {}
        } else if model.recoveredPaths.contains(document.path) {
            bar(c, Text(verbatim: "Unsaved changes to “\(document.name)” were recovered from an earlier session.")) {
                Button("Discard") { model.discardRecoveredText() }.font(ShellFonts.small).shellTarget("banner discard")
            }
        } else if let change = document.diskChange {
            switch change {
            case .modified:
                bar(c, Text(verbatim: "“\(document.name)” changed on disk, and you have unsaved changes.")) {
                    Button("Reload from Disk") { model.reloadFromDisk() }.font(ShellFonts.small).shellTarget("banner reload")
                    Button("Keep My Version") { model.keepEditorVersion() }.font(ShellFonts.small).shellTarget("banner keep")
                }
            case .deleted:
                bar(c, Text(verbatim: "“\(document.name)” no longer exists on disk.")) {
                    Button("Keep and Save Again") {
                        model.keepEditorVersion()
                        model.saveCurrent()
                    }
                    .font(ShellFonts.small).shellTarget("banner save again")
                    Button("Close") { model.closeCurrentDocument() }.font(ShellFonts.small).shellTarget("banner close")
                }
            }
        }
    }

    private func bar<A: View>(_ c: ShellColors, _ text: Text, @ViewBuilder actions: () -> A) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Color.yellow)
                text.font(ShellFonts.small).foregroundStyle(c.label).lineLimit(1)
                Spacer(minLength: 8)
                actions()
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(c.content)
            Hairline(color: c.separator)
        }
        .shellTarget("editor banner")
    }
}

/// Navigate ▸ Jump to Line….
struct JumpToLineSheet: View {
    var model: WorkspaceShellModel
    @State private var text = ""
    @State private var isInvalid = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Jump to Line").font(ShellFonts.rowBold)
            if let b = model.editor?.buffer {
                Text(verbatim: "Line number, or line:column. The file has \(b.lineCount) lines.").font(ShellFonts.small)
            }
            TextField("Line", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit(go)
                .shellTarget("jump field")
            if isInvalid {
                Text("Enter a line number.").font(ShellFonts.small).foregroundStyle(Color.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    model.isJumpToLineShown = false
                    model.focusEditor()
                }.keyboardShortcut(.cancelAction).shellTarget("jump cancel")
                Button("Jump", action: go).keyboardShortcut(.defaultAction).shellTarget("jump go")
            }
        }
        .padding(16)
        .frame(width: 320)
        .task { fieldFocused = true }
    }

    private func go() {
        isInvalid = !model.jumpToLine(text)
    }
}
