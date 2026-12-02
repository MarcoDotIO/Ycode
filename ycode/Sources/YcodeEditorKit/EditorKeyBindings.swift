import Foundation

/// The editing command a key means, in toolkit-free terms.
public enum EditorKeyCommand: Equatable, Sendable {
    case move(EditorMovement, forward: Bool, extending: Bool)
    case moveVertically(lines: Int, extending: Bool)
    case page(down: Bool, extending: Bool)
    case deleteBackward(EditorMovement)
    case deleteForward(EditorMovement)
    case newline
    case tab(backward: Bool)
    case selectAll, copy, cut, paste, undo, redo
    case escape
    /// Ask for completions (Ctrl+Space).
    case complete
}

/// A key in toolkit-free terms.
public enum EditorKey: Equatable, Sendable {
    case left, right, up, down, home, end, pageUp, pageDown
    case backspace, delete, enter, tab, escape, insert
    case character(Character)
}

/// Modifiers in toolkit-free terms: `primary` is Ctrl on Linux and ⌘ on macOS.
public struct EditorKeyModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = EditorKeyModifiers(rawValue: 1)
    public static let primary = EditorKeyModifiers(rawValue: 2)
    public static let alt = EditorKeyModifiers(rawValue: 4)
}

/// The editor's keys, as the macOS editor's (P-077, one to one): ⌥ (Alt)
/// moves and deletes by word, ⌘ (`primary`: Ctrl on Linux) to the line's
/// start or end; Home and End keep the line (with Ctrl, the document).
/// Ctrl with ↑ or ↓, and Ctrl+Alt with ← or →, go on to the menu bar
/// (⌃⇧↑ Select Column Up, ⌥⌘← Fold: on Linux ⌃ and ⌘ are both Ctrl). Ctrl+A/C/X/V/Z, Ctrl+Shift+Z redo, and
/// the older Ctrl+Insert, Shift+Insert and Shift+Delete. Ctrl+Y is not the
/// editor's: it is ⌘Y, Debug ▸ Deactivate Breakpoints, so it goes on to the
/// menu bar.
public enum EditorKeyBindings {
    public static func command(_ key: EditorKey, _ m: EditorKeyModifiers) -> EditorKeyCommand? {
        let shift = m.contains(.shift), primary = m.contains(.primary), alt = m.contains(.alt)
        // ← and → by character, by word (⌥) or to the line's end (⌘).
        let across: EditorMovement? = primary && alt ? nil : alt ? .word : primary ? .hardLine : .character
        switch key {
        case .left: return across.map { .move($0, forward: false, extending: shift) }
        case .right: return across.map { .move($0, forward: true, extending: shift) }
        case .up: return primary || alt ? nil : .moveVertically(lines: -1, extending: shift)
        case .down: return primary || alt ? nil : .moveVertically(lines: 1, extending: shift)
        case .home: return .move(primary ? .document : .line, forward: false, extending: shift)
        case .end: return .move(primary ? .document : .line, forward: true, extending: shift)
        case .pageUp: return .page(down: false, extending: shift)
        case .pageDown: return .page(down: true, extending: shift)
        case .backspace: return across.map { .deleteBackward($0) }
        case .delete:
            if shift, !primary, !alt { return .cut }
            return across.map { .deleteForward($0) }
        case .enter: return primary ? nil : .newline
        case .tab: return primary ? nil : .tab(backward: shift)
        case .escape: return .escape
        case .insert:
            if primary { return .copy }
            if shift { return .paste }
            return nil
        case .character(" ") where primary && !shift:
            return .complete
        case .character(let c):
            guard primary, !m.contains(.alt) else { return nil }
            switch String(c).lowercased() {
            case "a" where !shift: return .selectAll
            case "c" where !shift: return .copy
            case "x" where !shift: return .cut
            case "v" where !shift: return .paste
            case "z": return shift ? .redo : .undo
            default: return nil
            }
        }
    }
}
