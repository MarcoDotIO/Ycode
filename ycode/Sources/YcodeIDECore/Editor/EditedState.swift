import Foundation

/// The edited state of a document (P-069): while the focused file has
/// unsaved changes the window's title ends in " — Edited"
/// ("Parity — Shapes.swift — Edited"); once the file is written, its source
/// control badge ("M") appears in the navigator, read again from git after
/// every save. Neither IDE marks edited rows or the jump bar otherwise.
public enum EditedState {
    /// What the title gains while the focused document is edited.
    public static let titleSuffix = " \u{2014} Edited"
    /// The navigator's letter for a file edited and not yet written (P-069:
    /// it shows as soon as the file is edited).
    public static let modifiedBadge = "M"

    /// The window title `base` ("<workspace> — <document>") for a focused
    /// document that is (or is not) edited.
    public static func windowTitle(_ base: String, edited: Bool) -> String { edited ? base + titleSuffix : base }
}
