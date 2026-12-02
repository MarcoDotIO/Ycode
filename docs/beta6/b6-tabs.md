# Beta 6: B6-TABS (editor and window tabs, the jump bar's menus, edited state)

Workstream B6-TABS of 1.0.0-beta.6 (`docs/ROADMAP-1.0.md` §3): P-032, P-034,
P-063, P-069, P-074, P-075 and P-076, on both IDEs. Clean room: written from
the rows of `specs/ide/parity-inventory.md`, `specs/ui/control-states.md` §5
and §8, `specs/ide/editor-area.md`, `specs/ide/reference-ui-2.md` §8,
`specs/ide/reference-ui-5.md` §6.1, `specs/ide/reference-ui-6.md` §1.3,
`specs/ide/navigators.md`, Ycode's own code and public documentation.

## Toolkit requests (B6-OPENVIEWS)

**Status (b6-ov merged into b6-tabs, as the orchestrator allowed):** requests
1 and 2 landed as `DocumentTabBar` (a `tabList` of `tab`s) and draggable
`HSplitView` / `VSplitView` dividers with `.splitDividerColor(_:)`; the Linux
IDE uses both (`EditorTabs.swift`, `EditorPanes.swift`). Request 3 was not
needed. Requests 4–8 below are open.

The Linux editor tabs are drawn with what OpenViews has today (stacks,
shapes, `onHover`, `onTapGesture`, `DragGesture`, `Menu`). Three toolkit
changes would close what is left; until they land the Linux IDE keeps the
interim drawn here, and every value both IDEs share sits in
`YcodeIDECore/Editor/EditorTabBar.swift`.

1. **Accessibility roles for a drawn tab bar (P-032, A-S-076).** The
   reference's tab bar is an accessibility tab group of tabs. OpenViews has
   `AccessibilityRole.tabList` and `.tab`, but only `package`. Wanted: a
   public modifier, for example
   `func accessibilityRole(_ role: AccessibilityPublicRole) -> some View`
   with at least `.tabGroup` (maps to `tabList`) and `.tab` (maps to `tab`,
   with `.isSelected` from `accessibilityAddTraits`). The Linux tab bar sets
   `.tabGroup` on its track and `.tab` on each capsule once it exists.
2. **Draggable split dividers (L-147).** `HSplitView` / `VSplitView` (or a
   new `SplitPanes`) whose 1-point dividers can be dragged: a hit area of
   about 3 points each side of the line, the horizontal or vertical resize
   cursor over it, live resizing while dragged, and a binding to the
   shares:
   `SplitPanes(axis: .horizontal, fractions: Binding<[Double]>, minimumLength: 80, dividerColor: Color) { … }`.
   The editor panes (`EditorPanesView`) keep equal shares until then.
