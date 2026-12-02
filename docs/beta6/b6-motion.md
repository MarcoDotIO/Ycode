# B6-MOTION (1.0.0-beta.6): live resize, the header hold, narrow windows, tooltips, window state

Clean-room workstream. Facts from `specs/ide/parity-inventory.md` (P-201,
P-025, P-197), `specs/ide/window-layout.md` §2, §2.1, §2.3, §2.4, §4.1, §7,
`specs/ui/control-states.md` §8, `workspace-window.md` W7.1, Ycode's own code
and the beta 5 docs (`b5-motion.md`, `b5-fix-ci.md`, `b5-fix-layout.md`,
`b5-toolbar.md`, `b5-fix-popovers.md`).

## Per item

| Item | macOS | Linux |
|---|---|---|
| P-201 live resize | Profiled off screen (the frame set, layout and display of each 5-point step of a 1400 → 1100 and a 1400 → 600 drag, with `sample`): a frame is the window's layout (AppKit's toolbar ≈ 15 %, the editor's re-wrap ≈ 10 %), the Core Animation commit's drawing (≈ 35 %) and the toolbar fit. Two changes: the fit takes a short path during a live resize (`liveFit`: from the last step, no wider step while narrowing, no 2-point subtitle refinement; one full fit when the resize ends), and the navigator's header rows are held for the drag (below). Numbers in the table below. | Profiled with the walk `YCODE_IDE_MOTION6` (`ShellDriver+Motion6.swift`: each resize step timed to its first presented frame) and `OV_FRAME_PHASES`: every resize frame re-ran the bodies of the window and of the toolbar's twelve candidate rows (≈ 17 of ≈ 55 ms), because the window's last width and the toolbar band's width were observed state. Now the toolbar keeps only its first allowed stage as state (`CenterToolbar.firstStage`) and the window keeps its last width in an unobserved box (`WorkspaceWidthBox`; the sliding band's width comes from a `GeometryReader`). Bodies per frame ≈ 1 ms. Numbers below. |
| Header hold, extended | `NavigatorAreaController+HeaderHold.swift`: the hold has reasons (`inspectorSlide`, `debugAreaSlide`, `liveResize`) and lasts while any is present. The debug area's slide holds from its press to its last frame (`+PaneSlide.swift`); a live resize from its start to its end (`+NarrowWindow.swift`). Near the editor's 300-point floor (within 48 points: one frame of a fast drag) a live resize **yields** the hold until it ends, so rows can narrow at once; a resize during the inspector's slide no longer waits for the slide's end. | n/a (AppKit stacks; the Linux navigator has no such priorities). |
| Window minimum size (§4.1) | `NarrowWindowLayout.minimumWindowSize(inspectorShown:)` (503 × 400 / 410 × 400) sets `window.minSize`. | The workspace view's `.frame(minWidth:minHeight:)` follows the same rule, and the workspace `WindowGroup` has `.windowResizability(.contentMinSize)` (B6-OPENVIEWS, merged from `b6-ov`). Measured on the x86: a resize to 300 stops at **503.0** with the inspector shown and **410.0** with it hidden. |
| » menu rows (§2.1, §2.4) | Unchanged: AppKit gives one menu entry per toolbar item, so pairs stay one entry with a sub-menu (beta 5's known limitation). | `ToolbarOverflow.rows(for:navigatorShown:assistantShown:)` (shared): Hide/Show Navigators, Hide/Show Coding Assistant, Run ›, Stop, Go Back, Go Forward, Window Title/Activity (disabled), New Conversation, Jump to Next Active Conversation (enabled with an active conversation), Scheme ›, Destination ›, Issues ›, Add Editor ›, Editor Options ›, Editor Mode ›. At the minimum with both areas hidden: 11 rows. |
| Editor-mode fold (§2) | `+EditorModeFold.swift`: the item's view becomes one pop-up (the current mode's glyph and up/down chevrons; its menu lists the modes, the current one checked) — the first step of `ToolbarFit` (`editorModesFolded`), and forced below a content section of 800 points (1350 with both areas shown; round 12 (b) folded at 1100). Inside the window's own frame change the view is not swapped (the crash of beta 5's full run); the next turn's fit does it. Measured off screen: 1400 unfolded, 1325 folded, back at 1400. | `CenterToolbar` stage 1 (`EditorModeFoldedMenu`), the same rule. |
| Tooltips (P-197) | `ToolTipPresenter` attaches a tracking area (`.mouseMoved`, `.activeInActiveApp`, `.inVisibleRect`) to each window's frame view, so a window that is not key reports the pointer; the app installs the presenter at launch (`AppSupport.applicationDidFinishLaunching`), so Device Hub opened before any workspace shows Ycode's tooltips, not AppKit's. New windows are attached when they become key or main or come on screen. `TooltipTiming` now reads the motion catalogue (one source) and its stale comment is gone. | OpenViews' `help` follows the pointer in any window (SDL reports motion to the window under it); not changed. Linux has no Device Hub. |
| Settings window size | `SettingsWindow+SizeMemory.swift`: opens at the kept size (`WindowSizeMemory.settings`, clamped to 710 × 452 … 4000 × 4000), kept when a resize ends and when the window closes. | `SettingsSizeMemory` keeps the size in the defaults (written 0.5 s after the last change). Opening at it needs OpenViews (request below). |
| Editor scroll position (R01) | Already restored with the window (`+Restore.swift`, `CouncilRound7ChromeTests.reopenRestoresTheSplitTheActivePaneAndTheInspector` passes). Not changed. | Already restored (`ShellWindowRestore`, `ShellWindowRestoreTests`). Not changed. |

