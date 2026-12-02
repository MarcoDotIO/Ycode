import Foundation

/// The Start Page a new editor tab shows (P-032; File ▸ New ▸ Tab with
/// `editor-depth-observed.md` §4): a large rounded Open Quickly field with a
/// magnifier, about 40 pt tall, focused with a blue focus ring and a caret,
/// below the jump bar; under it a "Recent Files" heading and rows (glyph,
/// name, group path). Its type and magnifier are Open Quickly's
/// (`fidelity-council.md` rows 215 and 242).
public enum StartPageMetrics {
    // Measured (P-032).
    public static let fieldWidth = 702.0
    /// About 40 pt (§4; P-032's 2026-11-15 reading was 47).
    public static let fieldHeight = 40.0
    /// The blue focus ring around the field while it has the keyboard (§4):
    /// the accent colour; its width is OPEN.
    public static let focusRingWidth = 3.0
    // Open Quickly's field (row 215).
    public static let fieldTextSize = 22.0
    public static let magnifierSide = 21.0
    public static let magnifierX = 21.5
    /// The query's ink at 66.5 (Open Quickly's 446.5 in its panel at x 380), less the field's 2-point text inset.
    public static let textInset = 64.5
    public static let trailingInset = 16.0
    // OPEN (best evidence): the field's top below the jump bar, its corner
    // radius and fill, and the margins it keeps in a narrow editor.
    /// The field's top below the jump bar: 125 (council round 13 found it
    /// about 65 pt too high at 60).
    public static let fieldTop = 125.0
    public static let cornerRadius = 12.0
    public static let sideMargin = 24.0
    /// The field's fill: Ycode's quaternary fill on the editor (OPEN).
    public static func fill(dark: Bool) -> UInt32 { dark ? 0x2C2C2E : 0xEFEFF0 }
    /// The magnifier's grey (#7D7D7D in light, row 215; dark OPEN).
    public static func magnifier(dark: Bool) -> UInt32 { dark ? 0x8C8C8C : 0x7D7D7D }

    /// The field's width in an editor `width` points wide.
    public static func fieldWidth(forEditorWidth width: Double) -> Double {
        max(120, min(fieldWidth, width - 2 * sideMargin))
    }
}

/// Ycode's Start Page glyph (the tab's, P-032 §4): a house's outline in a
/// unit box, y down (Ycode's own drawing, both IDEs).
public enum StartPageGlyph {
    public static let outline: [(x: Double, y: Double)] = [
        (0.5, 0.06), (0.94, 0.46), (0.82, 0.46), (0.82, 0.94), (0.6, 0.94), (0.6, 0.66),
        (0.4, 0.66), (0.4, 0.94), (0.18, 0.94), (0.18, 0.46), (0.06, 0.46),
    ]
    public static let strokeWidth = 1.1
}
