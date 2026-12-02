import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

// YCODE_IDE_MOTION6=<prefix>: B6-MOTION on the Linux IDE. Open a workspace
// holding a long `Long.swift`.
//
// 1. P-201, a live resize: the window's right edge dragged 1400 → 1100 and
//    1400 → 600 points, 5 points every 10 ms (1000 points in 2 s, as the
//    council's drag), as the window system resizes it. For each step: the
//    time from the resize to the first presented frame at that width
//    (`motion6 resize … latency`), and the frames' work
//    (`OpenViewsAutomation.frameDurations`). `YCODE_IDE_MOTION6_ONLY=resize`
//    runs only this part.
// The window's minimum: a drag to 300 points with the inspector shown and
//    hidden (`motion6 minimum`; fix round 2: 410 both ways, a shown
//    inspector collapsing at ≈ 503 after the navigator).
// 2. The toolbar (§2, §2.4): stills at 1400, 1340 (the editor modes folded
//    into one pop-up), 1100 and the minimum with both areas hidden; the
//    "»" menu's rows are listed (`motion6 overflow rows`).
extension ShellDriver {
    #if os(Linux)
    static func motion6Walk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else { say("motion6: no workspace"); return }
        let env = ProcessInfo.processInfo.environment
        let files = w.root.allFiles.compactMap(\.path)
        if let long = files.first(where: { $0.hasSuffix("/Long.swift") }) {
            if let ids = w.root.idPath(to: long) { for id in ids.dropLast() { w.setExpanded(id, true) } }
            w.open(long)
        }
        OpenViewsAutomation.move(to: CGPoint(x: 5, y: 600))
        OpenViewsAutomation.resize(0, to: CGSize(width: 1400, height: 880))
        await pause(1.0)

        // Fix round 1, bug 6: Ctrl+0 twice (the Coding Assistant, then the
        // area hidden), then a click on the toolbar's Navigators half: the
        // navigator comes back at its width, Run | Stop in the toolbar.
        if env["YCODE_IDE_MOTION6_ONLY"] == nil || env["YCODE_IDE_MOTION6_ONLY"] == "navigator" {
            func f(_ id: String) -> CGRect? { OpenViewsAutomation.identifiedFrames(0)[id].flatMap { $0.width > 0 ? $0 : nil } }
            let before = f("navigator filter")?.maxX ?? -1
            for _ in 0..<2 {
                OpenViewsAutomation.press(.character("0"), modifiers: [.control])
                await pause(0.8)
            }
            let hidden = !w.isNavigatorShown
            if let t = f("tb navigator") { await OpenViewsAutomation.click(at: CGPoint(x: t.midX, y: t.midY)) }
            await pause(1.0)
            let after = f("navigator filter")?.maxX ?? -1
            say("motion6 navigator ctrl-0 twice hidden \(hidden); toggle: shown \(w.isNavigatorShown) assistant \(w.isAssistantPaneShown); "
                + "width \(before) → \(after); run \(f("tb run").map { "\($0.minX)" } ?? "none")")
            say("motion6 still navigator-back: " + OpenViewsAutomation.screenshot(0, to: "\(prefix)-motion6-navigator-back.png"))
            if env["YCODE_IDE_MOTION6_ONLY"] == "navigator" { return }
        }

        // 1. P-201.
        for (label, from, to) in [("1400-1100", 1400.0, 1100.0), ("1400-600", 1400.0, 600.0)] {
            if !w.isNavigatorShown { w.isNavigatorShown = true }
            if !w.isInspectorShown { w.isInspectorShown = true }
            OpenViewsAutomation.resize(0, to: CGSize(width: from, height: 880))
            await pause(0.8)
            OpenViewsAutomation.frameDurations = []
            var latencies: [Double] = []
            var missed = 0
            let f0 = OpenViewsAutomation.presentedFrames()
            let start = Date()
            var width = from - 5
            var step = 0
            while width >= to {
                let due = start.addingTimeInterval(Double(step) * 0.010)
                if due > Date() { await pause(due.timeIntervalSinceNow) }
                let asked = Date()
                let presented = OpenViewsAutomation.presentedFrames()
                OpenViewsAutomation.resize(0, to: CGSize(width: width, height: 880))
                // The first frame presented after the resize at its width.
                var seen = false
                while Date().timeIntervalSince(asked) < 0.25 {
                    await pause(0.001)
                    if OpenViewsAutomation.presentedFrames() > presented,
                       let s = OpenViewsAutomation.windowSize(0), abs(Double(s.points.width) - width) < 0.5 {
                        latencies.append(Date().timeIntervalSince(asked) * 1000)
                        seen = true
                        break
                    }
                }
                if !seen { missed += 1 }
                width -= 5
                step += 1
            }
            let span = Date().timeIntervalSince(start)
            let frames = OpenViewsAutomation.presentedFrames() - f0
            let work = (OpenViewsAutomation.frameDurations ?? []).map { $0 * 1000 }.sorted()
            OpenViewsAutomation.frameDurations = nil
            func stats(_ v: [Double]) -> String {
                let s = v.sorted()
                guard !s.isEmpty else { return "none" }
                return String(format: "median %.1f p90 %.1f max %.1f", s[s.count / 2], s[s.count * 9 / 10], s.last ?? 0)
            }
            say("motion6 resize \(label): \(step) steps in \(Int(span * 1000)) ms, \(frames) frames presented; latency \(stats(latencies)) ms "
                + "(\(missed) steps without a frame of their own); frame work \(stats(work)) ms; navigator \(w.isNavigatorShown)")
        }
        if env["YCODE_IDE_MOTION6_ONLY"] == "resize" { return }

