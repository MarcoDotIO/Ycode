# B6-TEXT (1.0.0-beta.6): editor text, minimap, folding and annotations

Clean room. Sources: `specs/ide/parity-inventory.md` rows P-055, P-056,
P-057, P-058, P-060 and P-072, `specs/ide/source-editor.md` (Code folding,
Gutter, Annotations), `specs/ide/editor-area.md` (§C.5, §D.6, G.3, K.5),
`specs/ide/reference-ui-5.md` (§6.3, §9.3), `docs/ROADMAP-1.0.md` (beta 6)
and Ycode's own code. No `research/`, reference tools, Xcode, Simulator or
Device Hub.

The shared model is in `YcodeIDECore/Editor/EditorFolding.swift`
(`EditorFolding`, `FoldMotion`) and `YcodeIDECore/Editor/MinimapLandmarks.swift`
(`MinimapLandmarks`, `EditorAnnotationLook`). Both IDEs draw from it.

## Per item

### P-055 MARK lines, JSON keys, line offset

- `// MARK:` comments are bold on both IDEs: macOS `Theme.apply`, Linux
  `EditorLineLayout.displayLine` (a run's new `bold` flag).
- The MARK rule starts at the number column, x 12 of the editor
  (`EditorAnnotationLook.markRuleStart`), and runs to the text's end. On
  macOS the gutter draws its part (`GutterView.markLines`). On Linux the
  rule is new (L-140: Linux ignored the setting).
- A JSON key is drawn in the keyword's colour and weight (#FF82B3 bold in
  dark) on both IDEs.
