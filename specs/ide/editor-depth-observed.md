# Editor in depth: facts observed for beta 6 (2026-12-01)

This spec gives values that beta 6's workstreams first took as best evidence: the "facts still to observe" in `b6-common.md` and the workstreams' open constants. They come from one black-box capture of the reference IDE (Xcode 27.1) on 2026-12-01, on a 2x display at 120 Hz, in dark appearance with light where noted. When this spec and the parity inventory disagree on one of these values, this spec wins.

Sizes are in points and colours are sRGB hex sampled at 2x. Timings come from screen recordings at 120 Hz while the machine's load was raised (20–48), so treat them as within one or two frames.

## 1. Counterparts (P-067, P-076)

- **Where the assistant opens.** With a counterpart file (an Objective-C `.m` and its `.h`), the assistant editor opens **below** the main editor. Its jump bar starts with a mode pop-up showing a counterparts glyph and "Counterparts ›".
- **Mode menu.** Groups, separated, in this order. Every row has a glyph.
  1. Counterparts › (a submenu)
  2. Superclasses ›, Subclasses, Siblings, Extensions, Categories, Protocols
  3. User Interfaces
  4. Includes, Included By
  5. Callers, Callees
  6. Test Classes, Test Callers
  7. Preprocess, Assembly
  8. Disassembly
  9. Generated Interface
- **Related Items (⌃1), in a file that has a counterpart.** Groups, separated:
  1. Recent Files ›, Locally Modified Files ›
  2. **Counterparts (1) ›**, an enabled submenu listing the counterpart file with its file glyph. The count is the number of counterparts.
  3. Preprocess, Assembly
  4. Disassembly (disabled)
  5. Generated Interface (disabled)
- **Related Items (⌃1), in a Swift file with no counterpart:** Recent Files ›, Locally Modified Files ›, then **Counterparts as one disabled row with no count**, then Preprocess and Assembly (disabled), Documentation Preview, Disassembly (disabled) and Generated Interface (1) ›.

## 2. Fold ribbon (P-060)

- **The setting.** It is off by default. It sits in the Text Editing settings' Display tab, with Line numbers, Code structure headers, MARK separators, Dim inactive code and Highlight instances of selected symbol (each of those on by default).
- **At rest.** The ribbon is a **6-pt strip** between the line numbers and the text, about 12–18 pt left of the text's first column. Each nesting level is a flat grey: **#3A3A3A at type level, #4C4C4C at method level** (dark).
- **Hover.** Over the ribbon beside a block, that block's segment becomes a **capsule about 11 pt wide**, filled **#222222**, with lighter edges: **#6F6F6F** at its sides and **#9F9F9F** at its ends. The capsule spans exactly the block's lines.
  - The text background and the braces **don't change**.
  - Pointers over the text inset, 4–9 pt left of the text, show nothing.
  - The change is complete within 1.5 s; the fade was not timed, so keep it a named constant.
- **Folding** comes from Editor ▸ Code Folding. A click in the text inset places the caret.

## 3. Editor tabs (P-063)

- **The tab bar appears only when a second tab exists.** Opening a file from the navigator, by single or double click, replaces the current editor's file. Tabs are made with ⌘T (§4) or Open in New Tab. A file chosen next opens in the selected tab.
- **The bar** spans the window and is **32 pt** tall. Its recessed **track** sits over the **editor column only** and is **28 pt** tall. Each **tab is 24 pt** tall; all tabs share the track's width equally (207.5 pt each with four in an 834-pt track), inset 2 pt in the track. The selected tab is a lighter capsule.
- **Close and pin.**
  - Both are 18 × 18-pt buttons, vertically centred, **inset 3 pt** from the tab's edges: × at the **left**, pin at the **right**.
  - A non-selected tab shows both on hover.
  - The tab's context menu has **no Pin Tab item**: only the pin button pins.
  - A pinned tab keeps its pin glyph showing; its label and width are unchanged.
- **Tooltip.** Hovering a tab shows a tooltip with the file name and its group path ("Parity › Parity").
- **Colours.**

  | | Dark | Light |
  |---|---|---|
  | Bar edge | #29292B | #EBEBED |
  | Track and tabs | #404040 | #E7E8E8 |
  | Unselected label | up to #A9A9A9 | about #747474 |
  | Jump bar below | #272727 | #FFFFFF |

  The label is about 11 pt.

## 4. ⌘T and the Start Page (P-032)

- **⌘T adds a tab titled "Start Page"** with a Start Page glyph, to the **same in-window tab bar** as §3. There is no separate window tab bar. This corrects the inventory's earlier reading of P-032; see owner decision 16 in `docs/ROADMAP-1.0.md`.
- **The Start Page** has a large rounded **"Open Quickly" field** with a magnifier, centred in the editor about 40 pt tall. It is **focused**, with a blue focus ring and a caret. Below it are a "Recent Files" heading and rows, each with a file glyph, the name and the group path.
- A second ⌘T adds another Start Page tab. ⌘W closes the selected tab.

## 5. Rename (P-085)

- **Where it opens.** Refactor ▸ Rename… opens rename mode in an editor tab titled with a pencil glyph and the file name. The jump bar reads "Rename › No Selection".
- **The bar.** Scope toggles, each with its count: **All (n)** (selected, blue), **Code (n)**, **File Names (n)**, **Comments (n)**, **Strings (n)**, **Other (n)**. A scope with 0 is disabled. **Cancel** and a blue default **Rename** sit at the right.
  - Example, a method called in the file and mentioned in comments and a string: All 12, Code 7, File Names 0, Comments 4, Strings 1, Other 0.
