# B6-EDITING: several insertion points, the Linux editor's gaps, text undo (1.0.0-beta.6)

Items: P-061 and P-077 of `specs/ide/parity-inventory.md`, and beta 5's
leftovers from `specs/ide/source-editor.md`, "Text undo belongs to the
file". Clean room: facts come from `specs/`, `docs/`, Ycode's own code and
AppKit's public behaviour (the text view's undo names and coalescing were
read black-box from a plain `NSTextView` in a test program, not from Xcode).

## Toolkit request (B6-OPENVIEWS)

Written first, as the brief asks. The Linux editor draws its text, carets
and selections itself on a `Canvas` (`SourceEditorView.swift`), so
several insertion points need **no** toolkit change: the extra carets and
selections are drawn by `SourceEditorController+Selections.swift` and the
⌃⇧-click reads `TextSurfaceConnection.pointerModifiers`, which exists.

One toolkit change is needed, for the Edit menu's Undo and Redo titles
("Undo Typing", as on macOS). The toolkit draws those two items itself
(`EditCommandItem` in `frameworks/swiftui/Sources/SwiftUI/App/MenuBar.swift`)
with the fixed titles "Undo" and "Redo", and the app cannot replace them
without losing undo in text fields. The request:

```swift
// TextSurface.swift: a new requirement with a default.
public protocol TextSurfaceClient: AnyObject {
    …
    /// The Edit menu item's title for `command` on this surface ("Undo
    /// Typing"); nil keeps the toolkit's own ("Undo").
    func surfaceMenuTitle(for command: TextSurfaceCommand) -> String?
}
extension TextSurfaceClient {
    public func surfaceMenuTitle(for command: TextSurfaceCommand) -> String? { nil }
}
// TextInputClient (Focus.swift) gets `func menuTitle(for: StandardEditCommand) -> String?`
// (default nil); TextSurfaceAdapter forwards it; EditCommandItem shows
// `client?.menuTitle(for: command) ?? command.title`.
```

The Linux editor already implements the method with that exact signature
(`SourceEditorController.surfaceMenuTitle(for:)`), so the titles follow as
soon as the requirement lands; no app change is needed then. Until then
the Linux menu reads "Undo" / "Redo" while the buffer knows the names
(`EditorBuffer.undoMenuTitle`, tested).

## P-061: several insertion points (both IDEs)

The reference: ⌃⇧-click adds insertion points ("3 selected ranges" in the
status bar), typing edits all, ⌘Z undoes it as one step.

- **Model (`YcodeEditorKit`).** `EditorBuffer.otherSelections` holds the
  selections besides the primary one (`EditorBuffer+Selections.swift`):
  `addInsertionPoint(at:)` (⌃⇧-click), `setSelections(_:primary:)`
  (sorted, overlaps merged), `collapseSelections()` (Escape),
  `allSelections`, `selectionCount`. `editEachSelection` (EditorBuffer.swift)
  edits at each selection as one undo step; typing at several insertion
  points coalesces into one step as at one caret. Typed text, Return, Tab,
  Delete Backward and Forward, Paste, Cut and Edit ▸ Delete act at each;
  Copy joins the selections' texts one per line. Undo and Redo bring the
  insertion points back. A click, a caret movement, Select All or any
  ordinary selection change returns to one selection, as the macOS
  editor's `multipleRanges` does.
- **Linux.** Ctrl+Shift-click (Ctrl stands for ⌃ and ⌘ on Linux) adds an
  insertion point (`SourceEditorController.press`, through
  `TextSurfaceConnection.pointerModifiers`); moving the pointer while that
  press is held does not select. The other selections are tinted as the
  primary one and the other insertion points drawn as 1.5-pt carets that
  blink with it (`SourceEditorController+Selections.swift`, two calls in
  `SourceEditorView.swift`). Escape returns to one. The status bar reads
  "3 selected ranges" (`EditorPositionText`, shared). Editor ▸ Selection's
  Select All Symbols, Split Selection By Lines, Balance Delimiters, Select
  Column Up / Down, Editor ▸ Edit All in Scope and Find ▸ Select Next /
  Previous Occurrence now work (they were disabled, L-135), with the macOS
  IDE's `TextCommands` (`WorkspaceShellModel+EditingCommands.swift`).