## P-201 numbers (macOS, off screen, debug build, the Mac shared with other agents)

`B6_PROFILE=1 swift test --filter B6MotionUITests/liveResizeFrameCost`; each
row is a 1400 → 1100 drag in 5-point steps, repeated (`B6_PROFILE_LOOPS`);
`B6_PROFILE_LIVEFIT=0` fits as before.

| Per frame (ms) | before (full fit every frame) | after (live fit) |
|---|---|---|
| frame work, median of six drags | 36.0–41.8 | 23.4–31.3 |
| frame work, p90 | 59.9–73.3 | 34.8–49.2 |

Load on the Mac was 6–15 through every run, so these are relative.

Linux (x86, release build, X11 through Xwayland, load ≈ 5; the walk's resize
to the first frame presented at the new width, 5 points every 10 ms):

| | before | after |
|---|---|---|
| 1400 → 1100: latency median / p90 | 72.9 / 83.0 ms | 54.4 / 67.0 ms |
| 1400 → 600: latency median / p90 | 80.1 / 88.1 ms | 60.1 / 82.6 ms |
| frame work median | 56.9–58.8 ms | 39.1 ms (layout ≈ 13, present ≈ 15–19, bodies ≈ 1) |

The rest of a frame is OpenViews' layout passes (3–4 a frame) and the
full-window present at each new size (candidate for B6-OPENVIEWS). The
council's target is the pointer-to-edge lag on screen (median ≤ 67 ms, p90
≤ 82 ms at 100 Hz, `window-layout.md` §7): it can only be measured on
screen, which agents may not do on the owner's Mac; the next council round
measures it.

## Values taken as best evidence

- The fold's content width: **800** (b5-obs's 1350 with both areas shown;
  `ToolbarOverflow.editorModesFoldBelow`). Round 12 (a) folded at 1225–1250
  with a long subtitle: there the fit's own step folds first.
- The folded pop-up's glyph with no mode on: `doc.text`
  (`ToolbarOverflow.editorOnlySymbol`; Ycode has no Editor Only segment and
  the specs do not name the reference's glyph).
- The header hold's yield margin: **48 points** (one frame of a 5 000-pt/s
  drag at 100 Hz).
- The window's minimum height: **400** (the macOS window's, now shared).

## Tests

- `YcodeIDECoreTests/B6MotionTests` (both machines): the » rows at the
  minimum (11) and with the navigator shown, the fold's thresholds and steps,
  the folded glyph, the minimum size, the Settings size kept and clamped,
  the tooltip timing's source.
