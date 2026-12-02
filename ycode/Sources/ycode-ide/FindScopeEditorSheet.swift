import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// Find navigator ▸ In … ▸ Custom Scopes… on Linux (P-053): the macOS
/// editor's sheet (`FindScopeEditorController`): "Custom Scopes", the saved
/// scopes on the left with + and −; the selected scope's name, "Match All |
/// Any of the following rules:", its rules (field, operator, value, −) and
/// Add Rule; Cancel and Save. Ycode's own layout, as on macOS.
struct FindScopeEditorSheet: View {
    var model: WorkspaceShellModel
    @State private var draft = FindScopeDraft(scopes: Preferences.shared.findCustomScopes)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ShellColors(scheme)
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Scopes").font(ShellFonts.rowBold)
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(draft.scopes.enumerated()), id: \.offset) { pair in
                                Text(verbatim: pair.element.name).font(ShellFonts.row).lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                                    .background { if draft.selected == pair.offset { RoundedRectangle(cornerRadius: 5).fill(c.rowSelection) } }
                                    .contentShape(Rectangle())
                                    .onTapGesture { draft.selected = pair.offset }
                                    .shellTarget("scope row \(pair.element.name)")
                            }
                        }
                    }
                    Hairline(color: c.inspectorTableBorder)
                    HStack(spacing: 10) {
                        Button { draft.addScope() } label: { Image(systemName: "plus").font(.system(size: 10)) }
                            .buttonStyle(.plain).shellTarget("scope add")
                        Button { draft.removeSelectedScope() } label: { Image(systemName: "minus").font(.system(size: 10)) }
                            .buttonStyle(.plain).disabled(draft.selected == nil).shellTarget("scope remove")
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 19)
                }
                .frame(width: 150, height: 220)
                .overlay { Rectangle().stroke(c.inspectorTableBorder, lineWidth: 1) }
                if let i = draft.selected, draft.scopes.indices.contains(i) {
                    detail(i, c)
                } else {
                    Spacer().frame(width: 360, height: 220)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { model.findNav.isEditingScopes = false }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.saveCustomFindScopes(draft.scopes) }
                    .keyboardShortcut(.defaultAction)
                    .shellTarget("scope save")
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    func detail(_ i: Int, _ c: ShellColors) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: Binding(get: { draft.scopes[i].name }, set: { if !$0.isEmpty { draft.scopes[i].name = $0 } }))
                .textFieldStyle(.roundedBorder)
                .shellTarget("scope name")
            HStack(spacing: 4) {
                Text("Match").font(ShellFonts.row)
                Picker("", selection: Binding(get: { draft.scopes[i].matchAll ? 0 : 1 }, set: { draft.scopes[i].matchAll = $0 == 0 })) {
                    Text("All").tag(0)
                    Text("Any").tag(1)
                }
                .labelsHidden()
                .fixedSize()
                Text("of the following rules:").font(ShellFonts.row)
            }
            ForEach(Array(draft.scopes[i].rules.enumerated()), id: \.offset) { pair in
                HStack(spacing: 4) {
                    Picker("", selection: Binding(get: { pair.element.field }, set: { draft.scopes[i].rules[pair.offset].field = $0 })) {
                        ForEach(CustomFindScope.Field.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    Picker("", selection: Binding(get: { pair.element.op }, set: { draft.scopes[i].rules[pair.offset].op = $0 })) {
                        ForEach(CustomFindScope.Operator.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    TextField(pair.element.field == .location ? CustomFindScope.openFilesValue : "Value",
                              text: Binding(get: { pair.element.value }, set: { draft.scopes[i].rules[pair.offset].value = $0 }))
                        .textFieldStyle(.roundedBorder)
                    Button { draft.removeRule(pair.offset) } label: { Image(systemName: "minus").font(.system(size: 10)) }
                        .buttonStyle(.plain)
                }
            }
            Button("Add Rule") { draft.addRule() }.shellTarget("scope add rule")
            Spacer(minLength: 0)
        }
        .frame(width: 360, height: 220, alignment: .topLeading)
    }
}
