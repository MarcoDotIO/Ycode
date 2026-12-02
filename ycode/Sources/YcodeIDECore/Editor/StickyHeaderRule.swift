import Foundation

/// Which scope lines the sticky header pins (beta 6 fix round 3; both
/// IDEs; `glass-materials.md` §3.2): a scope stays pinned only while its
/// last line is still below the header that would show it. Without this,
/// the header kept a scope whose closing brace had already scrolled up to
/// it: the brace's line sat under the header, cut in half, below its own
/// scope's first line.
public enum StickyHeaderRule {
    /// `lines` (outermost first) trimmed: row `k` stays when the region
    /// starting there ends on a line whose top is at or below the bottom of
    /// a `k + 1`-row header. `top` is the text's visible top and `lineTop`
    /// a line's top, in the same coordinates; `height(rows)` the header's
    /// height.
    public static func trim(_ lines: [Int], regions: [FoldRegion], top: Double, lineTop: (Int) -> Double?, height: (Int) -> Double) -> [Int] {
        var out: [Int] = []
        for (k, l) in lines.enumerated() {
            if let r = regions.filter({ $0.startLine == l }).max(by: { $0.endLine < $1.endLine }), let end = lineTop(r.endLine),
               end < top + height(k + 1) {
                break
            }
            out.append(l)
        }
        return out
    }
}
