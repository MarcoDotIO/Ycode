# Beta 6: B6-LINUX (Linux navigators, File inspector, menu coverage)

Workstream B6-LINUX of 1.0.0-beta.6 (`docs/ROADMAP-1.0.md`): the Linux IDE's
Bookmark navigator at ⌘3 (P-050, owner decision 13), its Find navigator
(P-053), a File inspector whose controls act (P-095) and the menu commands the
macOS IDE enables with a Swift file focused (P-213). Clean room: written from
`specs/ide/parity-inventory.md`, `specs/ide/navigators.md`, the macOS IDE's own
code and public documentation.

## Per item

| P-id | Change | macOS | Linux |
|---|---|---|---|
| P-050 | ⌘3 is the Bookmark navigator on both IDEs (decision 13). The Linux Symbol navigator (`SymbolNavigatorModel`, `SymbolNavigatorView`) is removed; symbol search stays in Open Quickly | unchanged (already Bookmarks) | `ShellNavigator.bookmarks` (title, glyph and tooltip from the core's tables, as macOS), `ShellBookmarksModel` over the shared `BookmarkStore` (the same `ycode-bookmarks.json`, so both IDEs list the same bookmarks), `BookmarkNavigatorView.swift`: rows by file then "label — line N", a done bookmark's check at the row's end, the row menu's Mark as Done / Mark as Not Done, Show Only Incomplete Items, the "…" menu (Bookmark File, Bookmark Line), the empty state "No Bookmarks" |
| P-050 | Edit ▸ Add Line Bookmark (⌃⌘'), Add File Bookmark (⌃⇧⌘'), Navigate ▸ Jump to Next / Previous Bookmark (In Workspace) | unchanged | performed and enabled as macOS (`ShellBookmarks.swift`, reached through `ShellMenuCoverage`); the dialog variants are ⌥ alternates, which the toolkit does not list yet (L-048) |
| P-053 | Find navigator header: Mode › Kind › Match pull-downs (path components), "Aa" (Case Sensitive) | unchanged | `FindNavigator` in `NavigatorArea.swift`, model `WorkspaceShellModel+FindNavigator.swift` over the shared `FindNavigatorModel`; the field's placeholder is the kind; Asset References listed disabled; Symbols lists Definitions / References; an option change runs the last search again |
| P-053 | Recent searches | unchanged | the field's magnifier is a pull-down: Recent Searches, the last 10 (newest first), Clear Recent Searches |
| P-053 | Scope pop-up | unchanged; its entries now also come from the shared `FindScopeMenu` on Linux | "In Workspace": Workspace, its dependencies (disabled), Current Find Results, Containing Groups of the selected or open file, Open Files, the saved custom scopes, Custom Scopes… (a sheet, `FindScopeEditorSheet.swift`, the macOS editor's behaviour: `FindScopeDraft`) |
| P-053 | Results | unchanged | the match bold on a pale yellow ground (35 %); Find Next / Previous in Workspace select the row and open the match |
| P-053 | Replace mode | unchanged | the "With" row, Replace and Replace All; a checkbox in place of each row's icon (a file's mixed when some matches are checked); a checked match struck out on pale red with the replacement in bold on pale green, an unchecked one dimmed; Replace All / Replace (the selected row) through the shared `ReplacePlan`; open files change in their editor (one undo step each), others on disk; `undoFindReplace` restores every file; the count line says "Replaced N occurrences in M files" |
| P-053 | Semantic kinds | unchanged | Symbols, Call Hierarchy and the type kinds through the shared `SemanticFind` and the workspace's language server; "No language server" without one |
| P-095 | File inspector controls | unchanged | Name ▸ Return renames the file (the project navigator's rename: reference and file); the pop-ups open (Type and Location list their one item, as macOS; Text Encoding and Line Endings show the choice; Indent Using sets the preference); Full Path's arrow and the folder button show the file in the file manager; the widths step 1–16 |
| P-095 | Target Membership | unchanged | the box lists the targets that hold the file (the macOS box); a click selects a row for "−"; "+" lists the other targets ("No Other Targets" when none); the pencil is drawn disabled as on macOS; changes are written to the project (`setTargetMembership`) |
| P-095 | Long keys | unchanged | keys tighten to the 72-point column (`keyMinimumScale` 0.85) instead of running past it (L-133) |
| P-095 | Source Control inspector | unchanged | while the commit editor or a history is shown, a fourth "Source Control" tab holds it (as macOS installs its extra inspector) instead of replacing the File tab's contents (L-128) |


## P-213: menu coverage

Measured with `ParityMenuCompareTests` (`YCODE_PARITY_MENU_DIR`), the macOS
and Linux menu bars for the same package with a Swift file focused: at the
start of beta 6, **142** items the macOS IDE enables were disabled on Linux
(beta 4 and 5 had closed 30 of the 172). The Linux IDE now performs the
items below through `ShellMenuCoverage.swift` (`ShellAppModel.menuCoverageState`
/ `performMenuCoverage`, asked by `ShellMenuModel` after the `ShellCommand`s),
calling the code the macOS IDE calls (`TextCommands`, `SwiftFormatTool`,
`IDEToolActions`, `FindScope`, the session's breakpoints).

### Now working on Linux (47 + 5 bookmark items + 7 folding items)

Lines added for other workstreams: Window ▸ Downloads opens Settings ▸
Components (B6-TABS, P-034, L-011, in `ShellMenus.perform`); Editor ▸ Code
Folding (B6-TEXT, P-060).

| Menu | Items |
|---|---|
| Edit | Add Line / File Bookmark (P-050); Copy ▸ Copy File and Line, Copy Symbol Name, Copy Qualified Symbol Name; Paste ▸ Paste, Paste and Preserve Formatting (the clipboard through `MenuCoverage.readClipboard`, set by `ShellMenus`); Duplicate; Format ▸ Transformations ▸ Make Upper Case, Make Lower Case, Capitalize (the selection, else the word at the caret) |
| Editor (since the f9783c7a merge, Structure ▸ Re-Indent, Reformat To Width, Format to Multiple Lines, Add Documentation, Selection ▸ Balance Delimiters, Font Size and Edit ▸ Duplicate are B6-EDITING's `+EditingCommands.swift`; this layer dropped its copies) | Code Folding ▸ Fold, Unfold, Unfold All, Fold / Unfold Methods & Functions, Fold / Unfold Comment Blocks (B6-TEXT's folding, P-060: a `ShellCommand` per `EditorFoldingCommands.selectors`, enabled by `canFold`, performed by `performFolding`; merged from the main line at a779a44f); Structure ▸ Re-Indent, Format to Multiple Lines, Reformat To Width, Add Documentation, Format File / Format Selection with ‘swift-format’ (off the main thread; "swift-format is not available" when missing); Selection ▸ Balance Delimiters; Font Size ▸ Increase, Decrease, Reset (the shared `sourceFontSize`) |
| Find | Find and Replace in Workspace… (Replace mode, the selection as query); Find in Selected File… / Groups… (the Find navigator scoped to the selection); Find Next / Previous enabled with a source file, as macOS (with no query yet they show the find bar) |
| File | New ▸ New File from Clipboard (title and state from the clipboard); Show in Files (the macOS Show in Finder); Open with External Editor; Packages ▸ Resolve Package Versions (`swift package resolve`, output in the console) |
| Navigate | Jump to Next / Previous Bookmark (In Workspace) (P-050); Jump to Selection; Open in Next Editor Pane (a second pane when there is one) |
| Product | Build For ▸ Running, Testing, Profiling; Perform Action ▸ Run Without Building; Copy Build Folder Path; Show Build Folder in Files; Delete Derived Data… (asks, as macOS: "Delete the derived data of “…”?"); Scheme ▸ Choose Scheme, Select Next / Previous Scheme; Destination ▸ Choose Destination, Show All Run Destinations (the beta 5 popovers) |
| View | Inspectors ▸ History; Navigators ▸ Filter in Navigator (the bottom bar's field takes the keyboard) |
| Help | Search Documentation for Selected Text |
| Debug | Breakpoints ▸ Create Column Breakpoint, Create Test Failure Breakpoint (when the scheme's tests give a failure filter); Console ▸ Reload Console (the Linux console is live: it shows the console) |

### Enabled in the app, not in the model-only comparison

- File ▸ Export… and Save As Workspace…: enabled once the workspace window
  installs its save dialogs (`ShellFileCommands.dialogsInstalled`), which a
  model-only test has not done.
- Paste items and New File from Clipboard: need the clipboard hook the app sets.
- Integrate ▸ Stage / Discard Changes in Selected Files: follow the focused
  file's status (`SourceControlShellModel.openPath`) in a git repository.
- Help ▸ Show Quick Help for Selected Item, and the other language commands:
  enabled with a language server, as Jump to Definition (the comparison runs
  without one).
- Editor ▸ Show Coding Tools ▸ Generate a Preview: enabled when the coding
  assistant has a usable backend and the file holds a view.

### Fix round (2026-12-01): OpenViews round 2 and owner decision 17

The main line at ba70634b (OpenViews round 2) fast-forwarded this branch.

| Item | Linux |
|---|---|
| View ▸ Enter / Exit Full Screen | `windowControls.toggleFullScreen()`; the title follows `isFullScreen` ("Exit Full Screen" while full screen) |
| Window ▸ Minimize, Zoom, Bring All to Front | `windowControls.minimize()`, `zoom()`, `bringToFront()` (the menu's window) |
| Edit ▸ Format ▸ Show Fonts (⌃⇧⌘T, the macOS key equivalent), Show Colors (no key, as macOS) | open OpenViews' `FontPanelWindow` / `ColorPanelWindow` (scenes in `YcodeIDEApp`); the Linux source editor is the font panel's target (`SourceEditorController+FontPanel.swift`): the panel shows the editor's face and size, a size chosen there becomes the editor font size (`Preferences.sourceFontSize`, as Editor ▸ Font Size); the editor keeps the system monospaced face |
| Ycode ▸ Show All | `ApplicationWindows.showAll()`: this app's minimised windows come back |
| Ycode ▸ Hide Others | disabled (see the table below) |
| Edit ▸ Undo / Redo titles | from the toolkit: after typing, the Edit menu reads "Undo Typing" (the walk's edit-menu shot) |
| Settings window | `.windowStyle(.hiddenTitleBar)` as macOS (P-034); opens at `SettingsSizeMemory.openingSize` (else `SettingsLayout.windowSize`) through `defaultSize` |

**Recount** (`ParityMenuCompareTests`, a Swift file focused, after the
fix round and the wave 1 merges): **79** of the 142 items are still
disabled on Linux (63 now enabled: this workstream's, plus the other wave 1
workstreams' tabs, selection and editing commands). Of the 79, these are
enabled in the app but not in the model-only comparison, which has no editor
view, save dialogs, clipboard, selection, git status or language server:
Code Folding (7), Show Completions, Font Size ▸ Reset (with a size set),
Split Selection By Lines (with a selection), Export…, Save As Workspace…,
Stage / Discard Selected, Show Quick Help, Generate a Preview. The rest
wait as listed below.

### Waiting for another workstream's feature

| Items | Waits for |
|---|---|
| Editor ▸ Minimap (its check and toggle) | B6-TEXT, P-056 (the Linux minimap is always drawn) |
| Editor ▸ Show All Issues | B6-TEXT, P-072 (issue annotations) |
| Navigate ▸ Jump to Next / Previous Change | B6-TEXT, P-072 (change bars on Linux) |
| Editor ▸ Edit All in Scope; Selection ▸ Select All Symbols, Split Selection By Lines, Select Column Up / Down; Find ▸ Find and Select Next / Previous, Select Next / Previous Occurrence | B6-EDITING, P-061 (several selections in the Linux editor) |
| Navigate ▸ Jump to Next / Previous Placeholder; Editor ▸ Show Predictive Completion | B6-EDITING, P-077 (placeholders, prediction) |
| Editor ▸ Show Completions | B6-EDITING / B6-OVERLAYS (`EditorCompletions.swift`, P-081: no menu entry point to open the list yet) |
| File ▸ New ▸ Tab, Window Tab; Duplicate Editor Tab; Open in New Tab; Navigate ▸ Open using Tab; View ▸ Show Editor Tab Bar, Pin Editor Tab, Show Window Tab Bar | B6-TABS, P-032 / P-063 (editor and window tabs on Linux) |
| View ▸ Editor ▸ Show Document Items, Group Files, Related Items, Top Level Items | B6-TABS, P-074 / P-076 (jump-bar menus) |
| Edit ▸ Format ▸ Spelling and Grammar (4 items) | B6-OPENVIEWS (a spell checker for text views; toolkit request) |
| Editor ▸ Assistant, Code Review, Inline / Side By Side Comparison | P-067 (beta 7: the assistant editor and Code Review on Linux) |
| Editor ▸ Authors, Show Last Change for Line | P-073 (beta 7: Authors) |
| Product ▸ Scheme ▸ Edit Scheme…, Manage Schemes… | P-114 / P-116 (beta 7: the scheme editor) |
| Product ▸ Analyze, Profile, Perform Action ▸ Profile Without Building; Debug ▸ Attach to Process…, Debug Executable…, Debug Workflow ▸ Synchronize Insertion Point | P-130 (beta 7: Linux debug gaps, Gauge) |
| View ▸ Show Library | P-088 (beta 9: the Library) |
| File ▸ Add Package Dependencies… | no beta 6 workstream: the package sheet on Linux (candidate) |
| Product ▸ Build Documentation; Perform Action ▸ Compile / Assemble “file” | no beta 6 workstream: DocC and single-file compiles in the Linux build engine (candidates) |
| Navigate ▸ Move Focus to Next Area; View ▸ Hide Toolbar | no beta 6 workstream: a focus-area model and a hideable toolbar in `WorkspaceView` (candidates) |
| File ▸ Open in New Window | one workspace window on Linux (L-225; candidate) |
| Debug ▸ Breakpoints ▸ Delete All Breakpoints with no breakpoints | candidate: macOS enables it and asks ("Are you sure you want to delete all breakpoints?"); the Linux debug model (`ShellDebugModel`, not this workstream's) deletes without asking, so it stays disabled until there is a breakpoint |
| File ▸ Page Setup…, Print… | B6-OPENVIEWS (printing; toolkit request) or an owner decision to leave printing out on Linux |
| Ycode ▸ Hide Others | stays disabled (owner decision 17): neither OpenViews back end can hide other applications' windows (Wayland gives a client no access to them; SDL on X11 has no call for it), `ApplicationWindows.canHideOthers` is false |
| Ycode ▸ Open Developer Tool ▸ Compare Files… | P-067 (beta 7: a comparison editor; Ycode-only item, P-020) |

## Tests

- Linux model: `B6LinuxShellTests` (`YcodeIDEShellTests`): the Bookmark navigator
  at ⌘3 and its empty state; bookmarks from the menu bar, rows, Mark as Done,
  Incomplete Items, jumps, persistence; the Find navigator's kinds, matches,
  case, scopes and recents; Replace with checkboxes, Replace All and undo; the
  File inspector's rename, reveal, widths, pop-ups and Target Membership "+" / "−";
  the P-213 commands (copy, duplicate, transformations, re-indent, paste, font
  size, Find and Replace in Workspace, Find in Selected File, History, Filter in
  Navigator, Show in Files, Open in Next Editor Pane, New File from Clipboard);
  `writeMenuRows` (`YCODE_B6_MENU_ROWS=<file>`) writes the Linux rows for the
  table above.
- macOS: `B6LinuxParityUITests` (`YcodeUITests`, offscreen guard on): the same
  bookmarks list the same rows on both IDEs; the scope menu's items match; the
  File inspector's sections match.
- Linux walk: `YCODE_IDE_B6LINUX=<prefix>` (`ShellDriver+B6Linux.swift`):
  bookmarks-empty, bookmarks, bookmarks-menu, bookmarks-more, find-results,
  find-kind, find-scope, find-recents, find-replace, find-replaced, inspector,
  inspector-member, inspector-renamed. On the x86 it runs on the desktop's
  X server (`DISPLAY=:0`, `XAUTHORITY` the session's Xwayland file,
  `OV_PLATFORM=sdl`): the headless back end's virtual clock does not advance
  while nothing is due, so a walk's `.task` never starts there (a candidate
  for B6-OPENVIEWS).

### Runs

- Mac, focused: `B6LinuxParityUITests`, `ParityMenuCompareTests`,
  `B6LinuxShellTests` and the shell suites the change touches (82 tests) pass.
- x86, focused: `B6LinuxShellTests` (7) and `ShellMenusB5Tests` pass.
- x86, full (`swift test`, every product): all pass but
  `DeviceHubShellTests.aFailedStartSaysWhy`, a load timeout (56 s in the full
  run) that passes alone; `ShellMenusB5Tests` failed on the first full run
  and was fixed (Find Next's state now comes from the command itself).

- Mac, full `YcodeUITests` (before the main-line merge, under the lock): 982
  tests; 3 failures, each passing alone (`CouncilRound8MotionTests`
  slide frames, `DebugSessionEndToEndTests.sessionDrivesTheWindow` time
  limit, `B5NewProjectUITests.welcomeOpenClosesWelcomeFirst`, a known flake).
- Fix round: `B6LinuxShellTests.windowItemsPanelsAndShowAll` (the items
  enabled, Hide Others disabled, Show Fonts ⌃⇧⌘T and New Tab ⌘T, the
  full-screen titles); the walk shoots the Edit menu after typing ("Undo
  Typing") and both panels (`b6linux-edit-menu.png`, `b6linux-font-panel.png`,
  `b6linux-color-panel.png`); focused and B6 suites pass on the x86 (137) and
  the Mac (175).
- After merging the main line (f9783c7a, merge d103ae27): fresh builds on both
  machines; `B6|FoldingTests|EditorTabModelTests|FindBarTests|ToolbarFitPadTests|EditorMultipleSelectionTests|ShellEditingTests`
  and the shell menu suites pass on the x86 (133 tests) and on the Mac (174,
  with `ParityMenuCompareTests` and `B6LinuxParityUITests`); the walk draws ⌘3
  Bookmarks, the Find navigator and the File inspector.

## Fix round 2 (2026-12-01)

The main line at 670d3a83 fast-forwarded this branch.

| Item | Done | Test | Left |
|---|---|---|---|
| Editor ▸ Syntax Coloring | the 13 items set `EditorBuffer.setColoringLanguage(_:)` (Default for File Type: nil); the check is on the override, Default for File Type while there is none, as macOS | `B6LinuxShellTests.syntaxColoringItems` | — |
| Toolbar title in `ParityMenuCompareTests` | not a leak of toolbar visibility: in a run with other suites the window's toolbar is shown, the window answers the validation, and AppKit still leaves the title "Show Toolbar". The comparison no longer compares that AppKit-owned title (as Show / Hide Spelling and Grammar) | the comparison in the B6 set | which suite changes AppKit's retitling is not found |
| Linux View ▸ Hide / Show Toolbar | not wired: the Linux toolbar is the window's title band (no system title bar; the window buttons are drawn in it), so hiding it needs a title band for the buttons and the four toolbar bands (`WorkspaceView`, `NavigatorToolbar`, `CenterToolbar`, `InspectorToolbar`) to collapse; more than this round's smallest part | — | the design and the bands (candidate) |
| `IDEProcess.isTestProcess` | names SwiftPM's Linux `…-test-runner` processes (`isTestProcess(named:environment:)`); B6-TABS' local `isTestRunner` removed | `B6LinuxShellTests.linuxTestRunnersAreTestProcesses`; the whole `YcodeIDEShellTests` product passes on the x86 with it (321) | — |

## Notes for later

- macOS renames from the File inspector's Name only in a package
  (`renameFromInspector`); the Linux inspector renames through the project
  navigator's rename, so a project's file renames too. Candidate: the same
  on macOS.
- The macOS folder button after Location opens an Open panel whose answer
  nothing uses (`onChooseLocation` is not set); on Linux the button shows the
  file in the file manager. Candidate: define Choose Location on both.
- OpenViews' text has no per-run background, so a Find row is three texts
  side by side (the line before the match gives way first) instead of one
  wrapping text; requested from B6-OPENVIEWS (`Text` runs with a background).
- OpenViews has no `pencil` symbol; `PencilGlyph` draws Target Membership's
  edit button until it does (requested from B6-OPENVIEWS).
