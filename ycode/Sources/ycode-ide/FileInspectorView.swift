import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// The File inspector's sections (`WorkspaceShellModel.fileInspector`),
/// laid out as the macOS IDE's `InspectorAreaController` lays them out
/// (`metrics.md` §12.4, §13.3, §16.2; `cross-platform-parity.md` §5):
///
/// - insets 7 from the divider and 8 from the window's edge; headings
///   11-point bold #858587 in a 20-point row, the first raised 3.5;
/// - keys 11 points in the label colour, right-aligned in a 72-point
///   column; values 5 after it;
/// - the Name field 22 tall in a 26-point row, filled, no border; pop-ups
///   16 tall in 22-point rows, filled, the title then an up-down chevron at
///   the column's end;
/// - rules after Type (then 5), after Full Path and Line Endings (6 on each
///   side), and between sections (6 on each side);
/// - multi-line values on a 14-point pitch.
///
/// With the workspace model the controls act (P-095): Name renames, the
/// pop-ups open, Full Path's arrow shows the file in the file manager,
/// Target Membership's rows select and its "+" and "−" edit the project,
/// and the widths step.
struct FileInspectorView: View {
    var sections: [InspectorSection]
    var model: WorkspaceShellModel?
    @Environment(\.colorScheme) private var scheme

    static let headingHeight: CGFloat = 20
    static let firstHeadingRaise: CGFloat = 3.5
    static let ruleGap: CGFloat = 6
    static let afterTypeRule: CGFloat = 5
    static let afterLocation: CGFloat = 1
    static let fileNameToPath: CGFloat = 4
    static let fieldPitch: CGFloat = 26
    static let popUpPitch: CGFloat = 22
    static let linePitch: CGFloat = 14
    static let belowTabBar: CGFloat = 3
    /// How far a long key may shrink to fit the 72-point column (the macOS
    /// inspector's tightening goes to −0.8 points a letter, about this).
    static let keyMinimumScale: CGFloat = 0.85
    /// Full Path's arrow (the macOS "Show in Finder", the file manager here).
    static let revealToolTip = OrganizerState.showInFilesTitle
    /// Where the value column starts, from the content's leading edge.
    static var valueX: CGFloat { CGFloat(WorkspaceChrome.inspectorKeyColumnWidth + WorkspaceChrome.inspectorKeyToValue) }