- **macOS.** The text view already had several selections (Select Column,
  Split Selection, Edit All in Scope). ⌃⇧-click now adds an insertion
  point: AppKit offers a Control-click to the contextual menu first, so
  both `menu(for:)` and `mouseDown(with:)` take it
  (`SourceEditorController+InsertionPoints.swift`). The status bar reads
  "3 selected ranges". A keystroke at several insertion points used to be
  its own unnamed undo step; it is now part of one "Typing" step that
  coalesces with the next keystroke (below).
- Not observed and not built: what a ⌃⇧-click on an existing insertion
  point does (Ycode keeps it), and whether arrows move every insertion
  point (Ycode returns to one, as before on macOS). Both are candidates
  for the capture.

## Beta 5 leftover: text undo is the file's (macOS)

The problem: two panes on one file shared one undo manager, but the steps
in it were the text views' own, and a step applies to the text of the text
view that made it. So when a pane that had edited the file showed another
file, its steps had to go: the file's history was cleared.

The change: the text views register nothing (`SourceTextView.shouldChangeText`
turns registration off around AppKit's own check). Every change of a file's
text is recorded as a `TextUndoStep` of the file (`TextUndoHistories.record`)
and undone or redone through whichever editor shows the file
(`applyUndoEdits`), so its text change reaches the other panes as every
change does (`mirror`). A pane that leaves the file takes nothing with it.

The steps follow AppKit's text view, read black-box from a plain
`NSTextView` in a test program:

| Input | Step |
|---|---|
| Typed text, Return, Tab, Delete Backward (also over a selection) | "Typing"; consecutive ones coalesce while the insertion point stays where the last left it |
| A keystroke at several insertion points | part of the same "Typing" run (P-061) |
| Paste, Cut | "Paste", "Cut" (AppKit names them) |
| Delete Forward, Delete Word, Edit ▸ Delete | its own step, no name ("Undo") |
| A command (Comment Selection, Move Line Up, …) | its own name, as before |

A save ends the typing run. The rest of "Text undo belongs to the file"
is unchanged: a reload after a change on disk and closing the file's last
editor clear the history; the navigator's and Find navigator's steps stay
the window's.

"One text store": the panes keep their own text storage (each pane has its
own folds and layout), and every change is copied to the others as the
same edit, with no step of its own; the history and the text are one.
Sharing one `NSTextContentStorage` between panes would share the folding
delegate too, so it was not done.

## Beta 5 leftover: Linux Undo and Redo titles

`EditorBuffer` names its steps as the macOS text view does
(`undoActionName`, `undoMenuTitle` "Undo Typing"); the Linux model's
commands name theirs (Shift Right, Move Line Up, Comment Selection,
Re-Indent, …). The Edit menu's Undo and Redo items are the toolkit's own
(they act on the focused text), so the title needs the toolkit request at
the top of this file; `ShellMenus.swift` needs no change.

## P-077: the Linux editor's gaps

| Gap | Now |
|---|---|
| Placeholders removed, raw `<#` shown (L-078, L-138) | Completions insert a snippet's stops as `<#…#>` placeholders and select the first; placeholders draw as rounded tokens with their name; Tab / ⇧Tab go to the next / previous one, Return puts its text in, a click inside one selects it. The token keeps the delimiters' four cells (the macOS editor collapses them; the Linux cell layout is `EditorLineLayout`, B6-TEXT's). |
| Ctrl-based caret keys (L-077) | ⌥ (Alt) moves and deletes by word, ⌘ (Ctrl) to the line's start or end, as on macOS. Ctrl+↑/↓ and Ctrl+Alt+←/→ go on to the menu bar (⌃⇧↑ Select Column Up, ⌥⌘← Fold). |
| Escape opens completion (L-228) | Escape returns several insertion points to one, else closes the list or the find bar; Ctrl+Space asks for completions. |
| Re-Indent, Format, Balance Delimiters, font size | Re-Indent, Reformat To Width, Format to Multiple Lines, Add Documentation, Balance Delimiters, Edit ▸ Duplicate and Editor ▸ Font Size work, as on macOS. |
| Fix-its, Fix All (L-139, L-085) | Editor ▸ Fix All Issues applies every fix-it of the open file's issues as one "Refactor" step, as the macOS window does. Not done: the per-line fix-it menu on clicking an annotation (the annotations are drawn in `SourceEditorView.swift`, B6-TEXT's) and code actions. |
| Display settings never read (L-140) | not done: drawing them is in `SourceEditorView` / `EditorLineLayout` (B6-TEXT's files). |
| Predictive completion (L-142) | not done (the model and the ghost text are a separate piece). |
| Text drag, scroller drag, Markdown bold (L-149); context menu's 4 items (L-083, L-084) | not done; the context menu is in `SourceEditorView.swift` (B6-TEXT's). |
| Format File / Format Selection | not done on Linux (swift-format runner). |
| Editor ▸ Show Completions was disabled | It asks the editor for completions (`EditorViewActions`, the editor's controller). |

## Files

New: `YcodeEditorKit/EditorBuffer+Selections.swift`,
`YcodeIDECore/Model/EditorPositionText.swift`,
`YcodeIDEShell/WorkspaceShellModel+EditingCommands.swift`,
`ycode-ide/SourceEditorController+Selections.swift`,
`ycode-ide/ShellDriver+B6Editing.swift`,
`YcodeUI/Editor/SourceEditorController+InsertionPoints.swift`; tests
`EditorMultipleSelectionTests`, `B6EditingShellTests`, `B6EditingUITests`.

Owned and changed: `EditorBuffer.swift`, `EditorKeyBindings.swift`,
`EditorCompletions.swift`, the Linux `SourceEditorController.swift`,
`TextUndoHistories.swift`, `SourceEditorController+TextUndo.swift`.

Hooks in files this workstream does not own (one to a few lines each):

- `ycode-ide/SourceEditorView.swift` (B6-TEXT): two calls in the painter,
  `drawOtherSelections` after the selection's fill and
  `drawTokensAndCarets` after the issue annotations.
- `ycode-ide/EditorArea.swift` (B6-TABS): `CaretPositionLabel` draws
  `c.positionText` ("3 selected ranges").
- `YcodeUI/Editor/SourceEditorController.swift` (`SourceTextView`): the
  undo hooks (`shouldChangeText` turns the text view's registration off and
  records the step; insertText, Return, Tab, Backtab, Delete Backward and
  marked text count as typing; `editEachSelection` is one step), the
  ⌃⇧-click in `mouseDown` and `menu(for:)`, `multipleRanges` telling the
  status bar; the controller's `undoTyping` counter replaces the beta 5
  storage observer, which the new path makes unnecessary.
- `YcodeUI/Window/WorkspaceWindowController.swift`: the status bar shows
  "3 selected ranges" (`debugArea.positionLabel`, a public label; no change
  in B6-MOTION's `DebugAreaController.swift`).
- `YcodeIDEShell/StructuredEditors.swift`: the editor-action hook asks
  `+EditingCommands.swift` before `+FindMenu.swift`.
- `YcodeIDEShell/WorkspaceShellModel+Editing.swift`: Shift, Move Line and
  Comment name their undo steps.
- `ycode-ide/ShellDriver.swift`: the walk's one dispatch line.

## Linux walk

`YCODE_IDE_B6EDITING=<prefix>` with `YCODE_IDE_B6EDITING_FILE` (default
`Points.swift`) on a package whose file has three `let` lines and a
`<#placeholder#>`. The shared `libSDL3.so.0` copy has only SDL's x11 driver, so the walk
runs on the x86 desktop through Xwayland: `DISPLAY=:0` with
the session's Xwayland authority file (`XAUTHORITY`). After merging `b6-ov` (the toolkit's multi-cursor text
path, as the orchestrator allowed) the walk was run again, with the same
results.

The toolkit's `TextEditingModel` (b6-ov) and `EditorBuffer` share the
rules the orchestrator named: overlapping selections merge, an edit at
several selections is one undo step, Escape keeps the primary one. Two
differences stay, both following the macOS source editor: arrow keys
return the editor to one selection (the toolkit's text fields move every
caret), and ⌃⇧-click on an existing insertion point keeps it (the
toolkit's removes it). Both are open facts for the capture.

## Tests

- `EditorMultipleSelectionTests` (EditorKit, 7): ⌃⇧-click points, typing
  and deleting at each, one undo step with the points back, copy / cut /
  paste at several selections, a move or Escape returns to one, Return and
  Tab at each, the undo names. `EditorBufferTests.keyBindings` updated for
  the ⌥ / ⌘ keys.
- `B6EditingShellTests` (YcodeIDEShell, 6): Select Column, Split
  Selection, Select Next Occurrence, Edit All in Scope; Re-Indent,
  Duplicate, Move Line, Shift, Comment and Balance with their step names;
  Fix All Issues; Font Size; Show Completions; completions keep
  placeholders.
- `B6EditingUITests` (macOS, offscreen, 5): ⌃⇧-click through `menu(for:)`
  and `mouseDown`, "3 selected ranges" in the status bar, typing at three
  points undone in one ⌘Z; Delete Backward at several points; AppKit's
  coalescing and names; split panes after one pane leaves the file;
  screenshots. `TextUndoPerFileUITests.twoEditorsOnOneFileShareItsTextAndHistory`
  now expects the remaining pane to undo the leaving pane's step.
- Linux walk `YCODE_IDE_B6EDITING` (above).

Runs on 2026-11-30: Mac focused 54 tests pass (11 UI, 6 shell, 37
EditorKit). Mac full `YcodeUITests`: 974 tests, 5 failures under load,
4 of which pass alone (`remoteSimulatorSortsWithTheSimulatorsByRuntime`,
`welcomeOpenClosesWelcomeFirst`, `DeviceHubYcrunTests.aDeviceYcrun…SIGTERM…`,
`getARuntimeOnAMac`); `BreakpointEditingTests.conditionsLogPointsAndSymbolicBreakpoints`
hit its 300 s limit both times (a real lldb-dap session behind the shared
debugger-test lock, no editor code; it failed the same way in B6-TABS's
full run the same afternoon). x86 focused 33 + 37 pass; x86 full suite (run twice, before and after
merging `b6-ov`) 3,198 tests in 41 runs, one failure each time
(`DeviceHubShellTests.aFailedStartSaysWhy`, a 56 s timeout in the full
run) that passes alone with its suite.

## Screenshots

- Mac: `ycode/.build-ide/b6-shots/editing-1-three-insertion-points-macos.png`,
  `editing-2-typed-at-three-macos.png`, `editing-3-after-cmd-z-macos.png`.
- x86: `<x86 work folder>/shots/b6editing-three-points.png`, `-typed`,
  `-undone`, `-placeholder`, `-column`.

## Merge of the main line (00609829), 2026-11-30

- Conflict: `WorkspaceWindowController`'s selection hook keeps the "3
  selected ranges" line and B6-OVERLAYS' module Quick Help path.
- Fixed in the merge: `EditorCompletion` kept `kind` and `documentation`
  only for snippet items (both sides' edits met there); now for every
  item. The Linux insertion points, other selections and placeholder
  tokens skip folded lines (B6-TEXT's folds). `YCODE_IDE_B6EDITING` joins
  the driver's switch list.
- B6-OVERLAYS' finding: in the Linux completion list a click selects the
  row; a second click on it within the double-click time, or Return,
  accepts it.
- Runs after the merge: Mac focused (`B6|FoldingTests|EditorTabModelTests|
  EditorChromeR40Tests|FoldRegionTests|FindBarTests|ToolbarFitPadTests|
  TextUndoPerFile|EditorBufferTests|LanguageUITests|ShellEditingTests`
  plus `EditorMultipleSelectionTests`) 173 tests pass; x86 the same filter
  113 pass, `EditorMultipleSelectionTests` 7 pass. Walks on the x86
  through Xwayland: `YCODE_IDE_B6EDITING`, `YCODE_IDE_B6TEXT` and
  `YCODE_IDE_OVERLAYS6` draw the insertion points, placeholders, folds,
  minimap chips and the find bar together (`<x86 work folder>/shots/
  b6editing-*`, `merged-b6text-*`, `merged-overlays6-*`).
- Note for full runs: before the merge was committed, `LanguageWindowTests.
  liveIssuesCompletionAndDefinition` failed because Ycode's Issue
  navigator listed the worktree's own "Unresolved merge conflict"; it
  passes once the merge is committed.

## Fix round 1 (2026-12-01)

Merged the main line `a77a5f8e` first (a fast-forward: the branch was
already contained in it).

- **Bug 3, ⌃⇧-click adds no insertion point (macOS).** Two causes.
  1. Bug 1 (B6-TABS, fixed in `db8881c4`): the jump bar's `hitTest(_:)`
     claimed any point under a path segment's x range, so the click never
     reached the text. Merged; checked on top of it.
  2. Ours: AppKit hands a ⌃-click to `menu(for:)` and then, with no menu, to
     `mouseDown(with:)`. Both added the insertion point; with §8's removal
     rule the second call removed what the first added. Each click
     (timestamp, event number, window) is now taken once.
  A ⌃⇧ right mouse-down adds the point too. Test (real event path):
  `B6EditingUITests.controlShiftClickThroughTheWindowAddsInsertionPoints`:
  a ⌃⇧ mouse-down/up pair through `NSWindow.sendEvent` on the ordered-in
  offscreen window; it fails before the fix (no point added) and passes
  after.
- **Testing the real event path.** In a test the app is never active
  (the offscreen guard suppresses activation), and AppKit then passes a
  click only to a view that takes the first mouse: none of the clicks
  reached the text view (a plain view showed the same in a probe).
  `SourceTextView.takesFirstMouseForTesting` lets tests in; the app keeps
  AppKit's answer. The silent exit B6-TABS saw: a mouse-up posted to the
  queue for a tracking loop that never ran (a ⌃⇧-click runs none) stayed
  in the queue, and the test process exited after the test, code 0, no
  report. Sending the mouse-up through the window instead removed it.
- **`editor-depth-observed.md` §8 on both IDEs.** ←, →, ↑ and ↓ move every
  insertion point (none collapse; ones that meet merge); ⌃⇧-click on an
  insertion point removes it (down to one). EditorKit (`move`,
  `moveVertically`, `addInsertionPoint`), macOS (`moveLeft` … `moveDown`,
  `addInsertionPoint(at:)`). Tests: `EditorMultipleSelectionTests.arrowsMoveEveryInsertionPoint`,
  `B6EditingUITests.arrowsThroughTheWindowMoveEveryInsertionPoint` (keys
  through `NSWindow.sendEvent`), the removal step of the ⌃⇧-click test,
  and the Linux walk's `removed` state (`b6editing arrows: right=[4, 18,
  31] down=[18, 31, 45] afterRemove=[4, 31] status="2 selected ranges"`).
- **Linux.** The Linux ⌃⇧-click goes through the toolkit's real pointer
  path in the `YCODE_IDE_B6EDITING` walk (`OpenViewsAutomation.click` with
  Ctrl+Shift) and works; the jump-bar fault is macOS only.
- **Runs.** Mac, the focused filter plus every `B6` suite, serially
  (`--no-parallel`: UI suites that deliver real events share one event
  queue): UI 65 tests, one failure,
  `B6MotionUITests.aLiveResizeHoldsTheRowsAndFreesThemNearTheFloor`
  (fails alone too; B6-MOTION's navigator header hold, not touched here);
  shell 58, EditorKit 39 + 39 pass. x86: 58 + 39 + 39 pass.
- **Syntax Coloring API (B6-LINUX's request).**
  `EditorBuffer.setColoringLanguage(_:)` colors the text as another
  language (nil: the file's own, `fileLanguage`; `.plain`: None), keeping
  the text, selection and undo history; `coloringOverride` is the
  menu's check mark. `textRevision` moves so the editor draws the new
  colors and schedules the parser pass. Test:
  `EditorColoringLanguageTests.recolorsAsAnotherLanguageAndBack`. The menu
  wiring (13 items) is B6-LINUX's.

## Fix round 2 (2026-12-01)

Merged the main line `670d3a83` first (a fast-forward).

- **P-113, the destination chooser's first highlight.** Tests through the
  real event path (`B6EditingFix2UITests.destinationChooserOpensOnTheCurrentDestination`
  for a macOS app, `…OfAnIOSApp` for an iOS app whose destinations arrive
  after the window opens, with Ycode's own rows listed): a mouse-down/up on
  the capsule through `NSWindow.sendEvent` opens the chooser on the checked
  current destination, never on Set Up Ycode Simulator…. Both pass on the
  merged line without a code change: beta 5's rule (`ChooserList` never
  gives a command the first highlight; hover waits for the pointer to move)
  holds there. The capture's highlight on Set Up Ycode Simulator… came from
  `c45cd3d9`; I could not reproduce it. `DestinationPopUpButton` takes the
  first mouse in tests only (`takesFirstMouseForTesting`).
- **B11, a gutter breakpoint pauses a run.** Test:
  `B6EditingFix2UITests.aGutterBreakpointPausesARun`. The window's hit test
  at a point in the gutter's number column on line 4 (inside `add`) names
  the ruler's content view inside the gutter; the gutter maps the point to
  line 4 and its click action sets the breakpoint there, not on line 1. No
  code change was needed on the merged line (bug 1's jump-bar fix is in
  it). The run part (the run pauses there, the toolbar's activity reads
  "Paused") is behind `YCODE_B11_RUN=1`: on this Mac the debugger launch
  probe timed out (120 s) in most tries this evening, so it could not be
  checked.
- **Clue to the silent exits.** Delivering a mouse-down to a view that runs
  its own tracking loop (`window.nextEvent`) with the mouse-up posted for
  it (the gutter) left the test process to exit silently (code 0, no
  report) at the next test, even though the loop took the mouse-up; the
  two debugger runs that ended silently came after such a click, so
  `session.debug` is not shown to be at fault. The test now takes the
  gutter's line and click action at the hit-tested point instead of
  running the loop. The ⌃⇧-click test sends no event to a queue.

## Fix round 3 (merged `20e8083a`, a fast-forward)

- **↓ then ↑ with several insertion points kept no goal column.** Each
  point now keeps its own x while vertical moves go on, as one caret keeps
  its goal column: on macOS `SourceTextView.insertionPointGoals` (kept
  while the ranges are the ones the last ↑/↓ made), on Linux and in
  EditorKit `EditorBuffer.multipleGoals`. A point stopped at the
  document's start or end takes its new place as its x, so it does not
  land on its neighbour on the way back (spec §8: none collapse). The
  earlier tests moved between lines of the same length, where every column
  survives. Tests: `EditorMultipleSelectionTests.upAndDownKeepEachPointsColumn`
  (through an empty line and back, then →↓) and
  `B6EditingUITests.upAndDownThroughTheWindowKeepEachPointsColumn` (arrow
  key events through `NSWindow.sendEvent`).
- **The status bar read "Line: 1 Col: 1" with the caret on line 34.**
  Every editor (each pane and each tab) reported its selection changes to
  the window, and the window wrote each one to the status label. An editor
  that was not focused changed the label when its own text or selection
  changed: the other pane on the same file (mirrored edits), a file
  reloaded from disk, or a rename's edits in another tab. Its caret is
  often at the start, so the label read line 1. Now only the focused
  editor writes the label (`WorkspaceWindowController+CaretPosition.swift`),
  and a change of focus shows the newly focused editor's caret. The tests
  used one editor. Test:
  `B6EditingUITests.theStatusBarFollowsTheFocusedEditorOnly` (split editor
  on one file, ↓↓ and typing in one pane through `NSWindow.sendEvent`; the
  label follows that pane, then the other pane once it is focused).
- **The destination chooser tests failed in the whole B6 run.**
  Reproduced with `PopoversB5UITests|B5FixPopoversUITests|destinationChooserOpensOnTheCurrent`
  in a parallel run: the iOS test read "Get a Simulator Runtime…" as the
  highlight, in rows the same as its own. The helper that found "the
  shown chooser" searched every window of the app and took the first
  chooser. `B5FixPopoversUITests.destinationChooserOpensOnTheCheckedRow`
  leaves its chooser (same iPhone 17 destination) in a window, with its
  highlight moved to Get a Simulator Runtime… by its own hover check, so
  when that suite ran first the helper read the other suite's chooser. No
  wall-clock wait was involved and the product was not at fault. Now the
  click returns the chooser its mouse-down presented
  (`AnchoredPopover.shown`, read right after the mouse-down and before
  the run loop turns, so a chooser that another suite presents while the
  test pumps is not taken either).