3. **An animated width for a closing tab (P-063): no longer needed.** The
   Linux strip draws the collapse and the capsule's move from its own frame
   clock (`.task(id:)` ticking every 1/120 s over `EditorTabMotion`'s curves),
   as the macOS bar does. On the x86 release build the first tab widened
   274.7 → 359.5 → 405.0 → 413 pt at +169, +188, +273 and +450 ms after ⌘W
   (ease-out; the debug build draws too few frames to show it).

## The shared model (`YcodeIDECore`)

- `Editor/EditorTabBar.swift`: `EditorTabBarStyle` (the bar's geometry and
  fills), `EditorTabMotion` (the close collapse and the selection's move),
  `EditorTabDescriptor` (a tab's title and glyph: the file's name, "Start
  Page", "New Tab"), `EditorTabToolTip` (the rich tooltip's two lines),
  `EditorTabHoverControls` and `EditorTabPinGlyph` (Ycode's drawn pin, the
  same on both IDEs: OpenViews has no pin artwork).
- `Editor/StartPage.swift`: `StartPageMetrics`.
- `Editor/JumpBarMenus.swift`: `JumpBarMenuItem` (rows both toolkits draw),
  `JumpBarSegmentMenus` (each path segment's menu, the symbol outline with
  MARK sections), `SourceMark`, `SymbolTile`, `RelatedItemsMenu`.
- `Model/SymbolSignatures.swift` and `SymbolScanner.Symbol.labels` /
  `displayName`: Swift argument labels.
- `Editor/EditedState.swift`: the " — Edited" title.

## Per item

| Item | macOS | Linux |
|---|---|---|
| P-063 editor tabs | `EditorTabBarView`: 24-pt capsule tabs in a recessed track inset 8.5 (dark track #3F3F3F, selected #5D5D5D; unselected tabs show the track), sharing its width; the navigator's file glyph and the name; the selected tab shows its × (left end) and pin (right end); another tab shows them while hovered, in one frame, no bezel; a pinned tab always shows its pin; the × keeps beta 5's `TabCloseButton` bezel and fade; after 1.1 s a rich tooltip (bold name, the Ycode mark and the group path) drawn in the window; ⌘W collapses the closed tab +70 → +320 ms ease-out; a new selection moves the capsule in 5 frames; Reduce Motion: no motion. The bar is an accessibility tab group of radio-button tabs (`AXTabButton`). | `EditorTabStrip` (`ycode-ide/EditorTabs.swift`): OpenViews' `DocumentTabBar` set to the shared values (`EditorTabStrip.style`: heights, fills, labels, × size, 250-ms collapse, 5-frame move at 120 Hz, 1.1-s bold-title tooltip) inside the same recessed capsule track; the toolkit draws the × bezel and its own pin. Tabs are a new model (`WorkspaceShellModel+EditorTabs.swift`): each tab keeps its panes; ⌘T, ⌘W (closes the tab while two or more are open), ⌘{ ⌘}, Duplicate Editor Tab, Open in New Tab, Show Editor Tab Bar, Pin Editor Tab (menu actions in `ShellAppModel+EditorTabs.swift`); a navigator click on a pinned tab opens a new tab, as macOS (`EditorTabPolicy`). The tooltip is the toolkit's bold title over the group path (`DocumentTabItem.helpTitle` / `helpDetail`). The editor panes are now `HSplitView` / `VSplitView` with draggable 1-pt dividers (L-147). |
| P-032 ⌘T and the Start Page | ⌘T's tabs read "New Tab" and "Start Page"; the Start Page is one Open Quickly field 702 × 47 (narrower in a narrow editor), Open Quickly's look (no bezel, ring or clear button, a 21-pt magnifier, 22-pt type), focused; "Recent Files" and its list only when there are recent files. | The same Start Page (`StartPageView`): field, look, focus; recent files (the files opened, newest first) or the matches for what is typed (`FuzzyMatch`, as Open Quickly); Return or a click opens. |
| P-069 edited state | "<workspace> — <file> — Edited" while the focused file has unsaved changes (updated when the state flips, not per keystroke); after a save the title loses it and the file's status is read again, so the "M" badge appears once written. | The title already read so; the Linux-only marks are gone: no dot on edited navigator rows, no dot after the file in the jump bar (L-123). Saving already refreshed the status. |
| P-074 segments are menus | A mouse-down on a component (icon or title) dims it (the pressed tint, `pressedInkDarkening`, OPEN) and opens its menu under it in one frame: the project lists its contents (groups and Products as sub-menus), a group or file its siblings with the current one checked. The symbol component lists the outline with MARK sections, indents and tiles. AppKit's menus type-select (`typeToFilter`, OPEN). | Each path title is a `Menu` with the same rows (`JumpBarMenuRows`); the symbol segment is `JumpBarSymbolMenu` (replaces the Linux-only Document Items list). |
| P-075 names and tiles | "insert(_:)", "totalArea(of:)", "init(x:y:)" with a kind tile before the name (M method or initializer, P property, F function; the other letters and all tints are Ycode's, OPEN) in the jump bar and its menu. | The same (`SymbolTileView`, `caretSymbolTitle`); unfocused panes keep the labelled name. |
| P-076 Related Items | The grid button and ⌃1 open Related Items at the jump bar's left end: Recent Files › (the files, Clear Menu, Number of Recent Files › 5–50, OPEN), Locally Modified Files › (status M, A, R, C), Counterparts (a sub-menu when the file has some, else disabled), Preprocess, Assembly, Generated Interface ›, Documentation Preview, Disassembly (disabled: Ycode has none of these views). ⌃1 is always enabled. | The grid button opens the same menu (`RelatedItemsButton`); Clear Menu drops the files opened so far from it. ⌃1 on Linux: see the gaps. |
| P-034 Linux window | — | Settings' window title follows its pane (`ShellSettingsModel.windowTitle`, L-007). A scheme remembers its destination in the user data, as macOS (`WorkspaceShellModel+WindowBehaviour.swift`, L-020). |

## Facts taken as open best evidence

- The tab's height: 24, from `control-states.md` §5 (an editor tab 415 × 24);
  P-032's 27-pt capsules inset 8.5 were measured on the ⌘T bar, which the
  reference draws as window tabs (`DocumentTabBarStyle.window`); Ycode's ⌘T
  opens an editor tab (`editor-area.md` §Tabs), whose track keeps the 8.5 inset.
- The bar's height (33), the track's height (27) and the tabs' spacing (2);
  the light fills (track #E3E3E3, selected white); the label colours and
  size (12 pt); the glyph box (14) and the ×/pin insets (13.5): one constant
  each in `EditorTabBarStyle`.
- Editor-tab hover and pin (still to observe): the selected tab always
  shows its × and pin, others while hovered (`EditorTabHoverControls`).
- The Counterparts mode menu (still to observe): a sub-menu of the file's
  counterparts, or a disabled row (`RelatedItemsMenu`).
- The jump-bar menus' type-to-filter (still to observe): the menus'
  type-select (`JumpBarSegmentMenus.typeToFilter`).
- The pressed segment's tint: the segment's ink dimmed by 25 %
  (`pressedInkDarkening`).
- The kind tiles' letters other than M, P, F, and their tints and size
  (`SymbolTile`).
- Number of Recent Files' choices (`RelatedItemsMenu.recentLimits`).
- The Start Page field's top (60), corner radius (12), fill and margins
  (`StartPageMetrics`).

## Gaps, and why

- **P-034 Enter Full Screen and window-frame restoration (L-025, L-023):**
  OpenViews has no public call to toggle a window's full screen (its zoom
  button does it internally) or to read and set a window's frame. Toolkit
  requests 4 and 5 below.
- **P-034 the debug area's height on reopen:** the Linux debug area cannot
  be resized until the split dividers can be dragged (request 2).
- **P-034 Window ▸ Downloads (L-011):** the item must open Settings ▸
  Components through the view layer's `openSettings`, in `ShellMenus.swift`
  (B6-LINUX's file): the line is in the report.
- **P-034 Settings' system title bar (L-007):** the `Settings` scene takes
  no window style; request 6.
- **⌃1–⌃6 on Linux:** an OpenViews `Menu` cannot be opened from a key; the
  segments open with the pointer only (request 7).
- **Tab tear-off (a press-and-drag on a tab):** not built on either IDE.
- **P-032 as window tabs:** the reference's ⌘T bar is an accessibility tab
  group of 27-pt window tabs ("New Tab" / "Start Page"); Ycode's ⌘T keeps
  opening an editor tab with the Start Page (editor-area.md), now titled and
  drawn as measured but 24 pt tall. Making ⌘T a window tab (AppKit window
  tabbing restyled on macOS, `DocumentTabBar(style: .window)` on Linux) is a
  candidate item.
- **The Linux collapse's +70-ms start:** the toolkit's collapse starts at
  once (250 ms ease-out); `DocumentTabBarStyle` has no delay.
- **The pin's drawing:** the macOS bar draws Ycode's pin (`EditorTabPinGlyph`);
  the Linux bar shows OpenViews' own pin glyph.

## More toolkit requests

4. **Full screen:** an environment action, for example
   `@Environment(\.toggleFullScreen)`, that does what the zoom button does
   (and `isFullScreen` to read), so View ▸ Enter Full Screen can work.
5. **Window frame:** read a window's frame and set it at open (a scene
   modifier such as `.windowFrameAutosaveName(_:)`), for restoration.
6. **Settings window style:** `Settings { … }.windowStyle(.hiddenTitleBar)`
   with the window buttons drawn, as the workspace window has them.
7. **Opening a `Menu` from code:** a binding (`Menu(isPresented:)`) so a
   key (⌃1–⌃6) can open the jump bar's menus.
8. **A rich tooltip:** `.help { View }` (or `.toolTip(delay:content:)`) with
   the delay given, for the tabs' 1.1-s tooltip with a bold name and a glyph.

## Lines for other workstreams

- **B6-LINUX, `ycode-ide/ShellMenus.swift`, `perform(_:)`'s switch:** add
  `case "showDownloads:": ShellSettingsModel.shared.select(.components); openSettings()`
  before `default:`, so Window ▸ Downloads opens Settings ▸ Components as on
  macOS (P-034, L-011); the runtime wizard stays reachable from Components.
- **B6-MOTION, `Motion` (`MotionCatalog.swift`):** the tab bar's curves live
  in `EditorTabMotion` (`close` = +70 → +320 ms ease-out, `selectionMove` =
  5 frames ease-out); adopt them as `Motion.editorTabClose` and
  `Motion.editorTabSelectionMove` if the catalogue should hold them.
  `ToolTipPresenter` could draw the tabs' rich tooltip (bold first line, a
  12-pt project glyph before the second) at `TooltipTiming.tabDelay`; until
  then the macOS tab bar draws its own (`EditorTabToolTipView`).
- **B6-OVERLAYS, Quick Help's title (P-075: "scaled(by:)"):** a declaration's
  name with its argument labels is `SymbolScanner.Symbol.displayName` (the
  scanner fills `labels` for Swift functions, initializers and macros).

## Tests and runs

- New: `YcodeIDECoreTests/B6TabsTests` (6), `YcodeIDEShellTests/B6TabsShellTests` (4),
  `YcodeUITests/B6TabsUITests` (5, offscreen guard on); `EditorTabModelTests` and
  `ReferenceUITests` follow the new rules (× on the selected tab; "greet()").
- Mac focused: all pass. Mac full `YcodeUITests` (before the b6-ov merge): 974 tests,
  6 failures: 2 were B6-TABS's (the title after a save, "greet" → "greet()"), fixed;
  4 load failures that pass alone (`conditionsLogPointsAndSymbolicBreakpoints`,
  `remoteSimulatorSortsWithTheSimulatorsByRuntime`, `welcomeOpenClosesWelcomeFirst`,
  `pairWatchPairsAnExistingWatchThroughTheLauncher`); the reruns pass.
- x86 full suite: 41 runs, 3,195 tests, 1 load failure
  (`DeviceHubShellTests.aFailedStartSaysWhy`, 56 s under load) that passes alone.
- The Linux walk: `YCODE_IDE_B6TABS=<prefix>`, through Xwayland (`DISPLAY=:0` with
  the session's X authority): the SDL copy in use has no Wayland driver.

## Fix round 1 (2026-12-01)

- **Bug 1 (clicks in the text opened jump-bar menus).** Cause: `JumpBar.hitTest`
  (P-074) returned the bar for any point whose x lay in a segment's x range,
  even outside the bar's frame, so AppKit gave clicks in the text below a
  segment to the bar, which opened that segment's menu (⌥-clicks too, so
  Quick Help never got them). Fix: the bar answers only for points inside its
  own frame (`super.hitTest` first), and `segment(at:)` checks the bar's
  bounds. Test: `B6TabsUITests.clicksInTheTextUnderASegmentAreTheTextsAndASegmentsAreTheBars`,
  through the window's own hit test, the step of `NSWindow.sendEvent` that
  chose the wrong view; it failed before the fix (the hit view was the jump
  bar). Synthesized clicks through `NSWindow.sendEvent` itself were tried in
  the offscreen test window: the first is delivered, and the test process
  then ends silently (exit 0, no crash report, with or without forcing the
  key-window answers), so the test stops at the hit test. Linux: not affected
  (OpenViews hit-tests each menu's own frame); the walk clicks below a
  segment: no pop-up, the caret moved (line 5 → 8).
- **Owner decision 16 as the 2026-12-01 capture measured it (P-032):** ⌘T adds
  a "Start Page" tab to the in-window editor tab bar (the window-tab version
  built first in this round was undone). The bar shows from the second tab.
- **`editor-depth-observed.md`'s values:** §3 the bar 32 pt with a 28-pt
  track and 24-pt tabs, 2 pt inside it with no gap; track and tabs #404040 /
  #E7E8E8; the bar's band #29292B / #EBEBED; labels 11 pt, #A9A9A9 / #747474;
  × and pin inset 3 pt; the tooltip's path joined with "›". §4 the Start
  Page's field about 40 pt, focused with a blue ring (accent colour, 3 pt,
  OPEN), "Recent Files" always under it. §1 Related Items in its groups,
  "Counterparts (n) ›" or one disabled "Counterparts", Documentation Preview
  only without a counterpart. §6 tiles: E #FFA914, I and M #3B92D4, V #39C54E,
  K #3BE155, T #DF9617, f #3CE155; S, P (named colours) Ycode's. §7 MARK
  sections bold with a red flag, separated, their items indented under them;
  TODO and FIXME comments are rows.
- **Linux:** ⌃1, ⌃4, ⌃5 and ⌃6 open the focused bar's menus (OpenViews'
  `MenuTrigger`; `ShellJumpBarMenuRequests`); the tabs use
  `DocumentTabBarStyle.closeDelay` (+70 ms) and draw Ycode's pin
  (`pinGlyph`); the window's frame is saved with the layout and put back
  (`WindowFrameRestore`; on Wayland only the size). Window ▸ Downloads opens
  Settings ▸ Components (the main line already had the line).
- **Still open:** the ⌃6 menu's filter field (§7) on both IDEs: AppKit's and
  OpenViews' menus type-select only; ⌃2 / ⌃3 on Linux (no history segment);
  the Start Page tab's own glyph (the generic document glyph is drawn);
  Documentation Preview and Generated Interface (1) are listed disabled
  (Ycode has neither view); the assistant's Counterparts mode menu (§1).

## Fix round 2 (2026-12-01)

1. **⌃6 document items (P-074 §7).** macOS: ⌃6 and the symbol segment open
   `JumpBarFilterMenu`, an `NSMenu` whose first row is a search field
   (magnifier, text, clear button) that takes the keyboard when the menu
   opens; typing narrows the rows (`JumpBarSegmentMenus.filtered`); the rows
   are the symbol segment's (kind tiles, labelled names, bold MARK titles
   with the red flag, to-do rows). The field shows from the start (the
   reference shows it once typing begins). Linux: OpenViews' menus cannot
   hold a text field, so the list is a popover (`DocumentItemsList`) with the
   same field and rows; its text is the model's
   (`ShellJumpBarMenuRequests.documentItemsQuery`). Toolkit request: a
   `Menu` with a search field row (`Menu { … }.menuSearchField(text:)`), so
   Linux can use a menu as macOS does. Tests:
   `B6TabsUITests.documentItemsMenuHasAFilterField`, the walk's `ctrl6-filtered`.
2. **"M" on edit (P-069).** A file with unsaved changes in a repository gets
   "M" as soon as it is edited: macOS `statusWithEdits` (applied when the set
   of edited files changes and after every status read), Linux
   `navigatorBadges`. Tests: `B6TabsUITests.editedFileGetsItsLetterBeforeItIsWritten`,
   `B6TabsShellTests.editedFileGetsItsLetterBeforeItIsWritten`.
3. **Related Items (§1).** Already as the spec says since fix round 1
   (submenu "Counterparts (n) ›", groups, disabled rows, "No Items" in empty
   sub-menus). Tests: `B6TabsTests.relatedItemsRows`, `B6TabsUITests.relatedItemsMenu`.
4. **The assistant's mode menu (§1, macOS).** The pop-up lists the modes in
   the spec's groups with separators, every row with a glyph
   (`AssistantModeCatalog.groups`, `glyph`, Ycode's symbols), Counterparts and
   Superclasses as sub-menus ("No Items" when empty), unsupported modes
   disabled; Ycode's Documentation Preview and Manual in a last group.
   Linux has no assistant editor. Test: `B6TabsUITests.assistantModeMenuHasTheSpecsGroups`.
5. **Start Page position and ring (§4).** The field's top is 125 pt below the
   jump bar (was 60); the ring is redrawn when the field takes or leaves the
   keyboard. Test: `B6TabsUITests.startPageFieldSitsLowerAndTheTabHasItsGlyph`.
6. **Start Page tab glyph.** Ycode's own house outline (`StartPageGlyph`), on
   both IDEs.
7. **Emptied pane (P-066).** Close "<file>" in a split leaves the pane with
   the Start Page's field and Recent Files, on both IDEs (an unfocused empty
   Linux pane shows it without taking the keyboard). Test:
   `Beta5EditorTests.closeEditorInASplitShowsNoEditor` (now expects the Start
   Page), the walk's `emptied-pane`.
8. **OVERLAYS' requests.** Rename mode opens in its own editor tab, titled
   with a pencil and the file's name (`EditorTabDescriptor.Content.rename`;
   macOS `EditorAreaController.openRenameTab`, the mode's view hosted on that
   tab's editor; Linux `openRenameEditorTab`); Escape, Cancel or Rename close
   the tab. An SDK header's jump bar reads SDK › Frameworks › Foundation ›
   NSString.h › NSString (`WorkspaceChrome.sdkJumpPath`). Tests:
   `B6TabsUITests.renameModeOpensInItsOwnTabAndEscapeClosesIt` (Escape as a
   key event through `NSWindow.sendEvent`), `sdkHeadersHaveTheirOwnPath`,
   `B6TabsShellTests.renameModeHasItsOwnTab`.

Runs: Mac focused and B6 suites 90 + 1 + 33 + 48 + 3 tests, all pass; x86 B6
suites 30 + 35, all pass. Linux walk shots: `ctrl6-menu`, `ctrl6-filtered`,
`emptied-pane`, `start-page`.

## Fix round 3 (2026-12-01)

**⌃6 rows (tiles, MARK and to-do glyphs, parents).**

- **Why the test missed it.** The round-2 test checked `NSMenuItem.image != nil`.
  Linked against the macOS 27 SDK, AppKit decides whether a menu item's image is
  drawn and typically hides it, unless the item sets `preferredImageVisibility`
  to `.visible` (the SDK's `NSMenuItem.h`). The items carried their tiles and
  flags, but the running app drew none. To-do rows also had no glyph in the
  shared rows, and the filter dropped the section titles and parent rows, so
  every narrowed row read only its own name.
- **Fix.**
  - Every jump-bar menu row with an image asks for it (`NSMenuItem.showsImage()`
    in `JumpBar+Menus.swift`). This covers the document items, the segment
    menus, Related Items and the assistant's mode menu. A one-line hook does
    the same for ⌃2–⌃5 (`WorkspaceWindowController+MenuBar.swift`).
  - To-do rows have a glyph of their own, the same on both IDEs (`TodoGlyph`,
    Ycode's own: grey bullets with lines, OPEN).
  - Each declaration row keeps its enclosing declarations
    (`JumpBarMenuItem.parents`). A narrowed row reads `Ledger › lookup(_:)`
    (`JumpBarSegmentMenus.filtered`, shared by both IDEs).
- **Tests.**
  - `B6TabsUITests.documentItemsFromTheMenuBarShowTheirGlyphsAndParents` goes
    the way the app does: View ▸ Editor ▸ Show Document Items (⌃6) from the
    installed main menu, to the target the responder chain picks from the
    editor's text view, validated first. It checks every row's
    `preferredImageVisibility`, the narrowed titles and Related Items' rows.
  - `B6TabsTests.filteredRowsNameTheirParents`.
  - `B6TabsShellTests.filteredDocumentItemsNameTheirParent`: the ⌃6 request,
    then the popover's filter.
  - The walk's `ctrl6-filtered` step now filters "look".
- **Left.** Other Ycode menus that set images (toolbar overflow, settings,
  new-project and new-file sheets, the coding assistant) have the same
  macOS 27 SDK behaviour; they belong to other agents.

Runs: on the Mac, the B6 suites and `Beta5EditorTests`: 68 + 33 + 38 tests,
all pass. On the x86, the B6 suites: 33 + 38 tests, all pass. Lint finds 0
violations. Linux walk: `ctrl6-filtered` shows "Shapes › lookup(_:)",
"TODO: lookup cache" with its glyph, and "Ledger › lookup(_:)", each with its tile.