    var body: some View {
        let c = ShellColors(scheme)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.offset) { pair in
                if pair.offset > 0 {
                    let g = ruleGaps(before: pair.element.title, after: sections[pair.offset - 1].title)
                    rule(c, before: g.before, after: g.after)
                }
                heading(pair.element.title, c)
                    .padding(.bottom, pair.offset == 0 ? Self.firstHeadingRaise : afterHeading(pair.element.title))
                ForEach(Array(pair.element.rows.enumerated()), id: \.offset) { r in
                    row(r.element, c, inset: pair.element.title == "Image Properties" ? CGFloat(ResourceInspectorRhythm.propertyInset) : 3)
                        .padding(.bottom, gap(after: r.element, next: r.offset + 1 < pair.element.rows.count ? pair.element.rows[r.offset + 1] : nil))
                    if r.element.ruleAfter {
                        rule(c, before: r.element.key == "Type" ? 0 : Self.ruleGap, after: r.element.key == "Type" ? Self.afterTypeRule : Self.ruleGap)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(.leading, CGFloat(WorkspaceChrome.inspectorLeadingInset))
        .padding(.trailing, CGFloat(WorkspaceChrome.inspectorTrailingInset))
        // The macOS contents start 3 below the tab bar (under its 2-point
        // separator's room).
        .padding(.top, Self.belowTabBar + CGFloat(WorkspaceChrome.inspectorContentTopInset) - Self.firstHeadingRaise)
    }

    /// A resource's sections below the tags (G.5, row 135; rows 230; the
    /// macOS inspector's `InspectorStyle.Resource`): an image's, or a
    /// Markdown or JSON file's Localization straight after the tags.
    var isResource: Bool { sections.contains { $0.title == "Localization" } }

    /// The gaps around the rule above a section's header (`previous`: the
    /// section above the rule).
    func ruleGaps(before title: String, after previous: String = "") -> (before: CGFloat, after: CGFloat) {
        typealias R = ResourceInspectorRhythm
        guard isResource else { return (Self.ruleGap, Self.ruleGap) }
        return switch title {
        case "Image Properties": (CGFloat(R.tagsToRule), CGFloat(R.ruleToHeader))
        case "Localization": (CGFloat(previous == "Image Properties" ? R.propertiesToRule : R.tagsToRule), CGFloat(R.ruleToHeader))
        case "Target Membership": (CGFloat(R.buttonToRule), CGFloat(R.ruleToHeader))
        default: (Self.ruleGap, Self.ruleGap)
        }
    }

    /// The room under a section's header.
    func afterHeading(_ title: String) -> CGFloat {
        typealias R = ResourceInspectorRhythm
        guard isResource else { return 0 }
        return switch title {
        case "On Demand Resource Tags": CGFloat(R.headerToTags)
        case "Image Properties": CGFloat(R.headerToProperties)
        case "Localization": CGFloat(R.headerToButton)
        case "Target Membership": CGFloat(R.headerToMembership)
        default: 0
        }
    }

    /// The room after a row (before the next row of its section).
    func gap(after r: InspectorRow, next: InspectorRow?) -> CGFloat {
        guard next != nil, !r.ruleAfter else { return 0 }
        if r.key == "Location" { return Self.afterLocation }
        if case .label = r.value { return Self.fileNameToPath }
        return 0
    }

    func heading(_ s: String, _ c: ShellColors) -> some View {
        Text(verbatim: s).font(ShellFonts.smallBold).tracking(ShellFonts.smallTracking).foregroundStyle(c.inspectorHeading)
            .lineLimit(1)
            .padding(.leading, -1)
            .frame(height: Self.headingHeight, alignment: .center)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func rule(_ c: ShellColors, before: CGFloat = ruleGap, after: CGFloat = ruleGap) -> some View {
        Hairline(color: c.inspectorRule).padding(.top, before).padding(.bottom, after)
    }

    func key(_ s: String, _ c: ShellColors) -> some View {
        Text(verbatim: s).font(ShellFonts.small).tracking(ShellFonts.smallTracking).foregroundStyle(c.inspectorText)
            .lineLimit(1)
            // A long key ("Alpha Channel") is tightened to fit the column,
            // as the macOS inspector fits it (L-133), rather than running
            // past it.
            .allowsTightening(true)
            .minimumScaleFactor(Self.keyMinimumScale)
            .frame(width: CGFloat(WorkspaceChrome.inspectorKeyColumnWidth), alignment: .trailing)
    }

    @ViewBuilder
    func row(_ r: InspectorRow, _ c: ShellColors, inset: CGFloat = 3) -> some View {
        switch r.value {
        case .field, .popUp:
            // One line, centred in the row's pitch.
            HStack(alignment: .center, spacing: 0) {
                key(r.key, c)
                value(r.value, c, key: r.key).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: pitch(of: r.value))
        case .steppers:
            // The key centred on the value, its stepper and its title.
            HStack(alignment: .center, spacing: CGFloat(WorkspaceChrome.inspectorKeyToValue)) {
                key(r.key, c)
                value(r.value, c, key: r.key).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        case .tags, .button, .membership:
            // Across the content.
            value(r.value, c, key: r.key).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        case .text(let s) where r.key.isEmpty:
            // A note under the controls (EditorConfig's), 150 wide.
            HStack(spacing: CGFloat(WorkspaceChrome.inspectorKeyToValue)) {
                key("", c)
                wrapped(s, width: 150, c.inspectorText)
            }
        case .text:
            HStack(alignment: .firstTextBaseline, spacing: CGFloat(WorkspaceChrome.inspectorKeyToValue)) {
                key(r.key, c)
                value(r.value, c, key: r.key).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, inset)
        default:
            HStack(alignment: .firstTextBaseline, spacing: CGFloat(WorkspaceChrome.inspectorKeyToValue)) {
                key(r.key, c)
                value(r.value, c, key: r.key).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    func pitch(of v: InspectorRow.Value) -> CGFloat {
        if case .field = v { return Self.fieldPitch }
        return Self.popUpPitch
    }

    /// Text that wraps on the 14-point pitch (paths break after "/" and "-").
    func wrapped(_ s: String, width: CGFloat, _ color: Color) -> some View {
        Text(verbatim: s).font(ShellFonts.small).tracking(ShellFonts.smallTracking).foregroundStyle(color)
            .lineSpacing(0.6)
            .lineLimit(12)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
    }

    @ViewBuilder
    func value(_ v: InspectorRow.Value, _ c: ShellColors, key: String = "") -> some View {
        switch v {
        case .field(let s):
            // The field's box starts 2 before the value column (its text 6
            // inside); filled, no border. Return renames the file.
            Group {
                if let model {
                    InspectorNameField(model: model, name: s)
                } else {
                    Text(verbatim: s).font(ShellFonts.small).tracking(ShellFonts.smallTracking).foregroundStyle(c.inspectorText).lineLimit(1)
                }
            }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22, alignment: .leading)
                .background { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(c.inspectorFieldFill) }
                .padding(.leading, CGFloat(WorkspaceChrome.inspectorKeyToValue) - 2)
        case .popUp(let s, let button, let enabled, let dimmed):
            let shown = model?.inspectorPopUpTitle(key, title: s) ?? s
            HStack(spacing: 8) {
                Menu {
                    if let model {
                        ForEach(Array(model.inspectorPopUpItems(key, title: s).enumerated()), id: \.offset) { pair in
                            Button(pair.element) { model.chooseInspectorPopUp(key, title: s, index: pair.offset) }
                        }
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(verbatim: shown).font(ShellFonts.small).tracking(ShellFonts.smallTracking)
                            .foregroundStyle((dimmed && shown == s) || !enabled ? c.inspectorDimmed : c.inspectorText)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(enabled ? c.inspectorText : c.inspectorDimmed)
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 5)
                    .frame(height: 16)
                    .background { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(c.inspectorPopUpFill) }
                }
                .menuStyle(.borderlessButton)
                .disabled(!enabled || model == nil)
                .shellTarget("inspector popup \(key)")
                if let button {
                    // The folder button (Choose location): the macOS panel
                    // only shows the folder; here it opens it in the file manager.
                    Button { model?.revealInspectedFile() } label: {
                        Image(systemName: button).font(.system(size: 12)).foregroundStyle(c.inspectorText)
                            .frame(width: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .help("Choose location")
                }
            }
        case .label(let s, let bold):
            Text(verbatim: s).font(bold ? ShellFonts.smallBold : ShellFonts.small).tracking(ShellFonts.smallTracking)
                .foregroundStyle(c.inspectorText).lineLimit(1)
        case .path(let s, let button):
            HStack(alignment: .top, spacing: 0) {
                // 140 points, the macOS label's preferred width.
                wrapped(s, width: 140, c.inspectorText)
                Spacer(minLength: 0)
                Button { model?.revealInspectedFile() } label: {
                    Image(systemName: button).font(.system(size: 13)).foregroundStyle(c.inspectorDimmed)
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(.plain)
                .help(Self.revealToolTip)
                .accessibilityLabel(Self.revealToolTip)
                .padding(.trailing, 8)
                .offset(y: -3)
                .shellTarget("inspector reveal")
            }
        case .text(let s):
            wrapped(s, width: 164, c.inspectorText)
        case .steppers(let list, let enabled):
            // W7.5 (row 193): per width a field (64 or 65 × 21) showing the
            // value right-aligned, its stepper 19 × 24 right after it, the
            // label centred under the field, as the macOS inspector draws it.
            let W = InspectorWidthsRow.self
            HStack(alignment: .top, spacing: CGFloat(W.pairGap)) {
                ForEach(Array(list.enumerated()), id: \.offset) { pair in
                    let fieldWidth = CGFloat(W.fieldWidths[min(pair.offset, W.fieldWidths.count - 1)])
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .top, spacing: 0) {
                            Text(verbatim: "\(pair.element.value)").font(ShellFonts.small).tracking(ShellFonts.smallTracking)
                                .foregroundStyle(enabled ? c.inspectorText : c.inspectorDimmed)
                                .padding(.trailing, 5)
                                .frame(width: fieldWidth, height: CGFloat(W.fieldHeight), alignment: .trailing)
                                .background { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(c.inspectorPopUpFill) }
                                .padding(.top, 1.5)
                                .accessibilityLabel(pair.element.title)
                            StepperLook(enabled: enabled, step: { d in model?.setInspectorWidth(pair.element.title, pair.element.value + d) })
                                .frame(width: CGFloat(W.stepperWidth), height: CGFloat(W.stepperHeight))
                                .shellTarget("inspector stepper \(pair.element.title)")
                        }
                        Text(verbatim: pair.element.title).font(.system(size: CGFloat(W.labelSize))).foregroundStyle(c.secondaryLabel)
                            .frame(width: fieldWidth)
                    }
                }
            }
        case .tags(let placeholder, let enabled):
            // H.7 (row 162): the placeholder's ink 6.5 in, centred; the
            // field #E0E0E1 in light (the macOS `ResourceTagsField`).
            Text(verbatim: placeholder).font(ShellFonts.small).tracking(ShellFonts.smallTracking)
                .foregroundStyle(enabled ? c.inspectorTagsPlaceholder : c.inspectorDimmed)
                .lineLimit(1)
                .padding(.leading, enabled ? 6.25 : 6)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, minHeight: enabled ? 24 : 22, alignment: .leading)
                .background { if enabled { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(c.inspectorTagsFill) } }
        case .button(let title):
            // Localize…: as wide as the value area, 16 tall, filled, centred.
            Text(verbatim: title).font(ShellFonts.small).tracking(ShellFonts.smallTracking).foregroundStyle(c.inspectorText)
                .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16)
                .background { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(c.inspectorPopUpFill) }
                // Inset from the content's edges (row 230), as on macOS.
                .padding(.horizontal, CGFloat(ResourceInspectorRhythm.localizeInset))
        case .membership(let members):
            MembershipBox(members: members, model: model)
        }
    }
}

/// A small stepper's look: up and down arrows in a 13 × 20 rounded bezel.
struct StepperLook: View {
    var enabled: Bool
    /// A click on the upper half steps up (+1), on the lower half down (−1).
    var step: ((Int) -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        VStack(spacing: 2) {
            Image(systemName: "chevron.up").font(.system(size: 7, weight: .semibold))
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .onTapGesture { if enabled { step?(1) } }
            Image(systemName: "chevron.down").font(.system(size: 7, weight: .semibold))
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .onTapGesture { if enabled { step?(-1) } }
        }
        .foregroundStyle(enabled ? c.inspectorText : c.inspectorDimmed)
        .frame(width: 13, height: 20)
        .background { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(c.inspectorPopUpFill) }
    }
}

/// Target Membership's box: a bordered table 110 tall, one row per target
/// that holds the file (the target's icon, its name and "Default" under
/// it; a click selects it for "−"), and a 19-point footer under a line:
/// "+" (the other targets), "−" and the pencil (disabled), as on macOS
/// (`metrics.md` §12.4; reference-ui-6.md §6, I1).
struct MembershipBox: View {
    /// The box (110), less its footer (19) and the line over it.
    static let rowsHeight: CGFloat = 110 - 19 - 1
    var members: [TargetMembership]
    var model: WorkspaceShellModel?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        let selected = model?.membershipSelection ?? []
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(members.filter(\.isMember), id: \.targetID) { m in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3.6, style: .continuous).fill(c.accent).frame(width: 16, height: 16)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: m.name).font(ShellFonts.small).foregroundStyle(c.inspectorText).lineLimit(1)
                            Text(verbatim: m.kind).font(.system(size: 9)).foregroundStyle(c.secondaryLabel)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 2)
                    .background { if selected.contains(m.targetID) { RoundedRectangle(cornerRadius: 4).fill(c.accent.opacity(0.25)) } }
                    .contentShape(Rectangle())
                    .onTapGesture { model?.toggleMembershipSelection(m.targetID) }
                    .accessibilityLabel(m.name)
                    .shellTarget("membership \(m.name)")
                    .padding(.horizontal, 4)
                }
            }
            .padding(.top, 4)
            // The rows from the top; the footer on the box's bottom edge.
            .frame(maxWidth: .infinity, minHeight: Self.rowsHeight, maxHeight: Self.rowsHeight, alignment: .topLeading)
            .clipped()
            Hairline(color: c.inspectorTableBorder)
            HStack(spacing: 2) {
                Menu {
                    if let model {
                        ForEach(Array(model.addMembershipMenu.enumerated()), id: \.offset) { pair in
                            Button(pair.element.title) { if let id = pair.element.targetID { model.addInspectedMembership(id) } }
                                .disabled(!pair.element.enabled)
                        }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 10)).frame(width: 20)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model == nil)
                .help("Choose which targets include this file")
                .shellTarget("membership add")
                Rectangle().fill(c.inspectorTableBorder).frame(width: 1, height: 13)
                Button { model?.removeSelectedMemberships() } label: {
                    Image(systemName: "minus").font(.system(size: 10)).frame(width: 20)
                }
                .buttonStyle(.plain)
                .disabled(!(model?.canRemoveSelectedMemberships ?? false))
                .help("Remove this file from selected targets")
                .shellTarget("membership remove")
                Rectangle().fill(c.inspectorTableBorder).frame(width: 1, height: 13)
                PencilGlyph(color: c.inspectorDimmed).frame(width: 20, height: 12)
                    .help("Edit target membership options")
                Spacer()
            }
            .foregroundStyle(c.inspectorText)
            .padding(.horizontal, 4)
            .frame(height: 19)
        }
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 110)
        .overlay { Rectangle().stroke(c.inspectorTableBorder, lineWidth: 1) }
    }
}

/// The Name field: the file's name, editable; Return renames the file
/// (an unchanged or empty name puts the old one back).
struct InspectorNameField: View {
    var model: WorkspaceShellModel
    var name: String
    @State private var text = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(ShellFonts.small)
            .foregroundStyle(c.inspectorText)
            .onAppear { text = name }
            .onChange(of: name) { _, n in text = n }
            .onSubmit { if !model.renameInspectedFile(to: text) { text = name } }
            .accessibilityLabel("Name")
            .shellTarget("inspector name")
    }
}

/// A pencil (Target Membership's disabled edit button), drawn here until
/// OpenViews' artwork has the symbol (a toolkit request to B6-OPENVIEWS).
struct PencilGlyph: View {
    var color: Color

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 3, y: 10))
            p.addLine(to: CGPoint(x: 3.6, y: 7.6))
            p.addLine(to: CGPoint(x: 9.2, y: 2))
            p.addLine(to: CGPoint(x: 11, y: 3.8))
            p.addLine(to: CGPoint(x: 5.4, y: 9.4))
            p.closeSubpath()
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
        .frame(width: 14, height: 12)
    }
}
