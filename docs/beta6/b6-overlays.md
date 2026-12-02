# Beta 6: B6-OVERLAYS (find bar, completion, Quick Help, rename, Open Quickly)

Workstream B6-OVERLAYS of 1.0.0-beta.6 (`docs/ROADMAP-1.0.md` §3): the
editor's overlays on both IDEs. Clean room: written from
`specs/ide/parity-inventory.md` (P-079, P-081, P-082, P-085, P-087, P-206),
`specs/ide/popovers.md` §4, §11, `specs/ide/source-editor.md` §Find bar,
`specs/ide/navigators.md` §Find navigator, `specs/ide/refactoring.md`,
`specs/ide/open-quickly.md`, Ycode's own code and public documentation.
Beta 5's popover component (`docs/beta5/b5-popovers.md`) is the base.

## Shared model (`YcodeIDECore`)

| File | What |
|---|---|
| `Editor/FindBarModel.swift` | `FindBarMetrics` (rows 32 + 28, the mode column 88, the slide curves), `FindBarMode`, `FindBarMatchStyle` (Contains, Matching Word, Starting With, Ending With ↔ `WorkspaceSearch.Options`), `FindBarPattern` (Insert Pattern's patterns), `FindBarCount` ("48 matches"), `FindBarControl` (Tab order, accessibility labels) |
| `Editor/CompletionListLayout.swift` | 247 wide, 22-pt rows, fills, kind tiles, the label's dimmed part, name order for an empty word, the detail pane's declaration and summary, accessibility labels |
| `Model/QuickHelpRelationships.swift` | the title with argument labels (`displayTitle`), Relationships ▸ Conforms To from the declaration and the defining file |
| `Model/OpenQuicklySDK.swift` | the SDK's module interfaces and headers as candidates (read once in the background), `OpenQuicklyResultRow` (alternates grouped) |
| `Session/RenameMode.swift` | `RenameMode` (scopes, counts, excerpts, preview, text edits, file renames), `RenameModeMetrics` |

## Per item

| P-id | macOS | Linux |
|---|---|---|
| P-079 | `FindBarView`: Find / Replace pop-up, the query field with its magnifier menu (Insert Pattern ▸, Regular Expression), "N matches", Aa, the match style pop-up, the ‹ › stepper, Done; Replace adds "With", the field, Replace and All. Return steps (Shift-Return back), Tab walks the bar (the bar's buttons, pop-ups and stepper take the keyboard whatever the system's keyboard navigation setting). The bar slides (`+FindBarSlide.swift`): in +111 → +295 ms ease-out, the replace row +76 → +259, out +60 → +260; the rows hang from its bottom edge, the text moves with it; hidden (out of the accessibility tree) at the end of the slide out; one frame with Reduce Motion | `EditorFindBarView` with the same controls and order; `EditorFindBarSlot` slides it on the same curves (SwiftUI timing curves after the curve's delay) and keeps it in the tree until it has slid away |
| P-081 | `CompletionPopupView`: 247 wide, #313030 (dark), 22-pt rows, the kind tiles (P cyan, M blue, ● grey for keywords such as `self`), the base name then the argument labels dimmed, #373636 selection, no type column; the detail pane under the rows (the syntax-coloured declaration, the summary up to three lines); a list for an empty word in name order | drawn by `drawCompletionList` (`CompletionListOverlay.swift`) from the same layout; `EditorCompletion` carries the kind and the documentation |
| P-082 | the title with argument labels ("scaled(by:)"); Relationships ▸ Conforms To (monospaced) for a type; a body taller than 560 pt scrolls under an overlay scroller | the same title and Relationships in `QuickHelpContent` |
| P-085 | Refactor ▸ Rename… opens `RenameModeView` over the editor area: a bar with the scope toggles All (n) / Code / File Names / Comments / Strings / Other with counts, Cancel and Rename, the new name on a row under it ("Rename “Circle” to"); the excerpts of every file with an included occurrence (one line of context), each shown with the new name on a tint. The occurrences: the server's (its rename to the same name, else its references), the name in comments and strings (the tokenizer), in other text files, and a file named after the symbol (renamed for a package only). Rename: the server renames the code; the textual ones change as text in the same edit per file | `RenameModeOverlay` over the focused editor with the same model; Refactor ▸ Rename… opens it (`beginRenameMode`), the editor's typing pauses while it is up |
| P-087 | `OpenQuicklyController` searches the SDK too (the SDK's module interfaces, one per module, and its headers; read once in the background, the search runs again when they are in), each with its module as the breadcrumb (without the project's mark); a file and the same-named symbol in it share one row with "1 Alternate" at its right | `ShellOpenQuicklyModel` and `OpenQuicklyRow` the same (Linux: the toolchain's interfaces and `/usr/include`) |
| P-206 | the completion list is an accessibility group with the dialog subrole, "Completions", one button per shown item (pressing one accepts it). History rows: not changed (see Candidates) | invisible stand-ins over the canvas-drawn rows: a modal container "Completions", one button per item |
| leftover | ⌥-click on a module (and the caret on it with the inspector on Quick Help) shows the module's help in the Quick Help inspector too (`InspectorAreaController.showQuickHelp(document:)`), with its Overview | `showModuleQuickHelp` sets the inspector's document; the inspector's refresh shows a module's help when the caret is on an import's module name; `QuickHelpContent` draws a module in both places |

## Values taken as best evidence (one constant each)

1. P-079: the slide-out curve (ease-in; only its times were recorded),
   the match style titles beyond "Contains" (the Find navigator's), the
   bar's internal layout (rows 32 + 28, controls 6 apart), "With" as a
   label in the mode pop-up's column, the count's text for 0 and 1 ("No
   matches", "1 match"), Insert Pattern's list (Ycode's own; inserting a
   pattern turns Regular Expression on).
2. P-081: the detail pane's type sizes (11 pt declaration and summary:
   `CompletionListLayout.detailDeclarationFontSize`, `detailSummaryFontSize`;
   still to observe), the light fills, the tiles' colours and the letters
   beyond P and M, eight rows.
3. P-082: the largest body before it scrolls (560 pt,
   `QuickHelpPopoverMetrics.maxBodyHeight`).
4. P-085: the mode's layout (`RenameModeMetrics`; still to observe), the
   scopes included at first (Code and File Names), one line of context.
5. P-087: which files count as the SDK, alternates as same-name pairs in
   one file, the SDK searched from two characters.

## Gaps

- P-087's Return timing (the reference's panel goes at +401 ms and the
  file opens at +1018) is not copied: Ycode opens in one frame.
- P-082 on Linux: Quick Help is placed with B6-OPENVIEWS' `PopoverFit`
  (merged from `b6-ov`): above the symbol, centred on it, kept 8 pt inside
  the window (the area runs from the window's top to the editor's bottom),
  and flipped below the symbol, or cut to the room, when there is no room
  above. The reference's popover never flips: it leaves the window, which a
  Linux window cannot draw outside, so flipping below is the nearest match.
  A body cut to the room has no scroller (the toolkit's `ScrollView` takes
  its largest height). The completion list keeps its own placement (under
  the word, above the line when there is no room below, inside the editor).
- P-085: the in-place editing in the excerpts themselves was not observed;
  the name is typed in the bar.
- Linux single click on a completion row still accepts it (B6-EDITING's
  `SourceEditorController.swift`; see the report's lines for others).

## Tests

- `YcodeIDECoreTests/B6OverlaysTests` (8): the find bar's controls, count,
  Tab order and curves; Insert Pattern; the completion list's look, order,
  declaration and summary; Quick Help's title and Relationships; SDK
  declarations, alternates, the prefilter; the rename mode's scopes,
  excerpts, preview and edits.
- `YcodeIDEShellTests/B6OverlaysShellTests` (6): the Linux find bar count,
  completions' kind and documentation, module help in the inspector (and
  following the caret), Open Quickly's SDK rows and alternates, the rename
  mode's apply and cancel.
- `YcodeUITests/B6OverlaysUITests` (6, offscreen guard): the find bar's
  controls, Tab loop and stepped slide; the completion list's width, order,
  detail pane and accessibility buttons; the History table rows; Quick
  Help's Relationships, scroller and module inspector; Open Quickly's SDK
  rows and "1 Alternate"; the rename mode over the editor area.
- Updated: `FindBarTests`, `ShellEditingTests` ("N matches"),
  `LanguageUITests` (22-pt rows, the detail pane),
  `CouncilR9ToolbarShellTests` (a symbol named as its file is its row's
  alternate).
- Linux walk `YCODE_IDE_OVERLAYS6=<prefix>` (`ShellDriver+Overlays6.swift`).

## For the merge

- Quick Help's title with argument labels is `QuickHelpDocument.displayTitle`
  (`QuickHelpRelationships.title`, built from the hover's declaration).
  B6-TABS added `SymbolScanner.Symbol.displayName`
  (`YcodeIDECore/Model/SymbolSignatures.swift`) for the same thing; at the
  merge `displayTitle` should use it so both read one rule.
- The Linux walk (`YCODE_IDE_OVERLAYS6`) runs through Xwayland: `DISPLAY=:0`
  and the session's Xwayland authority file (`XAUTHORITY`) (the shared
  libSDL3 has only the x11 driver).

## Fix round 1 (2026-12-01)

| Bug | Cause | Fix | Test |
|---|---|---|---|
| 2: ⌥⌘F did nothing, Find and Replace… disabled | after ⌘F the query field has the keyboard; the window's shared field editor is an `NSTextView`, which answers `performFindPanelAction:` itself and disables it, so the item never reached the editor | the bar's fields have their own field editor (`FindBarFieldEditor`, through `FindBarSearchField`/`FindBarTextField` cells) that hands the Find menu's items to the editor's bar | `B6OverlaysFixUITests.optionCommandFOpensTheReplaceBar` (fails with the fix off) |
| 4: Rename… on a method: every count 0 | sourcekit-lsp's prepareRename placeholder for a function is its compound name ("greet(times:)"), which was taken as the name: no word occurrences, and the server's edits were matched to texts by unresolved paths | the base name comes from the text the range covers, the compound name goes to the server (and keeps its labels on Rename); edits are matched by resolved paths and only ranges that spell the base name count; references, then the file's own code occurrences, when the server has nothing yet | `B6OverlaysRenameFixUITests.renameModeCountsAMethodsCalls` (real sourcekit-lsp), `B6OverlaysTests.renameModeFindsAFunctionsOccurrences` |
| 8: completion list cut off at the window's bottom | the list always opened under the line | `CompletionListLayout.place`: under the line when it fits, else above it, else the larger side, held inside the editor (both IDEs) | `B6OverlaysFixUITests.completionListStaysInsideTheEditorNearTheBottom` (fails with the fix off), `B6OverlaysTests.completionListStaysInsideTheArea` |
| 7: two wrong errors once | not reproduced; see the report | — | — |

Quick Help's title now uses B6-TABS's `SymbolScanner.Symbol.displayName` rule.

The UI tests send menu actions to the target AppKit picks from the window's
first responder: a test window cannot be key (the offscreen guard keeps the
app inactive), so `NSApp.sendEvent` delivers no key equivalent to it.

## Fitted to `editor-depth-observed.md`

- §9 find bar: magnifier, Find ▾, the field with the count inside at its
  right, +, Aa, Contains ▾, ‹ ›, Done; styles Contains, Matches Word, Starts
  With, Ends With, then Regular Expression in the same pop-up; "0 matches";
  Replace row: pencil, With, "Text", Replace and All at the right; the slide
  in +134 → +244 ms.
- §6 completion: nine rows, list #262626, detail pane #2C2C2C, the observed
  tile table, the pane only for an item with a doc comment.
- §11 Quick Help: a body over 501 pt scrolls; Note boxes a grey border,
  Important yellow.
- §12 Open Quickly: framework headers too ("NSString.h" under SDK ›
  Frameworks › Foundation).
- §5 rename: every scope with occurrences starts included under All; each
  file header has a checkbox (leaves the file out) and a disclosure triangle.

Left: rename in an editor tab (B6-TABS' tabs) with "Rename › No Selection" in
the jump bar, and editing the name in place in the excerpt (the name is
still typed in its row); an initializer call's parameter list (§6); Quick
Help's 13-pt content insets (16 kept, council round 12); Open Quickly's
≈ 820–920 ms Return.

## Fix round 2 (2026-12-01)

| Item | Done | Test | Left |
|---|---|---|---|
| P-070 regression | A build disproves the live issues of the files it compiled (and, when it succeeded, live errors of unedited files) until the file is edited (`WorkspaceSession.isSupersededByBuild`): the language server's "Cannot find 'Counter' in scope", diagnosed before it had the target's settings, no longer survives a build that compiled `ContentView.swift`. Both IDEs (the session is shared) | `B6OverlaysShellTests.aBuildDisprovesLiveIssuesOfTheFilesItCompiled` | not reproduced on the council's project here |
| Rename in place (§5) | The name is typed in place in the active occurrence's line (outlined in blue, selected); the other occurrences follow in the accent colour; no name row; the mode's jump bar reads "Rename › No Selection"; Escape and Cancel leave | `B6OverlaysTests.renameModeTypesTheNameInPlace`, `B6OverlaysFix2UITests.renameModeTypesTheNameInPlace` | its own editor tab with the pencil glyph (B6-TABS' tab model has no such tab yet; the mode covers the focused editor area) |
| Open Quickly (§12) | An exact file or type name ranks first (the project's first); an SDK header for an exact class name opens at its `@interface` line; Return opens at once | `B6OverlaysTests.openQuicklyRanksExactNamesFirst` | the jump bar's "SDK › Frameworks › Foundation › NSString.h" path (B6-TABS' jump bar) |
| `Type(` (§6) | Typing "(" after a type's name asks for completions and shows only the initializer's parameter lists, both IDEs | `B6OverlaysTests.typeCallShowsParameterLists` | — |
| Quick Help (§11) | 446 wide, 13-pt insets, at most 501 tall then scrolling; kept inside the editor's text area: above the symbol when it fits, else below, its height cut to the room (macOS); Linux places it in the editor area | `B6OverlaysFix2UITests.quickHelpStaysInsideTheEditorArea` | — |

## Fix round 3 (2026-12-01)

| Item | Why the test missed it | Fix | Test |
|---|---|---|---|
| `Type(` shows no parameter list | the test fed the list; in the app the "(" key is paired by the typing rules, so the edit is "()" and the trigger runs before the caret is put back between them (the line then ends in "()") | the trigger accepts the paired "()" and looks at the line once the caret has settled (macOS); Linux accepts "(" or "()" | `B6OverlaysFix2UITests.typingAnOpeningParenthesisAfterATypeShowsItsParameterLists` (the "(" key through `NSWindow.sendEvent`), `B6OverlaysShellTests.anOpeningParenthesisAfterATypeAsks` |
| Rename's field ≈ 400 pt | the test checked the field's place, not its width; the line's stack view stretched it | the field is the name's width plus 8 pt, growing as it is typed (both IDEs) | `B6OverlaysFix2UITests.renameModeTypesTheNameInPlace` (width checks) |