        // The window's minimum (P-024, fix round 2): a drag to 300 stops at
        // the toolbar's 410 whether or not the inspector was shown.
        for shown in [true, false] {
            w.isInspectorShown = shown
            await pause(0.6)
            // A drag in 25-point steps (each step a frame the view sees).
            for width in stride(from: 1000.0, through: 300, by: -25) {
                OpenViewsAutomation.resize(0, to: CGSize(width: width, height: 880))
                await pause(0.12)
            }
            await pause(0.8)
            say("motion6 minimum inspector \(shown ? "shown" : "hidden") (now \(w.isInspectorShown ? "shown" : "hidden"), navigator \(w.isNavigatorShown)): window \(OpenViewsAutomation.windowSize(0).map { "\($0.points.width)" } ?? "-") "
                + "(rule \(NarrowWindowLayout.minimumWindowWidth(inspectorShown: shown)))")
            OpenViewsAutomation.resize(0, to: CGSize(width: 1400, height: 880))
            w.isNavigatorShown = true
            await pause(0.6)
        }
        w.isInspectorShown = true

        // 2. The toolbar's fold and the "»" rows.
        func overflowRows() -> String {
            let f = OpenViewsAutomation.identifiedFrames(0)
            let stage = (0..<CenterToolbar.stages.count).first { (f["tb overflow \($0)"]?.width ?? 0) > 0 }
            let items = stage.map { CenterToolbar.stages[$0].out } ?? []
            let modesOut = stage.map { CenterToolbar.stages[$0].fit.editorModesInOverflow } ?? false
            let all = ToolbarOverflow.Item.allCases.filter { items.contains($0) || ($0 == .editorModes && modesOut) }
            let rows = ToolbarOverflow.rows(for: all, navigatorShown: w.isNavigatorShown, assistantShown: w.isAssistantPaneShown)
            let folded = (f["tb editor mode folded"]?.width ?? 0) > 0
            return "folded \(folded); » rows \(rows.count): \(rows.map(\.title).joined(separator: ", "))"
        }
        w.isNavigatorShown = true
        w.isInspectorShown = true
        for width in [1400.0, 1340, 1100] {
            OpenViewsAutomation.resize(0, to: CGSize(width: width, height: 880))
            await pause(0.8)
            say("motion6 overflow \(Int(width)) both shown: \(overflowRows())")
            say("motion6 still toolbar-\(Int(width)): " + OpenViewsAutomation.screenshot(0, to: "\(prefix)-motion6-toolbar-\(Int(width)).png"))
        }
        w.isNavigatorShown = false
        w.isInspectorShown = false
        await pause(0.8)
        for width in [1100.0, 817, 410] {
            OpenViewsAutomation.resize(0, to: CGSize(width: width, height: 880))
            await pause(0.8)
            say("motion6 overflow \(Int(width)) both hidden (window \(OpenViewsAutomation.windowSize(0).map { "\($0.points.width)" } ?? "-")): \(overflowRows())")
            say("motion6 still hidden-\(Int(width)): " + OpenViewsAutomation.screenshot(0, to: "\(prefix)-motion6-hidden-\(Int(width)).png"))
        }
        OpenViewsAutomation.resize(0, to: CGSize(width: 1400, height: 880))
        w.isNavigatorShown = true
        w.isInspectorShown = true
        await pause(0.5)
    }
    #endif
}
