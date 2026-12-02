# Beta 6: B6-OPENVIEWS (toolkit pieces for the editor, tabs, window and overlays)

Workstream B6-OPENVIEWS owns OpenViews (`frameworks/swiftui`). Beta 6's
other workstreams asked for five toolkit pieces; each has its API note
below (written when the piece started, so other agents can build against
it) and, once done, what was tested. Where SwiftUI has the concept the API
is SwiftUI's; OpenViews-only API is marked so.

## 1. Several selections and carets in the text path (P-061, for B6-EDITING)

**API.** OVText (`Editing/TextMultiSelection.swift`), on `TextEditingModel`:

| Member | Meaning |
|---|---|
| `selections: [TextSelectionRange]` | every selection in text order, the primary one included |
| `selection` | (unchanged) the primary selection: the input method's caret rectangle and scrolling follow it |
| `primarySelectionIndex: Int` | the primary's index in `selections` |
| `hasMultipleSelections: Bool` | more than one |
| `setSelections(_:primary:)` | replaces them all (`primary` indexes the list; default the last) |
| `addSelection(_:)`, `addCaret(at:)` | adds one, which becomes the primary; a caret added where a caret is removes it (never the last one) |
| `collapseToPrimarySelection() -> Bool` | keeps only the primary (Escape); false when there was one |
| `displayOffset(_:)` | an offset of `characters` in `displayCharacters` (marked text shows at the primary) |

Rules (the file's header): selections never overlap (overlaps and carets at
one offset merge, the primary wins; a caret at a selection's edge stays
apart); typing, deleting, pasting and cutting act at every selection as
**one undo step** that restores every selection, and consecutive typing at
the same carets coalesces like typing at one; paste puts line *k* of the
clipboard at selection *k* when the counts match, else the whole text at
each; copy and cut join the selected texts with newlines; arrows move every
selection; any single-selection call (`setSelection`, `setCaret`, a click,
Select All) ends multi-cursor editing. EditorKit's `EditorBuffer` (B6-EDITING)
follows the same rules on its UTF-16 offsets.

`TextEditor` (OpenViews' own view) draws every selection's highlight and a
2-point caret per insertion point (they blink together); **⌃⇧-click**
(Ctrl+Shift-click on a PC keyboard; ⌘ counts as ⌃ there, as for the other
shortcuts) adds an insertion point or removes one; Escape keeps the primary.

Custom surfaces (the Linux IDE's source editor draws its own text on a
`Canvas`): nothing new is needed; `TextSurfaceConnection.pointerModifiers`
already holds the modifier keys when `textSurfacePointer` gets `.down`
(tested: `[.control, .shift]` on a ⌃⇧-click), so the IDE adds its carets
from that.

SwiftUI's `TextSelection` (`.multiSelection(RangeSet<String.Index>)`) was
**not** added: a `RangeSet` drops empty ranges, so it cannot hold several
insertion points, which is what P-061 is about.

## 2. Draggable split dividers (L-147) and a tab bar (P-063, P-032, for B6-TABS)

### 2a. Split dividers

**API.** SwiftUI's `HSplitView { … }` and `VSplitView { … }` (they already
existed and dragged); what the editor panes need was added:

| | |
|---|---|
| dividers | 1 pt, between equal shares of the panes that have no maximum (a pane's limits are its `frame(minWidth:maxWidth:)`); adding or removing a pane shares the space equally again (`editor-area.md` Splits) |
| drag band | 8 pt centred on the divider; **it now takes the press before both panes it overlaps** (before, its half over the next pane lay under that pane, so an editor with a high-priority press gesture took it) |
| pointer | SwiftUI's `pointerStyle(_:)` is new in OpenViews: over the band the pointer shows the column- or row-resize arrows, and keeps them while a drag goes past the band |
| `splitDividerColor(_ color: Color?)` | **OpenViews only**: the dividers' colour inside the view (the IDE passes its `ShellColors.separator`) |

`pointerStyle(_:)` (SwiftUI, macOS 15): `.default`, `.horizontalText`,
`.link`, `.columnResize`, `.rowResize`, `.rectSelection`, `.grabIdle`,
`.grabActive`, `.columnResize(directions:)`, `.rowResize(directions:)`. The
deepest view under the pointer with a style wins; the shape does not change
while a button is held. On Linux the desktop's cursor theme draws the shapes
(SDL system cursors; no artwork of ours).

To use it in `EditorPanes.swift` (B6-TABS' file): replace the hand-made
`HStack`/`VStack` of panes and `Hairline`s with `HSplitView` / `VSplitView`
holding the `EditorPaneView`s, and add `.splitDividerColor(c.separator)`.

### 2b. Document tab bar

**API (OpenViews only; SwiftUI's `TabView` is a different thing).**

```swift
DocumentTabBar(items, selection: $selectedID, style: .editor,      // or .window
               onClose: { id in … },          // nil: no × buttons
               onTogglePin: { id in … }) {    // nil (or style.showsPin false): no pins
    item in Image(…)                          // optional icon before the title
}
DocumentTabItem(id:, title:, isPinned:, helpTitle:, helpDetail:)  // tooltip: bold helpTitle, then helpDetail
DocumentTabBarStyle.editor / .window          // every value is a public var
```

Behaviour: capsule tabs share the track equally; a press selects (on
mouse-down); the selected capsule slides to a new selection in ≈ 5 frames;
hovering shows × (leading) and pin (trailing) in one frame with no bezel,
the selected tab always shows them, a pinned tab always shows its pin; the ×
(18 × 18) has a 16 × 16 round bezel on hover that fades over 150 ms and
darkens while held, and releasing outside it does not close; a removed item
collapses over 250 ms ease-out while the others widen; the tooltip (bold
title, then the path) after 1.1 s (editor) / 1.04 s (window); accessibility:
a `tabList` of `tab`s (AT-SPI page tab list / page tab), the selected one
marked selected, actions default (select), close, pin/unpin.

Values from the inventory: editor track #3F3F3F, 24-pt tabs, × 18 × 18
with a 16 × 16 bezel #575757 / #606060, held #686868, fade 150 ms, close
250 ms ease-out, 5-frame selection, tooltip 1.1 s; window tabs 27-pt, inset
8.5, unselected #3D3D3D, selected #5D5D5D, tooltip 1.04 s. **Best evidence
(not measured; one line each in `DocumentTabBarStyle`)**: the editor's
selected fill (#5D5D5D, from the window tabs), every light colour, the bar
heights (30 editor, 35 window), the 12-pt label, the label greys, the window
track's own fill (#2A2A2A). Editor-tab hover and pin are among the facts the
dirty capture will observe.

New for it: `help(_ text: Text, delay: TimeInterval)` (**OpenViews only**):
a tooltip that keeps the text's bold runs and line breaks, with its own delay.

## 3. A window minimum size (P-024 rule, for B6-MOTION)

**API.** SwiftUI's `.windowResizability(.contentMinSize)` on the scene: the
window's minimum size follows its content's minimum (the content's size for
a zero proposal, so a root `.frame(minWidth:minHeight:)` sets it) every time
the content is laid out again; the window system stops a drag there, and a
window smaller than a new minimum grows to it. `.automatic` (the default)
is unchanged on OpenViews (no minimum from the content), so nothing changes
for windows that do not ask.

For the Linux IDE (B6-MOTION, `YcodeIDEApp.swift`): add
`.windowResizability(.contentMinSize)` to the workspace `WindowGroup`. Its
root already has `.frame(minWidth: NarrowWindowLayout.minimumWindowWidth(
inspectorShown:))` (`WorkspaceView.swift`), so the window then stops at 503
with the inspector shown and 410 without.

Platform: `PlatformWindow.setMinimumSize(_:)` (OVPlatform; SDL's minimum
size; the headless window keeps its size at or above it).

## 4. Popovers kept inside the window (for B6-OVERLAYS)

**API.** SwiftUI's `.popover(isPresented:attachmentAnchor:arrowEdge:content:)`
and `.popover(item:…)`; `attachmentAnchor` now honours `.rect(.bounds)`,
`.rect(.rect(CGRect))` (new: `Anchor<CGRect>.Source.rect(_:)`, a rectangle
in the view's bounds, such as a symbol's line box) and `.point(UnitPoint)`;
`arrowEdge` is the anchor's edge the popover sits on (nil: below).

Placement (`PopoverFit`, `App/PopoverFit.swift`; `popovers.md` §11.1): on
the anchor's edge, its 26 × 11 arrow touching it; centred on the anchor and
shifted only as far as it must to stay **inside the window** (8 pt from its
edges), the arrow staying on the anchor; on the other side when it does not
fit and the other side has room; otherwise on the side with more room, cut
to that room (its content is laid out smaller). The pop-up window and the
in-window fallback (no pop-up windows) both use it. The chrome is now a
17-pt rounded body with the arrow, in the sheet colour, 12-pt padding.

Before: a popover opened at the view's bottom-left corner with no arrow; a
popover taller or wider than the room left ran past the window's edge and was
cut there (on Wayland, and always for the in-window fallback).

Quick Help on Linux (B6-OVERLAYS, `LanguageViews.swift`) draws its own glass
popover in the window; it keeps that look and only needs the rule: it can
call `PopoverFit.place(body:anchor:edge: .top, area:)` (**OpenViews-only
public API**: `edge`, `frame` with the arrow, `arrowTip`; `arrowWidth` 26,
`arrowHeight` 11, `margin` 8, `cornerRadius` 17) with the window's bounds as
`area`, or keep its own `PopoverPlacement` and clamp the same way. The reference never flips Quick
Help (it leaves the window instead, `popovers.md` §4 item 3); a Linux window
cannot draw outside itself, so flipping below is the nearest behaviour.

## 5. Tooltip colours (`control-states.md` §8)

**API.** `help(_:)` (SwiftUI) draws the box the spec measured; the look is
public in `TooltipAppearance` (OpenViews only) for apps that want their own:

| | value | source |
|---|---|---|
| dark fill / outline | #444446 / 1-pt #101012 | §8 (council round 12) |
| one line's height | 24 pt (more lines grow it) | §8 |
| corners, side padding, font | 5 pt, 8 pt, 11 pt | the macOS IDE's `ToolTipBox` |
| text | white 85 % (dark), black 85 % (light) | the label colour the macOS IDE's tooltip uses |
| light fill / outline | #ECECEC / black 10 % | **best evidence**: the light tooltip was not recorded (§10 item 3); the macOS IDE draws window background and separator |

Placement (left edge at the pointer's x, 18 pt below) and timing
(`TooltipTimings`, set by the IDE from `TooltipTiming`) were already §8's.

## Tests and runs

OpenViews tests (`frameworks/swiftui/Tests/OpenViewsTests/Beta6/`):

| File | Suites (tests) |
|---|---|
| `MultiCursorTests.swift` | multiple selections in the editing model (8), multi-cursor in `TextEditor` and text surfaces (3) |
| `SplitAndTabBarTests.swift` | split dividers (2), tab bar (4) |
| `WindowMinimumSizeTests.swift` | window minimum size (2) |
| `PopoverAndTooltipTests.swift` | popover placement (4), popovers in a window (2), tooltip look (1) |
| `B6ShotTests.swift` | screenshots, only with `OV_B6_SHOTS=<folder>` (3) |

- Focused Beta 6 run (with the shots): x86 29 tests in 9 suites passed; on the
  Mac the same tests pass inside the full suite below.
- Full OpenViews suite: Mac 963 tests in 113 suites passed (3 known issues,
  as before); x86 963 tests in 113 suites passed (3 known issues).
- Full Mac `YcodeUITests` (one run, under the full-suite lock): 969 tests in
  230 suites, 3 failures, all passing when run alone:
  `SimulatorSideR37Tests.remoteSimulatorSortsWithTheSimulatorsByRuntime`
  (the 300-s time limit under load), `AgentModeUITests` and
  `B5NewProjectUITests.welcomeOpenClosesWelcomeFirst` (known load flakes).
- The full x86 run over every `ycode` test product was not run: these
  commits change only `frameworks/swiftui`, whose whole suite ran on the x86.
- Each commit's `frameworks/swiftui` builds on the x86 on its own (pieces 2
  and 3 checked from `git archive` of the commit).
- Shots (2x, headless through the window's presenter): `b6-ov-tabs-hover-{dark,light}`,
  `b6-ov-tabs-close-hover-{dark,light}`, `b6-ov-tooltip-{dark,light}`,
  `b6-ov-multicursor-dark`, `b6-ov-popover-dark` (+ `-popup1`).

Linux IDE walks: not run. On 2026-11-30 the x86 desktop refused SDL's
Wayland connection ("wayland not available"; X11 needs authorisation), and a
headless IDE does not quit at `OV_QUIT_AFTER` (the same with another
workstream's binary built without these changes), so no walk could be
driven. Nothing in the Linux IDE calls the new API yet; the changes that
reach it today are the popover placement and chrome, the tooltip look, the
split views' band order and the pointer shapes.

## Lines for others

- **B6-MOTION** (`ycode-ide/YcodeIDEApp.swift`, the workspace `WindowGroup`):
  add `.windowResizability(.contentMinSize)`; `WorkspaceView.swift`'s root
  `frame(minWidth:)` then sets 503 / 410.
- **B6-TABS** (`EditorPanes.swift`): the panes in `HSplitView` / `VSplitView`
  with `.splitDividerColor(c.separator)` (L-147); `EditorTabs.swift`:
  `DocumentTabBar(…, style: .editor)`; window tabs (P-032):
  `DocumentTabBar(…, style: .window)`.
- **B6-EDITING** (Linux `SourceEditorController.swift`): on
  `textSurfacePointer`'s `.down`, `connection?.pointerModifiers` holding
  `.control` (or `.command`) and `.shift` adds an insertion point; the
  buffer's rules as `TextMultiSelection.swift`'s header.
- **B6-OVERLAYS** (`LanguageViews.swift`): Quick Help and the completion list
  can keep inside the window with `PopoverFit.place(body:anchor:edge:area:)`.

## Round 2 (2026-12-01)

Merged the main line (`a77a5f8e`, a fast-forward). Each API below is
OpenViews API unless it says SwiftUI; the lines its consumer needs follow it.

### R2.1 Undo and Redo titles (B6-EDITING)

```swift
// TextSurfaceClient (OpenViews):
func surfaceMenuTitle(for command: TextSurfaceCommand) -> String?   // default: nil
```

The Edit menu's Undo and Redo items ask the focused client each time the
menu is built; nil keeps "Undo" / "Redo". The Linux editor already
implements the method (`SourceEditorController+Selections.swift`): nothing
to add. (Internally `TextInputClient.menuTitle(for:)`, which
`TextSurfaceAdapter` forwards.)

### R2.2 Window commands (B6-TABS, B6-LINUX, B6-MOTION)

```swift
@Environment(\.windowControls) var window: WindowControls?   // inside a menu: the menu's window
window.toggleFullScreen();   window.isFullScreen
window.zoom();               window.isZoomed               // maximise or back; ends full screen first
window.minimize()
window.bringToFront()                                       // un-minimises, raises, takes the keyboard
window.frame -> (origin: CGPoint?, size: CGSize)?           // origin in the window system's screen coordinates
window.setFrame(origin: CGPoint?, size: CGSize)
window.close()
```

- X11 does all of it. Wayland lets no client place its windows: `frame`'s
  origin is nil there and `setFrame` sets only the size; raising is up to
  the compositor.
- B6-LINUX (`ShellCommands.swift`): View ▸ Enter Full Screen →
  `windowControls?.toggleFullScreen()` (title from `isFullScreen`);
  Window ▸ Minimize, Zoom, Bring to Front → `minimize()`, `zoom()`,
  `bringToFront()`.
- B6-TABS (`WindowRestoreViews.swift`): save `window.frame` and restore it
  with `setFrame`.
- **Settings with a hidden title bar** (SwiftUI): `Settings { … }.windowStyle(.hiddenTitleBar)`
  opens undecorated, with OpenViews' window buttons (it already worked; now
  tested).
- **Settings `defaultSize`** (SwiftUI, B6-MOTION): `Settings { … }.defaultSize(width:height:)`
  opens at that size but never below the content's ideal size, which stays
  the window's minimum (before, the default size became the minimum).

### R2.3 Opening a `Menu` from code (B6-TABS)

```swift
let trigger = MenuTrigger()                 // keep one per menu (@State or a model)
Menu { … } label: { … }.menuTrigger(trigger)
trigger.open(); trigger.close(); trigger.isOpen; trigger.isConnected
```

`open()` opens the menu as a click does (below its button, keyboard in the
menu); nothing when it is open or not yet built. Menus inside it are not
reached. B6-TABS: one trigger per jump-bar segment; ⌃1–⌃6's commands call
`open()` on the segment's trigger.

### R2.4 Font panel, colour panel, Hide Others, Show All (owner decision 17)

```swift
// Scenes the app adds:
FontPanelWindow()       // id FontPanelWindow.id; Window "Fonts"
ColorPanelWindow()      // id ColorPanelWindow.id; Window "Colors"
// Show Fonts: openWindow(id: FontPanelWindow.id); Show Colors: openWindow(id: ColorPanelWindow.id)
FontPanel(), ColorPanel()                         // the views, to host elsewhere
protocol FontPanelTarget  { var fontPanelSelection: FontPanelSelection? { get }; func fontPanelChanged(_: FontPanelSelection) }
protocol ColorPanelTarget { var colorPanelColor: Color.Resolved? { get }; func colorPanelChanged(_: Color.Resolved) }
FontPanelSelection(family:typeface:size:weight:isItalic:), .font
EditingPanels.fontTarget, EditingPanels.colorTarget   // set automatically; settable
ColorPicker(_ title, selection: Binding<Color>, supportsOpacity:)   // SwiftUI's colour well
ApplicationWindows.canHideOthers / hideOthers() / showAll()
```

- A text surface whose client adopts `FontPanelTarget` / `ColorPanelTarget`
  becomes the target when it takes focus; a `ColorPicker` well when it is
  clicked (it also opens the colour panel).
- Font panel: a live preview card, then Family, Typeface and Size cards
  (size field and the usual sizes); a choice is sent at once. Families
  are the font catalog's, with refused families left out.
- Colour panel: a hue and saturation wheel, the current colour, a hex field
  (Return applies), and Brightness and Opacity sliders.
- Look (Ycode-only UI, HIG in the OS 26+ Liquid Glass language): the
  regular material, 12-pt rounded cards, the selected row on an accent
  capsule.
- **Hide Others: refused on both back ends.** Wayland gives a client no
  access to other clients' windows. SDL on X11 has no call for it: it would
  take direct Xlib calls on windows the app does not own, and the window
  manager may refuse them. `canHideOthers` is false, `hideOthers()` returns
  false, and B6-LINUX shows the item disabled. **Show All** shows this
  app's minimised windows again on both back ends; other apps' windows are
  not the app's to show.
- B6-LINUX (`YcodeIDEApp.swift`, `ShellMenus.swift`): add both scenes; Show Fonts
  (⌘T) and Show Colors (⇧⌘C) open them; Hide Others is disabled when
  `ApplicationWindows.canHideOthers` is false; Show All calls
  `ApplicationWindows.showAll()`. B6-TEXT or B6-EDITING: the editor's
  controller adopts `FontPanelTarget` to take the editor font from the panel.

### R2.5 `accessibilityRoleDescription(_:)` (B6-TEXT)

```swift
.accessibilityRoleDescription("source editor")   // String or Text; OpenViews (AppKit's accessibilityRoleDescription)
```

On Linux the description becomes the AT-SPI object's `GetLocalizedRoleName`
and a `roledescription` object attribute (`GetRoleName` stays the role's
own name).

### R2.6 The headless back end's clock (bug)

With nothing due, `HeadlessBackend.waitForEvents(until: nil)` returned at
once without moving its clock or serving the main queue, so an app run
headless spun at 100 % CPU: `OV_QUIT_AFTER`, `Task.sleep` and walks never
went on. An app run on the headless back end (`OV_PLATFORM=headless`, or no
display) now follows the wall clock: it serves the main queue while it
waits, in slices of at most 50 ms, and moves the clock to the wall time
(`HeadlessBackend(followsWallClock: true)`, made by
`Platform.makeDefaultBackend`). Tests keep the virtual clock, which jumps.

### R2.7 Extras

- Tabs: `DocumentTabBarStyle.closeDelay` (0.07 s): a removed tab waits
  70 ms before it collapses (+70 → +320 ms).
  `DocumentTabBar(…).pinGlyph { isPinned in … }` draws the app's pin glyph,
  tinted with the label colour.
- Symbols: `pencil` and `pencil.line` (our drawings).
- Split views: `.splitViewPositions(_ positions: Binding<[CGFloat]>)` on the
  split view. A drag writes the pane lengths when it ends; a split view
  with as many panes starts at them. Nested split views are not reached.
- A tooltip is placed in the window, not inside content that is smaller
  than the window.
- A scroll container that hugs its content (tall Quick Help bodies) needs no
  new API: SwiftUI's `ViewThatFits(in: .vertical) { body; ScrollView { body } }`
  under a `.frame(maxHeight:)` is as tall as a short body and scrolls a tall
  one (tested on OpenViews).
- Not done (candidates): per-run text backgrounds; a spell checker and
  printing (not this round).

### Round 2 tests and runs

- `Tests/OpenViewsTests/Beta6/Round2Tests.swift`, 13 tests in 4 suites:
  - menus, panels and accessibility: Undo Typing through a menu opened
    by a trigger, the font target and its change, a menu opened from code,
    the role description in the tree, the colour well, hex and HSB, the
    panels rendering;
  - window commands: full screen, zoom, minimize, bring to front,
    frame, Show All and Hide Others; Settings with a hidden title bar at its
    ideal size; a Settings `defaultSize` above that minimum;
  - the headless back end's wall clock;
  - extras: pencil, the tab delay and pin glyph, split positions saved and
    restored, a tooltip in the window.
- The wall clock cannot be tested by running an app loop inside a test: the
  test already runs on the main queue, which cannot be served again from
  inside. The IDE checks it instead. Run headless with `OV_QUIT_AFTER=5`, it
  quits in 5.8 s; before the fix it spun past 60 s and was killed.
- Full OpenViews suite on the x86: 976 tests in 117 suites passed (3 known
  issues). Mac, after the foreground capture ended: 978 tests in 117
  suites passed (3 known issues).
- Linux IDE walk through Xwayland (`DISPLAY=:0`, the mutter auth file): the
  popover walk (`YCODE_IDE_POPOVERSFIX`) ran to the end with the new toolkit
  (destination chooser, Quick Actions, Quick Help, the Run tooltip held,
  swapped, faded and gone). Shots: `<x86 work folder>/shots/linux-r2-popoversfix-*.png`
  on the x86; the Run tooltip now hugs its text in the §8 box.