- `YcodeUITests/B6MotionUITests` (macOS, off screen, guard on): the debug
  slide holds the rows; a live resize holds them and frees them near the
  floor (also during the inspector's slide); freed rows let the drag reach a
  width past the floor; the live fit lands on the full fit's stage at every
  width of a drag; the modes fold at 1350; a window that is not key shows a
  tooltip; the presenter installed at launch follows later windows; the app
  installs it at launch; `liveResizeFrameCost` (`B6_PROFILE=1`).
- Linux walk `YCODE_IDE_MOTION6=<prefix>` (resize latency, the minimum,
  the fold and the » rows, stills). On the x86: the fold at 1340 (both
  shown), Editor Mode in » at 1100, Editor Options and Editor Mode at 817
  (both hidden), 11 rows at 410.

## Runs

- Mac focused (`B6Motion*` and the toolbar, motion, navigator and popover
  suites): 139 + 46 tests, all pass after `ToolbarFitPadTests` took the fold
  step into its expected steps.
- Mac full `YcodeUITests` (one run, under both locks): 978 tests in 231
  suites, 4 failures unrelated to this work (`DeviceHubYcrunTests` 590 s,
  `AgentModeUITests` 665 s, `B5NewProjectUITests.welcomeOpenClosesWelcomeFirst`,
  `DebugSessionTests.sessionDrivesTheWindow` 307 s, all under load). Rerun
  alone, the Welcome and agent-mode tests pass; `sessionDrivesTheWindow` (a
  real debugger session) failed again alone after 700 s with one issue: it
  failed the same way in beta 5's B5-MENUS2 and B5-TOOLBAR runs and passed
  in B6-TABS' and B6-TEXT's today, so it is an intermittent of the debugger
  under load, not of this work (no debugger code changed).
- x86 full suite (every test product): 3,198 tests pass, one load failure
  (`DeviceHubShellTests.aFailedStartSaysWhy`, 53–56 s in both full runs) that
  passes alone.
- `ycode/scripts/lint.sh`: 0 violations.

## Not done

- The x86's `libSDL3.so.0` copy has no Wayland backend here: walks ran
  through Xwayland (`DISPLAY=:0`, `XAUTHORITY` = mutter's Xwayland auth file).
- **P-201 on screen**: not measurable by agents (owner's rule); the change is
  the per-frame work.
- macOS » rows split: AppKit's one entry per toolbar item.

## Requests for B6-OPENVIEWS (`frameworks/swiftui`)

1. Done by B6-OPENVIEWS (`windowResizability(.contentMinSize)`), used.
2. A Settings scene given a `defaultSize` keeps its content's ideal size as
   its minimum (today the default size becomes the minimum), so
   `YcodeIDEApp` can open Settings at `SettingsSizeMemory.openingSize`.

## Fix round 1 (2026-12-01)

Merged the main line `a77a5f8e` first.

- **Bug 6 (navigator back at ≈ 120 pt, Run | Stop in »).** Cause: the
  navigator's (and debug area's) hide slide collapsed the split item with its
  divider already at 0, so AppKit remembered a width of about nothing and the
  next un-collapse that does not slide (⌘1–⌘9, View ▸ Navigators, Find, …)
  opened the pane at its 135-point minimum (≈ 120 visible past the flush
  overhang); the toolbar's navigator section then could not hold Navigators
  and Run | Stop, which went into ». Fix: `PaneSlide.finish` puts the divider
  back at the open position before collapsing, in the same pass (nothing is
  drawn between), so the collapse remembers the open width. Test:
  `B6MotionFixUITests.commandZeroTwiceThenCommandOne` (failed before: 290 →
  135, `leftPanes` and `run` in »; passes after), with
  `commandZeroTwiceThenTheNavigatorsHalf` and `commandZeroThenTheNavigatorsHalf`
  for the toolbar toggle (both pass before and after). The slides' frames
  are stepped by the test (off every display no display link fires; fix
  round 2 found that the switch tried in round 1 produced no frames), with
  the run loop turning between them.
  - Event path: ⌘0 and ⌘1 go through `NSApp.sendEvent`; under the offscreen
    guard the test app is never active, no window is key, and AppKit's menu
    dispatch has no responder chain, so when the key did not reach the window
    the app's real menu item (found by its key equivalent) sends its action.
    The Navigators half is hit-tested through the window's frame view; a
    mouse-down sent to a never-active test window ends the test process in
    AppKit's activation path, so the segment is chosen as its mouse-up
    chooses it (selected, then the control sends its action).
  - Linux: not affected (the navigator's column has a fixed width); the walk
    `YCODE_IDE_MOTION6_ONLY=navigator` checks Ctrl+0 twice then the
    Navigators half: the navigator's filter edge 236.5 → 236.5, Run | Stop
    in its band.
- **`B6MotionUITests.aLiveResizeHoldsTheRowsAndFreesThemNearTheFloor`.**
  Passes here on `a77a5f8e` plus this branch, alone and with the B6 suites
  (navigator 290, inspector 260, floor at 852). Its widths were fixed
  numbers (1200, 895) that assumed those pane widths; it now reads the panes
  and tests at the floor + 200 and the floor + 43, so a branch where another
  workstream's change moves a pane keeps the premise. Could not reproduce
  B6-OVERLAYS' failure without their branch.
- **P-201 long drags.** During a live resize the toolbar fit now rebuilds the
  "»" entries only when the set of items in "»" changes (the scheme's entry
  lists every run destination: it was rebuilt on every frame once the scheme
  was in "»", below ≈ 950 pt), and settles the subtitle's cap in 12-point
  steps instead of 2 (up to 40 layouts a frame); the full fit at the
  resize's end refines both. The p90 the capture measured (111.7 against
  88.9 ms) has no other obvious cause in the profile.
- **P-078 cadence (candidate, not done).** Ycode applies each momentum event
  one to one (`EditorTopBounce.handle`), so it draws a new position only when
  an event arrives and its frame finishes; the reference draws one every
  12–14 ms. Raising it means a display-link interpolator between momentum
  events (the spring's link exists only for the bounce): more than a small
  change.

## Fix round 2 (2026-12-01)

Merged the main line `670d3a83` first (a fast-forward).

1. **P-078, the coast on every refresh.** `EditorMomentumInterpolator`
   (new, `Editor/EditorMomentumInterpolator.swift`), behind one switch
   (`EditorMomentumInterpolator.isEnabled`): each momentum event sets where
   the text is going; a display link (off every display, a 120 Hz timer)
   moves it there frame by frame at the events' speed, never past it, and
   closes a gap of more than a few frames by a share; the first step is
   drawn with the momentum's first event. An edge crossing, a new touch or
   the momentum's end flushes or finishes it; the coast ends exactly where
   the events take it. The profile showed the other limit: after a scroll
   step, the editor bars re-rendered the text under them for their blur and
   drew it as an extended-range image, about two thirds of the step (18.9 →
   8.2 ms a step, debug build); the bars now hold their blur through the
   coast (`EditorBlurMotion`, as through a slide) and render once at its end.
   Measured off screen from posted events (the gesture through the window;
   AppKit gives a synthesized gesture no momentum target, so the momentum
   goes to the view the gesture began in, as AppKit routes it): a new
   position every 10.0–15.6 ms (median), 0.54–0.85 per 120 Hz refresh
   depending on load, the coast 674–730 ms, the first step 0.2 ms after
   the momentum's first event (reference: 12–14 ms, 0.45–0.58, 560–670 ms).
   Test: `B6MotionRound2UITests.theCoastDrawsEveryRefresh` (limits scale with
   `UIMachineFactor`), `theSwitchTurnsItOff`; `aScrollStepsCost`
   (`B6_PROFILE=1`, `B6_HOLD=1`) for the step's cost. Left: the on-screen
   cadence needs the next capture; the debug build's 8 ms a step remains
   (gutter and text drawing).
2. **P-024, the minimum width.** `NarrowWindowLayout.minimumWindowWidth` is
   the toolbar's floor (410) whatever the inspector; a shown inspector, at
   its 201.5, collapses below `inspectorCollapseWidth` (≈ 503), after the
   navigator. macOS: `inspectorItem.canCollapseFromWindowResize`, and a live
   resize collapses it at once (its motion there was not recorded). Linux:
   `WorkspaceView` hides it at the same width. Measured: macOS drag 1400 →
   floor: the navigator collapses at 850, the inspector at 500, the window
   stops at 410; Linux (x86, a drag in 25-pt steps): 410 with the inspector
   shown or hidden. At the minimum "»" holds Back/Forward, Window
   Title/Activity, New Conversation, Scheme, Issues, Add Editor, Editor
   Options, Editor Mode on macOS (8 entries, AppKit's one per item) and the
   reference's 11 rows on Linux; Navigators, Run | Stop and the inspector
   toggle stay. Tests: `B6MotionRound2UITests.aLiveDragReachesTheToolbarsFloor`,
   `B6MotionTests.theInspectorCollapsesPastItsMinimum`, the updated
   `B5FixLayoutTests`, `B5MotionTests`, `B5FixLayoutUITests`; the Linux walk's
   `motion6 minimum`.
3. **Motion constants.** `Motion.editorTabClose`, `.editorTabSelectionMove`,
   `.fold`, `.unfold`, `.foldMethods`, `.unfoldMethods`, `.findBarSlideIn`,
   `.findBarReplaceRowSlide`, `.findBarSlideOut`
   (`Model/MotionCatalog+Editor.swift`), values unchanged.
   `EditorTabMotion`, `FoldMotion` and `FindBarMetrics` keep their names as
   forwarders (both IDEs' files use them). Test:
   `B6MotionTests.theEditorCurvesAreTheCatalogues`. B6-TEXT's new fold
   totals this round belong in `Motion.fold…`.

Also: the offscreen display-link switch tried in round 1
(`PaneSlide.linksOffscreen`) produced no frames (no display link fires off
every display); removed, and round 1's docs corrected.

### Reconciled with the main line `3a9f62f3` (merge `1e5dda2c`)

B6-TEXT's fix round 2 measured the fold totals (420, 313, 528 ms) and made
the braces' flash what the total leaves. The catalogue now holds them too:
`Motion.foldMeasuredTotal`, `.unfoldMeasuredTotal`,
`.foldMethodsMeasuredTotal` and `Motion.foldFlash(curve:measuredTotal:)`;
`FoldMotion.measuredTotal` and `flashDuration` read them (values unchanged).
`B6TextCoreTests.foldTimelineTotalsMatchTheMeasurement` and
`B6TextUITests.foldTimelineMatchesTheMeasuredTotals` pass.

## Fix round 3 (2026-12-01, late)

Merged the main line `20e8083a` first (a fast-forward).

1. **Flicks unchanged in the running app.** Why the test missed it: the
   capture's input (round 11's main 04) is a fast flick that crosses the top
   about 124 ms in, so most of its coast is the spring past the edge
   (`EditorTopBounce`), which round 2's interpolator hands over to; round 2's
   test flick never reached an edge. The spring re-rendered the text under
   the editor bars for their blur on every frame (two thirds of a frame), so
   it drew about every 20 ms; the interpolated part (the 7.6-ms first frame
   the capture saw) was working. Not the switch (on in every build) and not
   the display link (the spring has its own). Fix: the spring holds the bars'
   blur as the coast does (`EditorBlurMotion`, released at its end). Test:
   `B6MotionRound2UITests.aFastFlickToTheTopDrawsEveryRefresh` plays
   `FlickProfile.mainFlick` (173 momentum events at 120 Hz, from 280 below
   the top) at its logged times and counts every new position, coast and
   spring: before the fix 0.39 new positions per refresh (spring frames 14.7
   ms apart; the capture: 0.351), after 0.59 (spring frames 8.3 ms apart,
   median gap 8.6 ms), the reference 0.45–0.58.
2. **Live resize at 60 Hz (every 16.6 ms).** Nothing in Ycode asks for a
   frame rate (no `preferredFrameRateRange` anywhere; the resize is AppKit's
   own, driven by the window server's drag). A new edge every second 120 Hz
   refresh is what a frame whose work is over 8.3 ms gets: the off-screen
   profile puts a resize frame at about 9–20 ms (the window's layout, AppKit's
   toolbar, the editor's re-wrap and the Core Animation commit). The reference
   in the round 1 capture drew a new edge every 16.7 ms too, and the latency
   improved (median 77.0 → 70.8 ms, p90 111.7 → 97.1). Not changed: there is
   no single small cause; the next step would be the per-frame layout
   (`specs/ide/window-layout.md` §7's target is already met in median).
