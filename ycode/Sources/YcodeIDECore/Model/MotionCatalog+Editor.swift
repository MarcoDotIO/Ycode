import Foundation

/// The editor's motion in the shared catalogue (fix round 2: moved here from
/// `EditorTabMotion`, `FoldMotion` and `FindBarMetrics`, values unchanged;
/// those names forward to these). Times are from the press (`Motion.Curve`).
extension Motion {
    // MARK: Editor tabs (P-063)

    /// ⌘W: the closing tab collapses from +70 to +320 ms, ease-out
    /// (`ROADMAP-1.0.md` §3 beta 6).
    public static let editorTabClose = Curve(start: 0.070, end: 0.320, bezier: .easeOut)
    /// ⌘{ / ⌘}: the selected capsule moves to its new tab in 5 frames.
    public static let editorTabSelectionMove = Curve(start: 0, end: 5 * frame, bezier: .easeOut)

    // MARK: Folding (P-058; the 2026-11-15 run, 2x at 120 Hz)

    /// ⌥⌘← Fold: +213 → +579 ms, ease-in (10–90 % at +229 → +488).
    public static let fold = Curve(start: 0.213, end: 0.579, bezier: .easeIn)
    /// ⌥⌘→ Unfold: +195 → +495 ms, ease-out.
    public static let unfold = Curve(start: 0.195, end: 0.495, bezier: .easeOut)
    /// Fold Methods & Functions: +187 → +671 ms.
    public static let foldMethods = Curve(start: 0.187, end: 0.671, bezier: .easeIn)
    /// Unfold Methods & Functions: +130 → +638 ms.
    public static let unfoldMethods = Curve(start: 0.130, end: 0.638, bezier: .easeOut)

    /// The whole fold change, from its first moving frame to its last (the
    /// motion, then the braces' flash), as measured (council round 13; B6-TEXT
    /// fix round 2): fold ≈ 420 ms, unfold ≈ 313 ms, Fold Methods ≈ 528 ms.
    /// Unfold Methods was not measured (`FoldMotion.measuredTotal` gives it
    /// its motion plus unfold's flash).
    public static let foldMeasuredTotal = 0.420
    public static let unfoldMeasuredTotal = 0.313
    public static let foldMethodsMeasuredTotal = 0.528

    /// The braces' flash after a fold's motion: what the measured total
    /// leaves after the motion, never shorter than one frame.
    public static func foldFlash(curve: Curve, measuredTotal: Double) -> Double {
        max(frame, measuredTotal - curve.duration)
    }

    // MARK: The find bar (P-079)

    /// ⌘F: the bar's first change +134 ms after the key, moving ≈ 110 ms
    /// (`editor-depth-observed.md` §9), ease-out.
    public static let findBarSlideIn = Curve(start: 0.134, end: 0.244, bezier: .easeOut)
    /// ⌥⌘F on a shown bar: the replace row joins, +76 → +259 ms, ease-out.
    public static let findBarReplaceRowSlide = Curve(start: 0.076, end: 0.259, bezier: .easeOut)
    /// Escape or Done: +60 → +260 ms; the curve was not recorded, an exit
    /// eases in as the sheet exits do (best evidence).
    public static let findBarSlideOut = Curve(start: 0.060, end: 0.260, bezier: .easeIn)
}
