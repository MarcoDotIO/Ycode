import Foundation

/// The Find navigator's scope pop-up ("In Workspace"), as the macOS
/// navigator builds it (`NavigatorAreaController.rebuildScopeMenu`;
/// `navigators.md` §Find navigator): the workspace, its dependencies and
/// both (disabled), Current Find Results (disabled without results), the
/// Containing Groups of the selected file (outermost first), then Open
/// Files, the saved custom scopes and Custom Scopes…. For toolkits that
/// build the menu from entries (the Linux IDE).
public enum FindScopeMenu {
    public enum Entry: Equatable, Sendable {
        /// A scope to choose (`scope` nil: Custom Scopes…, the editor).
        case item(title: String, scope: FindScope?, enabled: Bool)
        case heading(String)
        case separator
    }

    /// "Workspace" for every container (P-040).
    public static let unit = "Workspace"
    public static let customScopesTitle = "Custom Scopes…"

    public static func entries(hasResults: Bool, groups: [(name: String, path: String)], customScopes: [CustomFindScope]) -> [Entry] {
        var out: [Entry] = [
            .item(title: unit, scope: .workspace, enabled: true),
            .item(title: "\(unit) Dependencies", scope: nil, enabled: false),
            .item(title: "\(unit) and \(unit) Dependencies", scope: nil, enabled: false),
            .separator,
            .item(title: "Current Find Results", scope: .currentResults, enabled: hasResults),
        ]
        if !groups.isEmpty {
            out += [.separator, .heading("Containing Groups")]
            out += groups.map { .item(title: $0.name, scope: .group($0.path), enabled: true) }
        }
        out += [.separator, .item(title: "Open Files", scope: .openFiles, enabled: true)]
        out += customScopes.map { .item(title: $0.name, scope: .custom($0.name), enabled: true) }
        out.append(.item(title: customScopesTitle, scope: nil, enabled: true))
        return out
    }

    /// The pop-up's title for a scope ("In " goes before it).
    public static func title(_ scope: FindScope, root: NavigatorNode) -> String {
        switch scope {
        case .workspace: unit
        case .project(let p), .group(let p): root.find(path: p)?.name ?? (p as NSString).lastPathComponent
        case .openFiles: "Open Files"
        case .currentResults: "Current Find Results"
        case .custom(let n): n
        }
    }

    /// The groups and folders that hold `file`, outermost first (the
    /// scope menu's Containing Groups).
    public static func containingGroups(of file: String, in root: NavigatorNode) -> [(name: String, path: String)] {
        func walk(_ n: NavigatorNode, _ trail: [(String, String)]) -> [(String, String)]? {
            if n.path == file { return trail }
            for c in n.children {
                let next = c.children.isEmpty ? trail : trail + (c.path.map { [(c.name, $0)] } ?? [])
                if let t = walk(c, next) { return t }
            }
            return nil
        }
        return (walk(root, []) ?? []).map { (name: $0.0, path: $0.1) }
    }
}
