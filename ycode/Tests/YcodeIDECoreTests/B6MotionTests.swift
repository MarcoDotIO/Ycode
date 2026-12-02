import Foundation
import Testing
@testable import YcodeIDECore

/// B6-MOTION's shared rules (both machines): the "»" menu's rows, the
/// editor-mode fold, the window's minimum size, the Settings size kept
/// across launches, the tooltip timing's single source.
@Suite struct B6MotionTests {
    // MARK: The "»" rows (`window-layout.md` §2.1, §2.4)

    /// At the minimum with both areas hidden: the reference's 12 rows less
    /// the cloud notices, in order, with glyphs where it has them.
    @Test func theMinimumMenuHasElevenRows() {
        let items: [ToolbarOverflow.Item] = [.history, .activity, .newConversation, .scheme, .issues, .addEditor, .editorOptions, .editorModes]
        let rows = ToolbarOverflow.rows(for: items.reversed(), navigatorShown: false, assistantShown: false)
        #expect(rows.map(\.title) == ["Go Back", "Go Forward", "Window Title/Activity", "New Conversation", "Jump to Next Active Conversation",
                                      "Scheme", "Destination", "Issues", "Add Editor", "Editor Options", "Editor Mode"])
        let noGlyph = Set(rows.filter { $0.symbol.isEmpty }.map(\.title))
        #expect(noGlyph == ["Window Title/Activity", "Jump to Next Active Conversation", "Scheme", "Destination"])
        #expect(rows.filter { $0.hasSubmenu }.map(\.title) == ["Scheme", "Destination", "Issues", "Add Editor", "Editor Options", "Editor Mode"])
        #expect(rows.filter { $0.alwaysDisabled }.map(\.title) == ["Window Title/Activity"])
        #expect(rows.first { $0.title == "Issues" }?.symbol == "exclamationmark.triangle")
    }

    /// With the navigator shown (§2.1, 500 pt): Hide Navigators, Show Coding
    /// Assistant, Run › and Stop lead.
    @Test func theLeadingItemsSplitIntoTheirHalves() {
        let rows = ToolbarOverflow.rows(for: [.leftPanes, .run], navigatorShown: true, assistantShown: false)
        #expect(rows.map(\.title) == ["Hide Navigators", "Show Coding Assistant", "Run", "Stop"])
        #expect(rows.map(\.hasSubmenu) == [false, false, true, false])
        #expect(rows.allSatisfy { !$0.symbol.isEmpty })
        let assistant = ToolbarOverflow.rows(.leftPanes, navigatorShown: true, assistantShown: true)
        #expect(assistant.map(\.title) == ["Show Navigators", "Hide Coding Assistant"])
        #expect(ToolbarOverflow.rows(.leftPanes, navigatorShown: false, assistantShown: false).map(\.title) == ["Show Navigators", "Show Coding Assistant"])
    }

    // MARK: The editor-mode fold (§2)

    @Test func theContentSectionFoldsTheModesAt1350() {
        func folds(_ w: Double, nav: Double?, insp: Double?) -> Bool {
            ToolbarOverflow.editorModesFold(content: ToolbarOverflow.contentWidth(window: w, navigator: nav, inspector: insp))
        }
        // Both shown: 1350 (b5-obs), to 25 points.
        #expect(!folds(1375, nav: 290, insp: 260) && folds(1325, nav: 290, insp: 260))
        // Both hidden: folded at 1100 (round 12 (b)).
        #expect(folds(1100, nav: nil, insp: nil))
        #expect(!folds(1400, nav: nil, insp: nil))
    }

    @Test func theFoldIsTheFirstStep() {
        let steps = ToolbarFit.steps(activityNatural: 200, forced: [], foldModes: false)
        #expect(steps[0] == ToolbarFit())
        #expect(steps[1].editorModesFolded && !steps[1].schemeGlyphsOnly && !steps[1].editorModesInOverflow)
        #expect(steps[2].editorModesFolded && steps[2].schemeGlyphsOnly)
        // Folded until the modes go into "»".
        let beforeOverflow = steps.prefix { !$0.editorModesInOverflow }
        #expect(beforeOverflow.dropFirst().allSatisfy { $0.editorModesFolded })
        #expect(steps.contains { $0.editorModesInOverflow })
        // The content section folds them: the steps start folded.
        let folded = ToolbarFit.steps(activityNatural: 200, forced: [], foldModes: true)
        #expect(folded[0].editorModesFolded && !folded[0].schemeGlyphsOnly)
        #expect(folded.count == steps.count - 1)
        // Forced into "»": no fold step.
        let forced = ToolbarFit.steps(activityNatural: 200, forced: [ToolbarFit.editorModesItem], foldModes: true)
        #expect(forced.allSatisfy { $0.editorModesInOverflow })
    }

    @Test func theFoldedPopUpShowsTheCurrentMode() {
        #expect(ToolbarOverflow.foldedModeSymbol(activeMode: 0) == WorkspaceChrome.editorModes.symbols[0])
        #expect(ToolbarOverflow.foldedModeSymbol(activeMode: 2) == WorkspaceChrome.editorModes.symbols[2])
        #expect(ToolbarOverflow.foldedModeSymbol(activeMode: nil) == ToolbarOverflow.editorOnlySymbol)
    }

    // MARK: The window's minimum (`window-layout.md` §4.1)

    @Test func theMinimumSizeFollowsTheInspector() {
        #expect(NarrowWindowLayout.minimumWindowSize(inspectorShown: true) == CGSize(width: 410, height: 400))
        #expect(NarrowWindowLayout.minimumWindowSize(inspectorShown: false) == CGSize(width: 410, height: 400))
    }

    /// Fix round 2 (P-024): as the window narrows the navigator collapses
    /// first (the editor at 300), then the inspector narrows to 201.5 and
    /// collapses below ≈ 503, then the editor narrows to the floor.
    @Test func theInspectorCollapsesPastItsMinimum() {
        let p = { (w: Double) in NarrowWindowLayout.panes(width: w, navigator: 290, inspector: 260) }
        #expect(p(900).navigator == 290 && p(900).inspector == 260)
        #expect(p(800).navigator == nil && p(800).inspector == 260)
        #expect(p(520).navigator == nil && abs((p(520).inspector ?? 0) - 219) < 1)
        #expect(p(480).inspector == nil && p(480).editor == 480)
        #expect(p(300).editor == 410)
    }

    // MARK: The Settings window's size

    @Test func theSettingsSizeIsKeptAndClamped() throws {
        let suite = "b6-motion-size-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let m = WindowSizeMemory.settings
        #expect(m.load(from: d) == nil)
        m.save(CGSize(width: 901.4, height: 760.6), to: d)
        #expect(m.load(from: d) == CGSize(width: 901, height: 761))
        m.save(CGSize(width: 300, height: 100), to: d)
        #expect(m.load(from: d) == CGSize(width: 710, height: 452))
        d.set("garbage", forKey: m.key)
        #expect(m.load(from: d) == nil)
    }

    // MARK: The editor's motion in the catalogue (fix round 2)

    @Test func theEditorCurvesAreTheCatalogues() {
        #expect(EditorTabMotion.close == Motion.editorTabClose && Motion.editorTabClose == Motion.Curve(start: 0.070, end: 0.320, bezier: .easeOut))
        #expect(EditorTabMotion.selectionMove == Motion.editorTabSelectionMove && abs(Motion.editorTabSelectionMove.end - 5.0 / 120) < 1e-4)
        #expect(FoldMotion.fold == Motion.fold && FoldMotion.unfold == Motion.unfold)
        #expect(FoldMotion.foldMethods == Motion.foldMethods && FoldMotion.unfoldMethods == Motion.unfoldMethods)
        #expect(Motion.fold == Motion.Curve(start: 0.213, end: 0.579, bezier: .easeIn))
        // B6-TEXT's measured totals and flash rule (fix round 2) are the catalogue's.
        #expect(FoldMotion.measuredTotal(.fold) == Motion.foldMeasuredTotal && Motion.foldMeasuredTotal == 0.420)
        #expect(FoldMotion.measuredTotal(.unfold) == Motion.unfoldMeasuredTotal && Motion.unfoldMeasuredTotal == 0.313)
        #expect(FoldMotion.measuredTotal(.foldMethods) == Motion.foldMethodsMeasuredTotal && Motion.foldMethodsMeasuredTotal == 0.528)
        #expect(abs(FoldMotion.total(.fold) - 0.420) < 1e-9 && abs(FoldMotion.flashDuration(.fold) - (0.420 - Motion.fold.duration)) < 1e-9)
        #expect(FindBarMetrics.slideIn == Motion.findBarSlideIn && FindBarMetrics.replaceRowSlide == Motion.findBarReplaceRowSlide)
        #expect(FindBarMetrics.slideOut == Motion.findBarSlideOut && Motion.findBarSlideIn == Motion.Curve(start: 0.134, end: 0.244, bezier: .easeOut))
    }

    // MARK: Tooltips

    @Test func tooltipTimingReadsTheCatalogue() {
        #expect(TooltipTiming.delay == Motion.tooltipDelay && TooltipTiming.delay == 1.56)
        #expect(TooltipTiming.hold == Motion.tooltipHold && TooltipTiming.hold == 0.35)
        #expect(TooltipTiming.fade == Motion.tooltipFade && TooltipTiming.fade == 0.46)
        #expect(TooltipTiming.tabDelay == Motion.tabTooltipDelay)
        #expect(TooltipTiming.belowPointer == Motion.tooltipBelowPointer)
    }
}
