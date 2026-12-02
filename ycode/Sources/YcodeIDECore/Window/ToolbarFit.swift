import Foundation

/// How the toolbar recovers room (`liquid-glass.md` §8.2, which supersedes
/// `reference-ui-6.md` §2.2's no-overflow rule): each step adds to the
/// previous one.
///
/// 1. The scheme capsule drops its titles: the scheme's and the
///    destination's glyphs with the "›" between them (about 87 wide),
///    before anything truncates.
/// 2. The editor-mode group may stay in the toolbar's "»" overflow (the
///    system's overflow control, at the end of the editor's section; the
///    group has the lowest visibility priority, so it is the first item
///    the system moves there).
/// 3. The activity subtitle truncates in the middle, in steps, down to
///    `activityMinimum`.
///
/// The round 2 capture is a one-step resize, so the order between the
/// steps is Ycode's reading (in the reference all three had happened at
/// 1100 points). Past the last step the remaining items overflow by
/// visibility priority.
public struct ToolbarFit: Equatable, Sendable {
    /// The editor-mode group may sit in the overflow menu.
    public var editorModesInOverflow = false
    /// The editor-mode group is one Editor Mode pop-up in the toolbar
    /// (`window-layout.md` §2: the first thing that gives way, at 1350 with
    /// both areas shown; `ToolbarOverflow.editorModesFoldBelow`). Beta 6.
    public var editorModesFolded = false
    /// The scheme capsule shows glyphs only.
    public var schemeGlyphsOnly = false
    /// The cap on the activity view's mark and text (nil: its whole
    /// subtitle). The view's leading pad, which follows the system's gap
    /// before it, comes on top and is not part of the steps.
    public var activityWidth: CGFloat?
    public init(editorModesInOverflow: Bool = false, schemeGlyphsOnly: Bool = false, activityWidth: CGFloat? = nil,
                editorModesFolded: Bool = false) {
        self.editorModesInOverflow = editorModesInOverflow
        self.editorModesFolded = editorModesFolded
        self.schemeGlyphsOnly = schemeGlyphsOnly
        self.activityWidth = activityWidth
    }

    /// Items the content section's width puts in "»" (`ToolbarOverflow.
    /// forcedOut`, council round 12): a step with them there fits.
    public var forcedOverflow: Set<String> = []

    /// The editor-mode group's toolbar identifier.
    public static let editorModesItem = "editorModes"

    /// The items this step lets the overflow menu hold.
    public var overflowAllowance: Set<String> { forcedOverflow.union(editorModesInOverflow ? [Self.editorModesItem] : []) }

    /// Whether `overflowed` (the identifiers in the overflow menu) is a
    /// fit for this step.
    public func accepts(overflowed: [String]) -> Bool { Set(overflowed).isSubset(of: overflowAllowance) }

    /// The narrowest cap on the activity view's mark and text.
    public static let activityMinimum: CGFloat = 72

    /// The steps in order, from nothing given up to the tightest.
    /// `activityNatural` is the width the activity view's mark and text
    /// need, without its leading pad: a value that does not change with the
    /// toolbar's layout, so a fit and the layouts after it use one list.
    /// The steps for a content section that puts `forced` in "»" (council
    /// round 12, `window-layout.md` §2.3): the editor modes stay out of "»"
    /// until the content section is below its width for them, and the
    /// subtitle truncates before them, as the reference's does (≈ 1125 pt
    /// against "»" at ≈ 937 in round 12 (a)); once they are forced the
    /// steps start there.
    /// Beta 6: before the scheme's titles go, the editor-mode group folds
    /// into one pop-up (§2); `foldModes` (the content section is below
    /// `ToolbarOverflow.editorModesFoldBelow`) starts the steps folded.
    public static func steps(activityNatural: CGFloat, forced: Set<String>, foldModes: Bool) -> [ToolbarFit] {
        var out = steps(activityNatural: activityNatural, forced: forced)
        guard !forced.contains(editorModesItem) else { return out }
        for i in out.indices where !out[i].editorModesInOverflow { out[i].editorModesFolded = true }
        if !foldModes {
            // The full row first, then the fold alone.
            var none = ToolbarFit()
            none.forcedOverflow = out[0].forcedOverflow
            out.insert(none, at: 0)
        }
        return out
    }

    public static func steps(activityNatural: CGFloat, forced: Set<String>) -> [ToolbarFit] {
        let rest = forced.subtracting([editorModesItem])
        func caps(_ base: ToolbarFit) -> [ToolbarFit] {
            var out: [ToolbarFit] = []
            var w = activityNatural
            while w > activityMinimum {
                w = max(activityMinimum, (w - max(24, activityNatural * 0.15)).rounded(.down))
                var f = base
                f.activityWidth = w
                out.append(f)
            }
            return out
        }
        if forced.contains(editorModesItem) {
            var base = ToolbarFit(editorModesInOverflow: true, schemeGlyphsOnly: true)
            base.forcedOverflow = rest
            return [base] + caps(base)
        }
        var none = ToolbarFit(), glyphs = ToolbarFit(schemeGlyphsOnly: true)
        none.forcedOverflow = rest
        glyphs.forcedOverflow = rest
        // Past the narrowest subtitle the modes go into "»" anyway (the
        // room is short of the model's widths), and the subtitle widens again.
        var modes = ToolbarFit(editorModesInOverflow: true, schemeGlyphsOnly: true)
        modes.forcedOverflow = rest
        return [none, glyphs] + caps(glyphs) + [modes] + caps(modes)
    }

    public static func steps(activityNatural: CGFloat) -> [ToolbarFit] {
        var out = [ToolbarFit(), ToolbarFit(schemeGlyphsOnly: true), ToolbarFit(editorModesInOverflow: true, schemeGlyphsOnly: true)]
        var w = activityNatural
        while w > activityMinimum {
            w = max(activityMinimum, (w - max(24, activityNatural * 0.15)).rounded(.down))
            out.append(ToolbarFit(editorModesInOverflow: true, schemeGlyphsOnly: true, activityWidth: w))
        }
        return out
    }
}