- **Excerpts.**
  - Each file has a header row with a checkbox and a disclosure triangle, then line-numbered excerpts with **one line of context** around each occurrence. Excerpts whose context overlaps merge.
  - The occurrence being edited is outlined in blue with the name selected, and the others are filled blue.
  - **The name is edited in place in the excerpt**; there is no separate name field.
- **Leaving.** Escape leaves rename mode.

## 6. Completion (P-081)

- **The list.** About **9–10 rows** are visible. The list is **#262626** and the detail pane **#2C2C2C** (dark).
- **Kind tiles** are a letter on a rounded square:

  | Letter | Kind | Colour |
  |---|---|---|
  | E | enum | #FFA914, orange |
  | I | initializer | #3B92D4, blue |
  | V | variable or constant | #39C54E, green |
  | K | enum case | #3BE155, green |
  | M | method | blue |
  | T | type alias | #DF9617, orange |
  | f | function | #3CE155, green |
  | S | struct | purple |
  | P | property | teal |
  | L | local | green |
  | — | keyword | a grey dot tile |

- **The detail pane** shows only for a row that has a doc comment. Its first line is the declaration in the editor's **monospaced** font, syntax-coloured (for example `count: Int`). The summary sits below in **grey proportional** text.
- **An initializer call.** Typing a type name and "(" shows the parameter list instead of the completion list.

## 7. Jump bar menus (P-074)

- **⌃1–⌃6:**
  - ⌃1 Related Items.
  - ⌃2 back history.
  - ⌃3 forward history; with no forward history it opens nothing.
  - ⌃4–⌃5 the project and group levels.
  - ⌃6 the document items.
- **Typing in a menu.**
  - In ⌃1 and the other level menus, typing only **jumps** to a matching row (type-select).
  - In the **⌃6 document-items menu**, typing shows a **filter field at the menu's top** with a magnifier, the typed text and a clear button, and **narrows** the list to the matching items.
- **The symbol menu.**
  - MARK sections are **bold titles with a red flag glyph**, with separators between sections.
  - Items are indented under their section, each with its kind tile (§6).
  - TODO comments are listed as rows too.
- The pressed tint of a segment was not observed. Keep it as a named constant.

## 8. Several insertion points (P-061)

- ⌃⇧-click adds an insertion point. **⌃⇧-click on an existing insertion point removes it.**
- **Left, Right, Up and Down move every insertion point**; none collapse.
- While there are several, the status bar reads **"3 selected ranges"** (the count follows), in place of the line and column.

## 9. Find bar (P-079)

- **One row**, left to right:
  1. a magnifier and a **"Find ▾"** pop-up;
  2. the search field, with the **match count right-aligned inside it** and a clear button;
  3. **+**, which toggles Insert Pattern;
  4. **Aa**, Case Sensitive;
  5. a **"Contains ▾"** pop-up;
  6. the ‹ › pair;
  7. **Done**.
- **Count text:** "0 matches", "1 match", "36 matches".
- **The Contains pop-up's items:** Contains, Matches Word, Starts With, Ends With, a separator, then Regular Expression.
- **⌥⌘F** turns the first pop-up into **"Replace ▾"** and adds a second row: a pencil glyph, the label **"With"**, a field with the placeholder "Text", then **Replace** and **All** buttons at the right.
- **Showing the bar (⌘F):** the first change is **+134 ms** after the key, and the bar moves for **about 110 ms**.
- The Insert Pattern list was not observed.

## 10. Minimap and annotations (P-055, P-056, P-072)

- **Minimap hover.** Hovering a landmark in the minimap shows a **chip at the minimap's left edge** with the item's glyph and name, for example a flag and the MARK title, or a kind tile and the type name. The minimap labels MARK sections with small titles.
- **MARK separators** are on by default. A `// MARK: -` line draws its separator.
- **Light issue colours:**
  - **Warning:** the line's band is about **#EFDA9F**, with a yellow warning tile, and the code area of the warning line is tinted **#FCF4DE**.
  - **Error:** the band is about **#F8D2CC**, with a red tile.
  - **The gutter's change bar** is #ABCFFD.
  - **Minimap marks:** warning #DECB94, error #E6C3BE.

## 11. Quick Help (P-082)

- **Size.** A Quick Help popover for a symbol with a long doc comment is **446 × 501 pt**. Its content area is **420 × 475 pt** (13-pt insets) and **scrolls** a longer document.
- **Contents, top to bottom:**
  - the title;
  - the summary;
  - a declaration box;
  - the defining file as a link;
  - an "Overview" heading and its paragraphs;
  - **Note** boxes (grey border) and **Important** boxes (yellow border and tint).

## 12. Open Quickly (P-087)

- **Return timing.** About **820–890 ms** from Return to the file shown for a project file, and **850–920 ms** for an SDK symbol.
- **An Objective-C SDK class** (for example NSString) opens its **header file**, with the jump bar reading SDK › Frameworks › Foundation › NSString.h › NSString, not a generated Swift interface.

## 13. Flicks (P-078)

- On the same posted flick inputs, the reference draws a new scroll position every **12–14 ms**: **0.45–0.58 new positions per 120 Hz refresh**.
- It coasts for **560–670 ms**.
- Overscroll was not measured in this capture.

## Evidence

Level 3 for every item: a black-box capture of the reference IDE on a sample project made for the capture. It used stills, 120 Hz screen recordings, accessibility-tree reads for sizes and menu titles, and colour samples at 2x. No binary was read for this spec. The fold-ribbon fade, rename mode's entrance, the minimap's click-scroll curve, the find bar's Insert Pattern list and a segment's pressed tint were not measured; keep them as named constants.