- **Not done:** the line offset (Ycode's lines 1–2.5 pt lower) and the
  background #252526 against #262626. The row gives no frame of reference
  for "y 169", so nothing here can be measured against it offline. A
  1-level background change belongs with the owner's council row 86
  decision.

### P-056 Minimap

Both IDEs have a landmark layer over the minimap. On macOS it is
`MinimapLandmarkView`. On Linux it is `MinimapLandmarkLayer` (an overlay
added in `EditorPanes.swift`).

- MARK titles are drawn bold (9 pt, best evidence) under a rule at each
  section.
- Each MARK and each declaration is one accessibility element with the
  role description "Minimap Landmark" (macOS). On Linux each is an element
  with the title as its label and "Minimap Landmark" as its hint. OpenViews
  has no role-description API (see toolkit requests).
- When the pointer rests on a landmark's bar, a chip appears 171 ms later
  (`MinimapLandmarks.hoverDelay`). The chip shows a kind tile and the name
  and sits left of the minimap. The bar is highlighted.
- A click outside the box scrolls to that point in 210 ms, ease-in-out
  (`MinimapLandmarks.clickScroll`).
- A drag of the visible-region box moves the text by the pointer's travel
  at 1/6 scale. The minimap's offset stays the one it had at the press, so
  the box stays under the pointer. Before, the drag recentred on every move
  and overshot (to line 316 instead of 137).
- Not done: the wheel over the minimap on Linux (L-149). It is in
  `EditorArea.swift`'s `Minimap`, which B6-TABS owns.

### P-057 Fold token and folded line

- A brace fold now hides the closing brace's line too
  (`FoldRegion.hiddenLines`), so the line numbers skip it. The fold line
  shows `{`, a capsule, then `}` and the rest of the closing line
  (`} else {`).
- The capsule is 27 pt wide, 3 pt inside each brace, #434242 in dark,
  with three dots. Light mode is not measured: Ycode uses #E3E3E3.
- On macOS, the text after `{` is hidden with a clear rendering colour,
  and the token and the tail are drawn over the current-line band. On
  Linux the painter cuts the line's runs at `{`.
- After a fold, the caret stays on the fold line, just after `{`.
- On Linux, a vertical move that lands on a folded line steps over the
  fold. A caret put inside a fold from elsewhere (find, jump) opens it.

### P-058 Fold and unfold motion

`FoldMotion` holds the measured curves:

| Action | Start (ms) | End (ms) | Curve |
|---|---|---|---|
| Fold | +213 | +579 | ease-in |
| Unfold | +195 | +495 | ease-out |
| Fold Methods | +187 | +671 | ease-in |
| Unfold Methods | +130 | +638 | ease-out |

The motion itself:

- The folded bodies squash into their fold lines while the lines below
  slide up. An unfold is the reverse.
- After the motion, both braces flash (`FoldMotion.braceFlash`, 300 ms;
  the flash's own timing is not measured).
- On macOS, `FoldMotionView` composes a picture of the open layout (gutter
  and text) over the scroll view.
- On Linux, the painter draws the open layout in clipped, translated and
  scaled pieces. A fold's lines leave the layout when its motion ends.
- Reduce Motion turns the motion off: on macOS, the system setting; on
  Linux, `OV_REDUCE_MOTION=1`.
- Tests can force the motion on or off with `foldMotionOverride`. A
  macOS window that is not on screen never animates.

The curves are the editor's own. B6-MOTION may move them into `Motion`
unchanged.

### P-060 Code folding on Linux

New in `SourceEditorController+Folding.swift` and `SourceEditorView+Folding.swift`:

- the regions (braces and comment blocks);
- Fold and Unfold (Ctrl+Alt+← / →), Unfold All, Fold and Unfold Methods &
  Functions (Ctrl+Alt+Shift+← / →), Fold and Unfold Comment Blocks;
- the ribbon (Settings ▸ Editing ▸ Code folding ribbon, off by default):
  triangles, a click folds or unfolds, and the hovered region is shaded;
- hidden rows (`+Wrap.swift`), the folded line, the caret and the motion.

The menu items go through the new `EditorFoldingTarget` /
`WorkspaceShellModel.performFolding(_:)` (YcodeIDEShell). B6-LINUX must
add the menu lines (below).

**Fold-ribbon hover is still to be observed** (`parity-inventory.md` §8).
Its look is kept in one constant: `EditorFolding.ribbonHoverShade` (0.12:
the hovered region's span in the ribbon column is shaded with the label
colour). Set it to 0 for no hover look. The capture's value replaces it.

### P-072 Annotations, change bars, word highlight

- **Line tint.** It runs from the number column (x 12, after the change
  column) to the text's end. Colours: #3A3523 for a warning, #4E2825 for
  an error.
- **Message band.** The message is right-aligned at the text's end in a
  brighter band (best evidence: between the tint and the tile). The band
  starts with a filled icon tile: ⚠ on #5B543A, ⊗ on #723A35.
- **Underlines.** A warning's is straight; an error's is dotted.
- **Change bar.** An outline in #0091FF over a #1B558A fill, at x 3–7. A
  staged change is the same shape in grey.
- **Instances of the symbol at the caret.** These get thin rounded boxes
  with no fill.
- **Linux gutter dot.** Removed (L-144).
- **Linux underline.** Linux issues carry no column, so the line's first
  word is underlined.
- **Not done: the stop-line annotation truncated to "Thread".** It is in
  `SourceTextView+StopAnnotation.swift` and the Linux debug gutter, which
  are outside this workstream's files.

## Values taken as best evidence (one constant each)

| Value | Constant |
|---|---|
| Fold-ribbon hover look (not observed) | `EditorFolding.ribbonHoverShade` |
| Light-mode token, tints, band, tile | `EditorFolding.tokenFill`, `EditorAnnotationLook.*(dark: false)` |
| Message band colour (dark) | `EditorAnnotationLook.band` |
| Brace flash length and colour | `FoldMotion.braceFlash*` |
| Minimap MARK title size; chip size and colours | `MinimapLandmarks.titleFontSize`, `chip*` |
| Click-scroll curve (210 ms; the curve's shape was not measured) | `MinimapLandmarks.clickScroll` |

## Lines for other workstreams (no commit here)

- **B6-LINUX** (`ShellCommands.swift`, `ShellMenus.swift`):
  - Add `ShellCommand` cases for the seven Code Folding selectors in
    `EditorFoldingCommands.selectors` ("fold:", "unfold:", "unfoldAll:",
    "foldMethodsAndFunctions:", "unfoldMethodsAndFunctions:",
    "foldCommentBlocks:", "unfoldCommentBlocks:").
  - Perform them with `model.performFolding(selector)`.
  - Enable them with `model.canFold`.
  - The editor already takes Ctrl+Alt+← / → and Ctrl+Alt+Shift+← / →
    itself.
- **B6-EDITING** (Linux `SourceEditorController.swift`): this branch adds
  two hook lines there. One is `foldsCaretMoved()` at the top of
  `noteActivity`. The other is `handleFoldKey(e)` in `surfaceHandleKey`.
- **B6-TABS** (`EditorPanes.swift`): this branch adds one `.overlay` on
  `Minimap` for `MinimapLandmarkLayer`. The Linux minimap's own drag
  gesture in `EditorArea.swift` is then covered by the layer, and the
  layer takes clicks and drags.
- **Shared, small:** this branch also edits files that no workstream owns:
  - `FoldRegions.swift`: `hiddenLines` now includes the closing line;
  - macOS `SourceEditorController.swift`: three hook lines (the fold
    token draw, the match draw, `applyFolds`' will/did-change pair);
  - Linux `SourceEditorController+Wrap.swift`: hidden lines take no row;
  - `ShellDriver.swift`: the `YCODE_IDE_B6TEXT` walk.

## Toolkit request (OpenViews, through the orchestrator)

- An accessibility role description modifier
  (`.accessibilityRoleDescription(_:)`). With it, the Linux minimap
  landmarks would read "Minimap Landmark" as their role, as on macOS.
  Until then the text is their hint.

## Tests

- `YcodeIDECoreTests/B6TextCoreTests` (6 tests: the folded line, the token
  geometry and caret, the fold curves, the ribbon hover region, the
  landmarks and drag mapping, the annotation look). These run on macOS and
  Linux.
- `YcodeUITests/B6TextUITests` (5 offscreen tests, with the
  `CYcodeTestOffscreen` guard):
  - MARK bold, rule and JSON keys;
  - the minimap's landmarks, chip, click scroll and drag;
  - the folded line and caret;
  - the fold motion (stepped frames);
  - annotations, change bars and instances.
- Updated: `FoldingTests`, `EditorCommandsWindowTests.foldingCommands` and
  `FoldRegionTests.braceRegions`. A brace fold now hides its closing line,
  and the caret goes to the fold line.
- Linux walk: `YCODE_IDE_B6TEXT=<prefix>` (`ShellDriver+B6Text.swift`).

## Results

- Mac, focused (`B6TextUITests`, `B6TextCoreTests`, `FoldingTests`,
  `FoldRegionTests`, `EditorCommandsWindowTests`): 21 tests, all pass.
- Mac, full `YcodeUITests` (taken with the full-suite lock): 974 tests, 5
  failures. Two are known load flakes:
  `DeviceHubYcrunTests.aDeviceYcrunBooted…` and
  `B5NewProjectUITests.welcomeOpenClosesWelcomeFirst`. Two passed when
  rerun alone: `runsTestsAndMarksResults` and
  `inspectorFollowsTheEditorAfterItsFrame`. One was caused by this branch:
  `EditorChromeR40Tests.testDiamondsReplaceNumbersAndIssuesHaveNoGutterGlyph`.
  That test now accounts for the P-072 tint in the number column, and it
  passes.
- x86, full `swift test`: every product passes. Exception:
  `DeviceHubShellTests.aFailedStartSaysWhy` failed once in the full run
  (load). It passed when rerun alone.
- Mac screenshots: `.build-ide/b6-shots/mac-p055-*`, `mac-p056-*`,
  `mac-p057-*`, `mac-p058-*`, `mac-p072-*` (dark, and light where named).
- Linux walk on the x86, through Xwayland (`DISPLAY=:0`,
  the session's Xwayland authority file (`XAUTHORITY`), SDL's x11 driver;
  the shared SDL3 copy has no Wayland driver). It wrote 14 states to
  `<x86 work folder>/shots/b6-*.png` on the x86. The walk printed:
  - 67 landmarks;
  - the chip on "Greeting";
  - a click from top 0 to 2411.8;
  - a drag of 20 points moving the text 120 points (expected +120);
  - a fold of line 8 hiding 9–11, with the caret on line 8 and the tail
    "}";
  - the ribbon hover covering 8...11;
  - Fold Methods folding 33 regions.

## Fix round 1 (2026-12-01)

- **Bug 5: issue annotations stay on their old lines after the file
  changes on disk.**
  - Cause: the editors kept issues keyed by the line numbers the build
    reported. An edit only greyed them, and a reload from disk did
    nothing. Handing in the same issues again (any refresh) also put
    them back on their old lines.
  - Fix: `IssueLineTracker` (YcodeIDECore), on both IDEs.
    - An edit moves the issues below it, and drops an issue on a line
      it removes.
    - A reload from disk drops them all.
    - Issues handed in again replace what is shown only when they
      differ from the last ones. Until then, moved or dropped issues
      stay as they are.
  - macOS: `SourceEditorController+IssueLines.swift`, with hooks in
    `setIssues`, `noteEdit` and `reloadFromDisk`.
  - Linux: `WorkspaceShellModel` (`issueLines`, `moveIssues(in:range:)`,
    `dropIssuesForReload`), with hooks in `followChanges`,
    `checkOpenFilesOnDisk` and the banner's Reload.
  - Tests:
    - `B6TextUITests.issueAnnotationsFollowEditsAndDropOnReload` (macOS);
    - `B6TextShellTests.issuesFollowEditsAndDropOnReload` (Linux). It
      failed with the hooks removed and passes with them;
    - `B6TextCoreTests.issueLinesFollowEditsAndReloads`.
- Bug 5 also moves issues correctly when an edit starts at a line's
  beginning. Deleting or inserting a whole line moves that line's issue
  with it (or drops it).
- **P-056: the chip with a real pointer.**
  - Cause: the minimap layer added its tracking area only in
    `updateTrackingAreas`. AppKit calls that only for views that already
    have an area, so the layer never had one, and no real pointer
    reached it. The gutter's ribbon hover had the same fault.
  - Fix: both views add one `.inVisibleRect`, `.activeAlways` area in
    `viewDidMoveToWindow` (and again in `updateTrackingAreas`).
    `mouseEntered` hovers too.
  - Tests:
    - `B6TextUITests.minimapChipShowsForARealMouseMove`. It fails before
      the fix (the layer has no tracking area);
    - `ribbonHoverShowsTheBlocksCapsuleForARealPointer`.
    - Both build an enter event that carries the tracking area and send
      it through `NSWindow.sendEvent`. A window kept off every display has
      no window-server number, so AppKit does not dispatch a synthesized
      crossing event to it. The test then hands the event to the area's
      owner, through the area.
- **The observed spec (`editor-depth-observed.md`, 57355791).**
  - §2, the fold ribbon: a 6-pt strip in each nesting level's grey
    (#3A3A3A at type level, #4C4C4C at method level). On hover, an 11-pt
    capsule spanning the block: #222222 fill, #6F6F6F sides, #9F9F9F
    ends. It replaces `ribbonHoverShade`; the fade is
    `EditorFolding.ribbonHoverFade` (0, not timed). The open/folded
    triangles are gone.
  - Gap: Ycode's ribbon column is the 12 pt before the code, so the strip
    is 3–9 pt left of the text, not 12–18. The gutter's width was left
    as it is.
  - §10:
    - the chip sits at the minimap's left edge;
    - a MARK's chip shows a flag;
    - light warning: band #EFDA9F, code tint #FCF4DE;
    - light error band: #F8D2CC;
    - light change bar: #ABCFFD;
    - minimap issue marks: warning #DECB94, error #E6C3BE in light. The
      dark values are not measured; they use the tile colours.
- **OpenViews round 2 (ba70634b):** the Linux minimap landmarks now carry
  the role description "Minimap Landmark".
- Results:
  - Mac: `B6TextUITests` 8/8, plus every `B6` suite and the focused
    folding tests; all pass.
  - x86: the `B6`, folding, text-command and shell-editing tests pass.
  - The Linux walk (Xwayland) shows the ribbon strip and capsule.

## Wrap-width regression at 770e782f (2026-12-01)

Four council tests failed on the main line:

- `CouncilRound4EditorTests.bandsWrapToThreeRowsPerLine`
- `CouncilRound4EditorTests.blockRunsAreOneRectanglePerRow`
- `CouncilRound5EditorTests.splitPanesWrapBeforeTheirOwnMinimaps`
- `CouncilRound6EditorTests.spaceRuleAtTheSplit`

There were two separate causes.

1. **82 columns instead of 80.** This is the test environment, not a
   beta 6 commit.
   - This Mac's preferred scroller style is now overlay, as with no mouse
     attached. The editor follows the system's style: with no scroll-bar
     lane, the minimap moves right and the text gains about 2 columns.
   - A first-parent bisect blamed 2bfb8a90, which only touches OpenViews,
     so it cannot be the cause. `271cde38` itself measured 19 columns
     where 17 are expected at 1100 points.
   - The council measured the legacy 17-point lane. The R4/R5/R6 helpers
     now pin `.legacy` (`CouncilRound5EditorTests.pinLegacyScroller`).
2. **36 columns at 1100 points instead of 17 (the split tests).**
   - Culprit: 8093cad6 (B6-OVERLAYS fix round 1). The find bar's new
     Replace row span (`replaceRow.trailing == bar.trailing`) was at
     `.defaultHigh`. That is above the split view's holding priorities, so
     the row's content (fields and buttons) held every editor pane at
     about 437 points. A narrower window then squeezed the navigator to
     135 and the inspector to 201.5 instead of the editor.
   - Bisect with a layout probe: 7c7e5235 good (editor area 550), 0a24471c
     good, 8093cad6 bad (876).
   - Fix: that constraint now sits just below `.defaultLow`
   (`Editor/FindBar.swift`, B6-OVERLAYS' file, one line).

After both fixes, all four tests pass, and so do every `B6` suite and the
R4/R5/R6 council suites on the Mac.

## Fix round 2 (2026-12-01): fold motion totals (P-058)

- **Cause.** The curves' start delay and duration were already right:
  `Motion.Curve` holds +213 → +579 as a delay of 156 ms after the input
  latency, then a 366-ms motion. But after the motion the braces flashed
  for a fixed 300 ms. From the first moving frame to the end, Ycode took
  666 (fold), 600 (unfold) and 784 ms (Fold Methods); the capture showed
  688, 608 and 783.
- **Fix.** `FoldMotion.measuredTotal` holds the measured totals: 420, 313
  and 528 ms. Unfold Methods was not measured, so it is its motion plus
  unfold's flash. The flash is the total less the motion
  (`flashDuration`: 54, 13 and 44 ms; at least one frame), and
  `FoldMotion.total` gives the whole change. Both editors end the flash on
  it.
- **Tests.**
  - `B6TextCoreTests.foldTimelineTotalsMatchTheMeasurement`: the curve's
    first moving frame comes at its delay, and the change lasts the
    measured total.
  - `B6TextUITests.foldTimelineMatchesTheMeasuredTotals`: the macOS
    editor's fold, unfold and Fold Methods, stepped a frame at a time.
    The first moving frame to the end is within two frames of 420, 313
    and 528 ms.
  - The Linux editor uses the same `FoldMotion` timeline in `foldFrame`
    and `foldFlash`.
- **Results.** Mac: the focused tests plus every `B6` suite pass (58 + 27
  + 33). x86: the `B6` tests pass (27 + 32).

## Fix round 3 (2026-12-01, late)

1. **Annotations after an on-disk change, and the toolbar counts.**
   - **Why the test missed it.** The app does take `reloadFromDisk`: the
     editor area's once-a-second `followDisk` calls
     `followDiskIfUnedited`. But the test handed the *same* issues in
     again. In the app, the next pass of
     `WorkspaceSession.displayedIssues` differs after the file changes
     (the language service's live issues change). The tracker took any
     different pass as wholly new and put the build's old issues back on
     lines 6–7.
   - **Toolbar counts.** They were counted only on `.issues`. During a
     build the Issue navigator still counts the last build's issues as
     its own (`isBuilding`), and the build's end did not count again, so
     ✕1 ⚠2 stayed after a clean build.
   - **Fix.** `IssueLineTracker` now follows each issue: its moved line,
     or dropped by an edit or a reload. Every pass keeps those places;
     an issue seen for the first time shows on its own line; a build
     start forgets the places.
   - The toolbar counts are now one function
     (`WorkspaceWindowController+IssueCounts.swift`), also called when a
     build ends.
   - Small hooks in `WorkspaceWindowController.swift` (the shared
     window file): the build start and end call these two.
   - Linux: `EditorIssueKey` (YcodeIDEShell) gives each issue its key;
     `WorkspaceShellModel.build` forgets the places when a build starts.
   - **Test.** `B6TextUITests.issuesStayDroppedAfterARevertOnDiskAndCountsFollowTheBuild`,
     on the app's own path:
     - a scripted engine's build through `WorkspaceSession.build`;
     - a revert on disk;
     - `editorArea.followDisk()`;
     - a different issue pass (`packageIssues`), where the old
       annotations stay off;
     - a clean rebuild, after which ✕0 ⚠0 on both the activity view and
       the issue capsule.
   - Updated: `B6TextCoreTests.issueLinesFollowEditsAndReloads`. The
     Linux shell test passes with the new tracker.
2. **Sticky scope headers.**
   - **Cause.** The header kept a scope whose closing brace had already
     scrolled up to it: the brace's line was the half line under the
     header, right below its own scope's first line.
   - **Why the test missed it.** The tests checked the header's rows
     only at a few offsets where no scope ended near the header.
   - **Fix.** `StickyHeaderRule.trim` (YcodeIDECore), on both IDEs: a
     scope stays pinned only while its closing line's top is at or below
     the bottom of a header that includes it.
   - Hooks: macOS `updateStructureHeader`, Linux
     `SourceEditorView+Sticky.swift`.
   - **Test.** `B6TextUITests.stickyHeaderShots` scrolls the editor's clip
     view, the scroll view's own path, to whole and part lines. It checks
     that every pinned scope's closing line is below the header; at
     209 pt only `struct Ledger` stays.
3. **Current-line highlight.**
   - **Cause.** The band's line is set on selection changes. An edit that
     moves the caret's line without moving its selection notification
     (a line added or removed above it, as Undo or another insertion
     point does) left the band on the old line number. That put it one
     line below the caret after a line above it went away.
   - **Why the test missed it.** The tests set the selection directly,
     which always sends a selection change.
   - **Fix.** `caretLineAfterEdit()` finds the line again from the new
     line index at the end of each `textDidChange` (one hook line in
     `SourceEditorController.swift`).
   - **Test.** `B6TextUITests.currentLineFollowsTheCaretWhenReturnIsTyped`.
     Return and Delete are sent through `NSWindow.sendEvent`, then a line
     is added and removed above the caret. With the hook disabled, it
     failed on the line added above; it passes with the hook.
- **Results.**
  - Mac: the focused tests plus every `B6` suite pass (85 + 32 + 38).
  - x86: the `B6` tests pass (32 + 37).
