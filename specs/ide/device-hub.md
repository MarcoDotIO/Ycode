# Spec: Device Hub (the simulator and device window)

Status: **proposed** (OBS-DEVHUB, 2026-10-28); Ycode's implementation
in §I (HUB-UI, 2026-10-28; council round 3 in §I.13, 2026-11-05). It tells a clean
implementer how the reference's Device Hub looks and behaves as a window,
so that Ycode's simulator window can be rebuilt to match. Reference:
Xcode 27.1 (Device Hub 27.1, build 255.6.6.1) on macOS 27.2. Dirty-room
notes: `research/notes/obs-devhub-2026-10-28.md`.

Xcode 27 has **no Simulator.app**. Simulators and physical devices are
shown and controlled in Device Hub, an app inside the Xcode bundle. Xcode's
"Manage Devices…" (run-destination pop-up, Product ▸ Destination) and
Xcode ▸ Open Developer Tool ▸ Device Hub open it; running an app on a
simulator opens that simulator's compact window.

**Already specified elsewhere (not repeated):**

- the Settings inspector's boxes and the Device / Controls menu items for
  appearance, accessibility, location and sound: `specs/simulator/simulator-features.md` §7.1;
- the iPhone Duo fold mechanism and its poses: `specs/simulator/foldable.md` §3, §4;
- visionOS canvas input and camera modes: `specs/simulator/visionos.md` §5.1;
- Ycode's current Devices and Simulators window: `specs/ide/devices.md`;
- the toolbar's glass metrics shared with the workspace window: `specs/ide/liquid-glass.md` §1, §2.2.

**Rules for the implementer.** Labels in quotation marks are exact. Shapes
and symbols are described in words: Ycode draws its own glyphs and device
frames (AGENTS.md rule 5; no Apple artwork, no device photographs). Colours
are system materials and semantic colours only. Sizes are in points; "AX"
means an accessibility frame, "drawn" means the visible shape. **Ycode
decision** marks a choice the reference does not dictate.

## 1. Summary

1. Two window kinds: one **hub window** (sidebar, canvas, inspector) and
   **compact device windows** (one device, no sidebar or inspector). A
   compact window expands into the hub; the hub opens a selected device in
   a compact window. Hub windows support macOS window tabs.
2. The **sidebar** lists simulators and paired devices in sections by
   availability, with a search field, an Add Device menu and a Filter menu.
3. The **canvas** shows the selected device: its live screen inside a
   device frame ("bezel") when it runs, otherwise a status view with an
   action button (Start, View Screen, Pair). Below the device sits a row of
   **device controls** in glass capsules (Home, Screenshot, Record, Rotate,
   and per-device extras such as the iPhone Duo poses).
4. The **inspector** has three tabs, Settings, Reports and Info; Info has
   sub-tabs Info, Apps, Profiles.
5. The **toolbar** is a unified, background-less toolbar of glass capsules,
   with the device's name and OS version as title and subtitle.

## 2. Window kinds

### 2.1 Hub window

- Title: the selected device's name; subtitle: platform and OS version
  ("iOS 27.0", "tvOS 26.5", "visionOS 27.0"). Nothing selected: title
  "Devices", subtitle "No Selection"; window title (Window menu, Mission
  Control) "Devices – No Selection", Window-menu entry "Devices (No
  Selection)".
- Default size observed: 1100 × 800, resizable. Areas (window 1100 wide):

  | Area | x range | Background | Notes |
  |---|---|---|---|
  | Sidebar | 0–240 | system sidebar background, full height including under the window buttons | no divider line to the canvas |
  | Canvas | 240–820 | plain window (content) background | takes all extra width when the window grows |
  | Inspector | 820–1100 (280 wide) | same kind as the sidebar | one-point divider line at its left edge |

- **Hide Sidebar** (toolbar button or View ▸ Hide Sidebar): the window keeps
  its width and the canvas takes the sidebar's space; the Add Device /
  Filter capsule goes with the sidebar; the toggle (now "Show Sidebar")
  moves next to the window buttons and the title follows it. The inspector
  does not move.
- **Hide Inspector**: View ▸ Inspectors ▸ Hide Inspector (behaviour of
  clicking the selected tab: OPEN Q4).
- **Tabs**: File ▸ New Tab, View ▸ Show Tab Bar / Show All Tabs, Window ▸
  Show Previous Tab / Show Next Tab / Move Tab to New Window / Merge All
  Windows (standard window tabbing). File ▸ New Window opens another hub
  window.
- **Persistence** (per user, survives relaunch): window frame and split
  widths, the last selected device, the selected inspector tab and the
  sub-tab chosen in each tab, which sidebar sections are collapsed, and
  whether the sidebar is shown.

### 2.2 Compact device window

- Opens when an app is run on a simulator from Xcode, from the hub's
  **Open in New Window** button ("Switch to compact window"), and by
  selecting several devices and double-clicking them in the sidebar (one
  compact window each).
- Layout, top to bottom: a toolbar with the window buttons, title (device
  name) and subtitle (OS) at the left and one capsule at the right with
  **Expand** (two arrows pointing outward along a diagonal; help "Expand to
  view all controls") and **More Actions** (…); the device in its frame;
  the device-control row (§4.4) centred below it, about 6–10 points above
  the window's bottom edge. No sidebar, inspector, zoom controls or status
  line.
- The device fills the width with a small margin (about 17 points each
  side for an iPhone). **Resizing the window scales the device**; the
  window keeps the device's aspect plus the toolbar and control row.
  **Rotating the device reshapes the window** (portrait → a tall window,
  landscape → a wide one). A saved compact iPhone window was 296 × 620.
- Expand turns the window into (or opens) the hub window with that device
  selected (whether the compact window closes: OPEN Q5).

### 2.3 Other windows

- **New Simulator** dialog (File ▸ New Simulator ▸ iPhone… / iPad… / Apple
  Watch… / Apple Vision Pro… / Apple TV…, or the Add Device menu): a
  grouped form of three rows, "Name:" (text field, placeholder = the model
  name), "OS Version:" (pop-up, e.g. "visionOS 27.0"), "Model:" (pop-up),
  then a separator and "Cancel" and "Create" (default) at the bottom right.
  The new simulator appears under Available.
- **Pair Nearby Device…**: a sheet with device-type buttons at the top and
  per-type instructions; then a PIN step. Not needed by Ycode.
- **Settings window**: the app menu shows no Settings… item; the app's
  strings name four options (OPEN Q3): "Simulate hardware keyboard by
  default", "Capture keyboard shortcuts" ("Most keyboard shortcuts will be
  sent to the device or simulator when active."), "Secure keyboard entry",
  "Stop simulators on quit". A preference (no UI seen) chooses how key
  combinations are split between Device Hub and the device: 0 rich
  shortcuts, 1 minimized while interacting, 2 minimal shortcuts.
- **Quit**: "Quit Device Hub" and "Quit and Keep Simulators Running" (and,
  by strings, "Quit and Shutdown Simulators"): quitting can shut down the
  simulators it started.

## 3. Toolbar (hub window)

Items left to right (AX frames for the 1100-point window; drawn shapes
follow `liquid-glass.md` §2.2: glass, about 36–38 tall, top at about
y 8, neighbours about 6–7 apart, no bar background or bottom line):

| # | Item (accessibility name) | Kind | AX frame | Drawn | Does |
|---|---|---|---|---|---|
| 1 | window buttons | — | x 18, 41, 64 (16 × 16) | — | — |
| 2 | "Add Device" | menu button, plus symbol | 118,12 30 × 28 | shares a capsule with 3, about x 113–189 | menu: simulator kinds (as File ▸ New Simulator) and "Pair Nearby Device…" |
| 3 | "Filter" | toggle that opens a menu; three horizontal lines of decreasing length | 153,12 31 × 28 | (with 2) | §5.3 |
| 4 | "Hide Sidebar" / "Show Sidebar" | button, sidebar symbol | 192,0 44 × 52 | circle about 195–233, ends 7 before the sidebar edge | §2.1 |
| 5 | title / subtitle | text | 244,0 287 × 52 | text from about x 260 | §2.1 |
| 6 | "Capture Keyboard" | toggle, keyboard symbol | 535,8 37 × 36 | circle, or one capsule with 7 | §4.6 |
| 7 | "Enter resize mode" / "Exit resize mode" | toggle, a rectangle with an inner panel | (shown only with a device) | with 6 | §4.7; selected = filled with the accent colour |
| 8 | "Zoom Out" · Zoom to Fit · "Zoom To Actual Size" · "Zoom In" | four segments (radio buttons), magnifier symbols (minus; a fit mark; "1"; plus) | 581, 618, 656, 693 (37–38 × 36) | one capsule about 580–732 with thin dividers | §4.2 |
| 9 | "Open in New Window" | button, two arrows pointing inward along a diagonal | 736,0 40 × 52 | capsule about 739–814 shared with 10 | §2.2 |
| 10 | "More Actions" | menu button, ellipsis | 779,12 30 × 28 | (with 9) | Shut Down, Restart (OPEN Q6) |
| 11 | inspector tabs | three segments: sliders symbol (Settings), document symbol (Reports), "i" (Info) | 981, 1018, 1055 (37 × 36) | capsule about 980–1093, 7 from the window's right edge, over the inspector | §6 |

- Items 6–10 sit together at the right end of the canvas area and are
  dimmed while nothing is selected. Item 7 is absent with no device and
  disabled for devices that cannot resize (physical, visionOS, older SDKs).
- Selected segment / on toggle: a recessed pill inside the capsule (as
  `liquid-glass.md` §2.2 item 4); the Zoom to Fit segment is selected by
  default; the resize toggle shows the accent fill when on.

## 4. Canvas

### 4.1 What it shows

| Selection | Canvas |
|---|---|
| none | "No Selection" centred, secondary text |
| several devices | "Multiple Devices Selected" |
| a simulator that is not running | a status view: a large picture of the device, its name, its OS ("tvOS 26.5"), and a **Start** button (Device ▸ Start does the same) |
| a simulator starting | OPEN Q1 (the app has a booting banner and a "Starting" state) |
| a running simulator | its live screen in the device frame, with the device controls below |
| a paired physical device | the status view with **View Screen** (a screen-with-person symbol and the label); once clicked, its live screen as for a simulator. Unpaired: instructions and **Pair** |
| a device with a problem | the issue (for example "Enable Developer Mode", "Pairing Required", "Screen Sharing Unavailable", "Connecting display", "Live device view took longer than expected to connect.") |

The device is centred both ways in the canvas. Below it, centred, the
device-control row (§4.4). For an iPhone paired with a watch simulator a
capsule button "Paired with <watch name> ›" sits between the device and
the controls.

### 4.2 Scale and zoom

- **Zoom to Fit** (default): the device (frame included) is scaled to fit
  the canvas with a margin; it rescales as the window or the split views
  resize.
- **Zoom In / Zoom Out**: step the scale; the canvas scrolls when the
  device is larger than it (step sizes: OPEN Q7).
- **Zoom To Actual Size** (View ▸ "Physical Size"): the device at its
  real-world size on the Mac's display. Disabled for visionOS.
- View menu: Zoom In, Zoom Out, Zoom to Fit, Physical Size. Device Hub has
  **no** point-accurate or pixel-accurate sizes (public feedback lists
  them as missing).
- Compact window: no zoom controls; window size sets the scale (§2.2).

### 4.3 Device frame ("bezel")

- iPhone, iPad, Apple Watch: the screen is drawn inside a frame resembling
  the device: a thin dark band of even width all round, outer corners
  concentric with the screen's corners, side buttons as short raised bars
  on the edges (volume and action on the left, side button on the right of
  a portrait iPhone), drawn flat with a slight shade. The Dynamic Island or
  notch belongs to the screen picture, not the frame. Ycode draws its own
  frame from the device type's screen size and corner radius.
- Frame parts are **clickable**: Sleep/Wake (click = Lock, hold = Siri), Volume Up / Down (click
  or hold), Action button; on a watch the Digital Crown (click; scroll over
  it to turn it) and side button.
- View ▸ "Show Bezels" / "Hide Bezels" toggles the frame; hidden, the
  screen shows with its rounded corners only.
- **iPhone Duo**: shown as a perspective view of the device in its pose
  (closed: the cover panel; partially open: the two halves meeting at a
  shallow angle, seen from the front; open: one flat panel). Which panel
  is lit follows `foldable.md` §3.
- **visionOS**: no frame; the simulated eye view fills the canvas width
  with rounded corners (`visionos.md` §5.1).
- **tvOS**: the TV picture (frame: OPEN Q2).

### 4.4 Device controls row

Glass capsules and circles about 37 tall, 6–8 apart, centred under the
device. Correction (round 3, §11.1): in the hub window the row floats at
the bottom of the canvas, 8 above the window's bottom edge and centred on
the canvas, and the device is centred in the space above it. Symbols in
words:

| Device | Groups, left to right |
|---|---|
| iPhone, iPad simulator | [Home (a 3 × 3 grid of dots) · Screenshot (a camera inside a viewfinder frame) · Record (a dot in a ring)] [Rotate (a square with a curved arrow at two corners)] |
| physical iPhone or iPad | [Home · Screenshot] [Rotate] (no Record; video is simulator-only) |
| iPhone Duo | [Home · Screenshot · Record] [Rotate │ Closed (a closed phone) · Partially Open (an open book seen from above) · Open (a flat tablet)]; the current pose's button is highlighted |
| Apple Watch | side button and Digital Crown controls (labels OPEN Q2) |
| Apple TV | play/pause and navigation controls (labels OPEN Q2) |
| visionOS | [Home · Screenshot · Record] [interaction modes and Reset Camera] [Capture Pointer] … as `visionos.md` §5.1; compact window also [keyboard capture] [Simulated Scenes] [More …] |
| any device in resize mode | [Screenshot · Record] [a size field "667 × 428"] |

Behaviour:

- **Rotate**: click = Rotate Left, Option-click = Rotate Right (also
  Controls ▸ Rotate Left / Rotate Right; Device ▸ Orientation ▸, whose items include Portrait Upside Down, Face Up
  and Face Down; Face Up/Down do not turn the picture; full list OPEN Q13). The frame turns with
  the device and the compact window reshapes. With orientation lock on in
  the guest: alert "Orientation Locked", "Unable to rotate device.
  Orientation lock enabled." The turning animation: OPEN Q8.
- **iPhone Duo poses**: the three buttons move the hinge to closed,
  partially open and open (`foldable.md` §3.2, §4). **Option-drag** shows a
  slider below the frame to set any angle. There is no always-visible
  hinge slider.
- **Screenshot** (Controls ▸ Screenshot, **⇧⌘S**): saves a PNG of the
  screen at the device's full resolution, whatever the Mac display, to the
  Desktop, or to the user's chosen screenshot location; works without an
  interactive session. Feedback text "Screenshot Saved" (presentation:
  OPEN Q9).
- **Record** (Controls ▸ Record Screen): the button becomes **Stop**
  (Controls ▸ Stop Recording); the movie goes to the Desktop, named
  "Screen Recording" + the device name + a timestamp. If the device goes
  away: "Screen recording was stopped because the device disconnected."
- **Home**: Controls ▸ Home. Lock, Siri, App Switcher, Action Button,
  Shake are in the Controls menu only.

### 4.5 Pointer and touch on the screen

| Mac input | Device receives |
|---|---|
| click | tap (a direct finger touch) |
| double-click | double tap |
| click and hold | touch and hold |
| drag | one-finger drag; drag and drop = hold until the item lifts, then drag |
| scroll (wheel or trackpad) | scroll events (iOS 27 and later), not a finger drag |
| trackpad pinch / rotate | transform events (iOS 27 and later) |
| Option-drag | **nothing special**: Device Hub sends no two-finger touches (known issue) |

Device ▸ Keyboard ▸ "Simulate Trackpad or Mouse" switches to a true
pointer device; "Simulate Hardware Keyboard" and "Toggle Software
Keyboard" handle the keyboard. Input works only for iOS 18 / tvOS 18 /
watchOS 11 / visionOS 2 and later. tvOS: arrow keys move focus, Return
selects, Escape goes back.

### 4.6 Keyboard capture

"Capture Keyboard" (toolbar toggle; Device ▸ Keyboard ▸ Keyboard Capture
for visionOS) routes the Mac's keystrokes, including most shortcuts, to the
device. While on, a notice "Capturing Keyboard" / "Hold Escape to cancel"
is shown; holding Escape ends it.

### 4.7 Resize mode (iPhone, apps built with the iOS 27 SDK)

"Enter resize mode" hides the frame, Home and Rotate; the screen shows with
rounded corners and a short grab bar centred on each of its four sides;
dragging a bar resizes the app's screen, or the user types a size in the
"W × H" field below; the size snaps to the nearest valid size; "Exit resize
mode" restores. **Ycode decision**: not built until Ycode's guest supports
resizable scenes; the toggle is omitted.

## 5. Sidebar

### 5.1 Content and sections

- Lists the simulators added in Device Hub or used as run destinations
  (Ycode: every simulator in Ycode's device set) and paired physical
  devices.
- Grouped by availability: **"Available"** then **"Unavailable"**
  (disconnected or unsupported devices). Each section header is a small
  secondary-text label that collapses and expands the section when clicked;
  the collapsed state persists.
- Search field at the top (x 10–230, 28 tall, placeholder "Search", clear
  button at its right end) filters by name as you type. No match: a
  magnifying-glass symbol and "No Results for “<text>”" with "Check the
  spelling or try a new search." centred in the sidebar.

### 5.2 Rows

- Row 46 tall, content inset 10 from both sides of the 240-point sidebar:
  - a 32-point circle with the device-class glyph (phone, tablet, watch,
    TV, headset). **Running or connected: the glyph in colour with a lit
    screen on a white disc. Not running or not connected: the same glyph
    in grey on a grey disc.** No textual state badge.
  - name (body text, truncated at the tail) over a subtitle in secondary
    text: "Simulator" for simulators, the model name ("iPhone 12 Pro Max")
    for physical devices;
  - the OS version, major.minor, right-aligned in secondary text, 16 from
    the sidebar's right edge.
- Selection: a rounded rectangle with the content inset; accent-coloured
  while the sidebar has focus, neutral grey otherwise. Several rows can be
  selected (§4.1); double-click opens compact windows.
- **Context menu** (Control-click): Start / Shut Down / Restart for
  simulators, Remove (with "Removing these devices will make them
  unavailable as run destinations in Xcode."), Unpair and Stop Screen
  Sharing for physical devices, pairing an iPhone simulator with a watch
  simulator. Full order: OPEN Q6. File ▸ Rename… renames the selected
  device.

### 5.3 Filter and sort

The Filter control opens a menu: **All Devices** (default, checked),
**Simulators**, **Physical Devices**, a separator, **Sort By ▸** (options:
OPEN Q10). In Apple's screenshots the Filter button is drawn filled while
its menu is open or a filter applies.

## 6. Inspector

280 wide, its own tab capsule in the toolbar over it (§3 item 11). Order:

1. **Settings** (sliders symbol): the boxes of `simulator-features.md`
   §7.1. Rows are 42 tall plus a 1-point separator (round 3, §11.3;
   formerly given as 32–36), with a leading symbol, the label, and the
   control at the trailing edge (pop-ups show the value with a small
   up/down chevron; switches; sliders with tick marks); the rows of a box
   share one rounded group background with inset separators; boxes are
   about 10 apart. tvOS shows Appearance, Increase Contrast, VoiceOver and
   Location only. visionOS adds a **Simulated Scenes** row whose button
   opens a popover titled "Simulated Scenes" with a two-column grid of
   scene thumbnails and names (`visionos.md`). Not running: "Start the
   simulator to customize behavior and appearance."
2. **Reports** (document symbol): the device's diagnostic reports
   (crashes, spins and others), Show in Finder, and a sysdiagnose action.
   Empty: "No Diagnostic Reports" / "No Crash Reports".
3. **Info** ("i" symbol): a three-segment control across the top, **Info
   · Apps · Profiles**.
   - Info: key-value rows in rounded group boxes, label leading and value
     trailing in secondary text: Name, OS; then Capacity, ECID, Model,
     Serial Number, UDID (under "Hardware Properties"), and for simulators
     their own properties. A centred **Edit Visibility** button below lets
     the user choose the rows (Done to finish).
   - Apps: a list of installed apps (icon, name, bundle identifier
     truncated at the head, version trailing), "+" and "−" buttons below
     it, and at the bottom of the inspector a "Filter" search field with a
     pop-up ("Developer"; also "All Apps", "App Clips", …). App data
     containers can be downloaded and replaced.
   - Profiles: configuration and provisioning profiles; drop a profile on
     the list to install it.

## 7. Menus and shortcuts

Menu bar: Device Hub, File, Edit, View, Device, Controls, Window, Help.

- File: New Simulator ▸ (iPhone…, iPad…, Apple Watch…, Apple Vision Pro…,
  Apple TV…), Pair Nearby Device…, New Tab, New Window, Rename…, Close,
  Close All.
- Edit: the standard items, then Use Shared Clipboard, Get Clipboard,
  Send Clipboard (host ↔ device pasteboard).
- View: Show Tab Bar, Show All Tabs, Filter, Hide Sidebar, Inspectors ▸
  (Settings, Reports, Info, Hide Inspector), Zoom In, Zoom Out, Zoom to
  Fit, Physical Size, Enter Full Screen; Show Bezels / Hide Bezels when a
  device with a frame is shown.
- Device: **Start** (not running) or **Restart** (running), Shut Down,
  Force Shut Down, Accessibility ▸, Appearance ▸, Battery ▸ (100%, 75%,
  50%, 25%), Face ID ▸ / Touch ID ▸ / Optic ID ▸ (each: Enrolled,
  Authorized with …, Unauthorized with …), Location ▸, Orientation ▸, Sound
  ▸, Enter Resize Mode, Keyboard ▸, Slow Animations, Pair Apple Watch…,
  Reset Content and Settings… (Apple's instructions shut the device down first). Items appear
  only for devices that support them (`simulator-features.md` §7.1 for
  the submenus not listed here).
- Controls: Home, Lock, Siri, App Switcher, Action Button, Rotate Left,
  Rotate Right, Shake, Screenshot, Record Screen / Stop Recording.
- Window: standard items and tab items, then one item per window.
- Help: Send Device Hub Feedback, Device Hub Help.

Key equivalents: **Screenshot ⇧⌘S** (stated by Apple). All others are
OPEN (Q9 in `simulator-features.md`). Public feedback notes that ⌘W did
not close the window in the first seeds. **Ycode decision** for the rest,
until observed: keep Ycode's current ones (⇧⌘H Home, ⌘L Lock, ⌘← / ⌘→
rotate, ⌥⌘↑ / ⌥⌘↓ volume) and move Screenshot from ⌘S to ⇧⌘S.

## 8. Look

- Toolbar: unified style, no bar background or separator; every item is a
  glass capsule or circle, grouped as in §3 (`liquid-glass.md` §1, §2.2:
  toolbar item groups, tracking separators over the sidebar and the
  inspector). The title and subtitle are the system's toolbar title and
  subtitle.
- Split layout: a sidebar with the system sidebar background that runs to
  the window's top edge, a content area with the plain window background,
  an inspector area with the same background kind as the sidebar and a
  one-point divider. No floating panels, no inset cards around areas.
- Canvas: plain content background in both appearances; the device
  controls are glass shapes floating over it (glass, not a bar).
- Sidebar list: standard sidebar list style; section headers in small
  secondary text; rows as §5.2.
- Inspector: grouped-form style (rounded group boxes, inset separators,
  leading symbols); segmented control for Info · Apps · Profiles.
- Text: title in the toolbar's title style (about 13, semibold), subtitle
  smaller in secondary colour; row name in body size, subtitle and version
  in small secondary text; empty-state messages in secondary text.
- Symbol names: Ycode picks public SF Symbols that match the descriptions
  (**Ycode decision**; the reference's own symbol names were not read).

## 9. What Ycode must change (priority order)

Ycode today: `ycode-sim-viewer` is a separate titled window ("Ycode
Simulator Viewer") with the stream filling the content, a footer of small
push buttons (Home, Lock, Vol +, Vol −, Rotate, Screenshot), a fold bar
(segmented Closed / Half Open / Open Flat, an always-visible hinge slider,
Rotate Left / Right) and a status line (phase, fps, KB/s, latency); menus
App, File (Save Screenshot ⌘S, Close), Device (Home, Lock, Volume, Rotate,
Fold ▸, Refresh Display), Window (Half Size ⌘1, Point Accurate ⌘2, Pixel
Accurate ⌘3). The IDE's Devices and Simulators window (`devices.md`) is a
Devices / Simulators switch, a table and key-value details, read-only,
with fold controls under the details. (FEAT-IMPL is adding feature menus
and Devices controls at the same time; coordinate file ownership.)

1. **Compact device window** replaces the viewer window (§2.2): unified
   toolbar with device name and OS as title and subtitle, the Expand │
   More Actions capsule, the device centred, glass device-control row at
   the bottom (Home, Screenshot, Record │ Rotate), window aspect following
   the device and its orientation, window size = scale. Remove the push
   buttons and the footer.
2. **Hub window** replaces the Devices and Simulators window, opened by
   "Manage Devices…" (⇧⌘2) (§2.1, §3, §5, §6): sidebar with the Available /
   Unavailable sections and rows of §5.2 (coloured glyph = running,
   grey = not), search and Filter menu; canvas showing the selected
   device's live screen, or its status view with **Start**; inspector with
   Settings / Reports / Info. The Devices / Simulators switch becomes the
   Filter menu (All Devices, Simulators, Physical Devices). "Open in New
   Window" and "Expand" move a device between the two window kinds.
3. **iPhone Duo controls** (§4.4): the three pose buttons (Closed,
   Partially Open, Open) in the capsule after Rotate; Option-drag shows the
   hinge slider; drop the always-visible slider and segmented control.
   Rename Ycode's "Half Open" / "Open Flat" to the reference's "Partially
   Open" / "Open" in the controls (`foldable.md` §4 names).
4. **Device frame** (§4.3): Ycode-drawn frame per device type (screen
   size, corner radius, button positions from the device type), clickable
   buttons, View ▸ Show / Hide Bezels; Duo pose view; no frame for
   visionOS.
5. **Zoom** (§4.2): toolbar segments Zoom Out, Zoom to Fit (default),
   Actual (physical) Size, Zoom In and the View-menu items; retire Half
   Size / Point Accurate / Pixel Accurate (keep pixel-accurate as a Ycode
   extra only if wanted).
6. **Menus** (§7): Device and Controls menus with the reference's items
   and order, contextual to the device; Screenshot ⇧⌘S; Record Screen /
   Stop Recording; Start / Restart / Shut Down / Force Shut Down; Edit's
   clipboard items when Ycode syncs the pasteboard.
7. **Rotation** (§4.4): one Rotate control (click left, Option-click
   right) instead of two buttons; the frame and compact window turn.
8. **Screenshot and recording feedback** (§4.4): save to the Desktop (or
   the configured location), show "Screenshot Saved"; Record toggles to
   Stop and names the file "Screen Recording <device> <time>". Recording
   is new work for Ycode's stream.
9. **Status line**: Device Hub has none. Move fps / KB/s / latency to a
   debug option (for example under More Actions); keep boot progress in
   the canvas status view instead.
10. **Keyboard capture** toggle with the "Capturing Keyboard" / "Hold
    Escape to cancel" notice (§4.6); today Ycode forwards non-⌘ keys
    whenever the screen has focus.
11. **Scrolling** (§4.5): the reference sends scroll events, not a drag;
    Ycode keeps its scroll-as-drag until its guest path can deliver scroll
    events. Ycode's Option-drag two-finger gestures stay as a **Ycode
    extension** (the reference has none).
12. **Empty and error states** (§4.1, §5.1): "No Selection", "Multiple
    Devices Selected", "No Results for “…”", "Start the simulator to
    customize behavior and appearance.", connection problems in the canvas
    instead of the status line.
13. **Inspector** content: Settings per `simulator-features.md` §6/§7;
    Info rows with Edit Visibility; Apps / Profiles / Reports later.
14. **Persistence** (§2.1): selection, tab, sub-tab, collapsed sections,
    sidebar visibility, window frames, in Ycode's own preferences domain.
15. Resize mode (§4.7) and physical-device pairing: not planned.

## 10. Open questions

- Q1. What the canvas shows while a simulator boots (progress bar,
  spinner, the Apple-logo screen, text), and whether Start becomes a
  progress state. **Ycode decision** (I.6): the device's picture with a
  spinner in place of Start, then the frame with "Starting… N s" on its
  screen until the first picture.
- Q2. Device controls and frames for Apple Watch and Apple TV (labels,
  symbols). **Ycode decision** (I.6): not built; Ycode has no watch or TV
  simulator, and Add Device lists them disabled. *Apple Watch, Ycode
  decision (WATCH-DISPLAY, `watchos.md` §11.3):* Ycode's watch frame (a
  16-point band, the Digital Crown as a ridged cylinder and the side
  button as a long bar on the right edge, the Action button on the left
  of an Ultra) and the control row [Screenshot · Record]; the crown and
  side button on the frame are the watch's Home and Sleep/Wake until the
  watch's input round (`watchos.md` W3). Apple TV: still open.
- Q3. Whether a Settings window exists (no menu item seen) and its layout.
  **Ycode decision** (I.6): none; Capture Keyboard is the toolbar toggle,
  and devices started in the hub are shut down when Ycode quits.
- Q4. Whether clicking the selected inspector tab hides the inspector.
  **Ycode decision** (I.6): no; choosing a tab shows a collapsed inspector.
- Q5. Whether Expand closes the compact window or opens the hub beside it;
  how many compact windows a device can have. **Ycode decision** (I.6):
  Expand brings the hub forward with the device selected and closes the
  compact window; one compact window per device.
- Q6. Exact items and order of the More Actions menu and the sidebar
  context menu. **Ycode decision** (I.6).
- Q7. Zoom step sizes and limits; the margin used by Zoom to Fit.
  **Ycode decision** (I.4): steps ¼, ⅓, ½, ⅔, ¾, 1, 1¼, 1½, 2, 3, 4;
  margin 24 points.
- Q8. The rotation animation (duration, whether the frame spins or
  cross-fades). **Ycode decision** (I.6): none; the frame is redrawn turned
  and the compact window takes its new shape at once.
- Q9. How "Screenshot Saved" is presented (banner over the canvas, a
  system notification, a flash); the Record button's recording state.
  **Ycode decision** (I.5): a glass banner over the canvas for 2 s; Record
  shows a red stop symbol while recording.
- Q10. Sort By options and the default sort. **Ycode decision** (I.3):
  Name and OS Version; by default none (Ycode's own order).
- Q11. Key equivalents other than Screenshot. **Ycode decision** (I.5).
- Q12. How the Duo slider appears and what it shows (angle text?).
  **Ycode decision** (I.4): a glass capsule over the control row with a
  slider and the angle ("90°"); the hinge sweeps on release.
- Q13. The full Orientation submenu. **Ycode decision** (I.5): Portrait,
  Portrait Upside Down, Landscape Left, Landscape Right, Face Up, Face
  Down.

## 11. Council round 3 measurements (2026-11-05)

One Retina still of the hub window, **1100 × 800**, sidebar hidden, an
iPhone Duo simulator (iOS 27.1) running at its Home screen, the Settings
inspector shown, active, light. Values in points from the window's
top-left corner. Checklist rows 65–67 in `fidelity-council.md`. The Duo's
frame is a foldable's, so frame proportions do not carry over to a classic
iPhone; the layout rules do.

### 11.1 The floating control capsules (§4.4, measured)

| Element | Value |
|---|---|
| Placement | **floating at the bottom of the canvas**, not under the device: the pair's bottom edge **8 above the window's bottom edge** (y 792 of 800), the pair **centred on the canvas** (its centre x 410 of the 820.5-wide canvas) |
| Capsule 1 | Home · Screenshot · Record; x **279.5–387.5 (108 wide)** |
| Capsule 2 | Rotate │ the three Duo poses; x **395–540.5 (145.5 wide)** |
| Gap | **7.5** between the capsules |
| Height | **36.5** (y 755.5–792) |
| Material | light glass: fill #FAFAFA–#FDFCFC over the white canvas, a faint rim (#EBEBEB at the top edge, #E7E7E7 at the bottom), a soft shadow; fully rounded ends |
| Glyphs | black (#000000), about 12–15 wide; centres on a **34-point pitch**, the first 20 from the capsule's left edge (capsule 1: x 299.5, 334, 367.5; capsule 2: Rotate 415.5, then the poses 452.5, 486, 520.5) |
| Divider | 1 point, #E9E9E9, between Rotate and the poses (x 434) |
| Current pose | its glyph drawn in the accent colour (#007AFF outline, light accent fill #BFDDFE); the other poses black outlines with a grey (#BEBEBE) fill |

Symbols in words: Home a 3 × 3 grid of dots; Screenshot a camera inside a
viewfinder frame; Record a dot in a ring; Rotate a square with a curved
arrow at two corners; the poses a closed phone, an open book seen from
above, and a flat tablet.

### 11.2 The device frame's position and scale

| Element | Reference | Ycode now |
|---|---|---|
| Canvas | x 0–820.5 (the inspector starts at 820.5), y 52 (toolbar bottom) to 800 | the same |
| Frame's centre | x **411.5**, y **402.75**: centred horizontally on the canvas and **vertically in the space between the toolbar's bottom (52) and the capsules' top (755.5)** | x 409.5, y 316: high in the canvas |
| Frame size at Zoom to Fit | the Duo frame **274 × 379.5**: 54 % of the 703.5-point free height, 33 % of the width. Zoom to Fit was the selected zoom segment. Fit therefore does **not** enlarge the device to fill the canvas here. | a generic phone outline 213 × 463 (66 % of the height) |
| Label under the device | **none** | the device's name and "iOS 27.1" drawn under the frame (y 557–567 for the OS) |

The scale rule at Zoom to Fit is not settled (§11.4). Until it is, Ycode
should draw the frame at its point size (one device point to one Mac
point) and shrink it only when it does not fit between the toolbar and the
capsules with a margin.

### 11.3 The Settings inspector's grouping (§6, measured)

| Element | Value |
|---|---|
| Inspector | x 820.5–1100 (279.5 wide), fill #EDEDEE |
| Cards | x **830–1090** (10 inset each side, 260 wide), fill **#E6E6E7**, corner radius about 12, no border; **10 apart** vertically; the first card's top at y 60 |
| Rows | **42 tall + a 1-point separator** (43 pitch), not 32–36 as §6 had it. Separators #DCDCDD, inset to the label column |
| Row parts | a symbol (13 wide, from x 843.5: 13.5 inside the card), the label from x 868 (38 inside the card), #000000, regular; the trailing control: a pop-up's value ends 18 before its up/down chevron, which ends 20 inside the card (x 1070); a switch ends 13 inside (x 1077); sliders span about x 869–977 of the row's trailing part with tick marks |
| Grouping (iOS) | card 1: Appearance (pop-up), Liquid Glass (slider), Color Filter (pop-up), Text Size (slider), Reduce Motion, Increase Contrast, Show Borders, Reduce Transparency, VoiceOver (switches) — 9 rows, y 60–446; card 2: Location (pop-up), y 456–498; card 3: Sound (slider), Output (pop-up), Input (pop-up), y 508–636 |

**Ycode now:** no cards; the inspector shows only the text that no
settings are available, in #878788 at the top (x 832.5, y 65–107), with a
full-height scroll track at the right (x 1086–1097). When Ycode cannot
offer a setting it should still draw the cards, with the rows disabled,
or one card holding the message; the empty scroll track should not show.

### 11.4 Toolbar differences seen

- The reference shows, left to right: the window buttons, the sidebar
  toggle, the title and subtitle, a capsule holding Capture Keyboard and
  the resize-mode toggle, the four zoom segments (Zoom to Fit selected),
  a capsule holding Open in New Window and More Actions, then the
  inspector tabs over the inspector (§3). With the sidebar hidden, **Add
  Device and Filter are hidden too**.
- Ycode adds a "+" circle left of the sidebar toggle with the sidebar
  hidden, lacks the resize-mode toggle beside Capture Keyboard, shows a
  "»" overflow circle after More Actions (the items should fit at 1100),
  and draws the inspector's "i" tab inside a circle.

### 11.5 Not settled by round 3

- The Zoom to Fit scale rule (cap at the point size, physical size, or a
  fixed margin). Capture an iPhone 17-class device and a large iPad at
  Zoom to Fit in two window sizes.
- Rotation: neither app rotated in round 3, so the landscape layout and
  the turning animation (§10 Q8) are still open.
- The capsules' pressed and hover states, and the Record button's
  recording state.
- Whether the capsules stay at the canvas bottom in the compact window.

## 12. Council round 4 (2026-11-06)

One Retina still of the hub window, 1100 × 800, sidebar hidden, the
iPhone Duo (iOS 27.1) at its Home screen with the Settings inspector,
active, **dark appearance**; Ycode `45c676aa` showed the same simctl
device, which it does not operate (its simulators run on the remote
host), as a generic outline. Title, subtitle, the three toolbar groups
(within about 4 points) and the inspector's width match. Checklist rows
104–105 in `fidelity-council.md`.

### 12.1 The control capsules in dark (confirms §11.1)

| Element | Reference | Ycode now |
|---|---|---|
| Capsule 1 (Home · Screenshot · Record) | x **279–388** (109), y 756–792 (36) | none |
| Capsule 2 (Rotate │ three poses) | x **395–541** (146), y 756–792 | none |
| Gap, position | 7 apart; bottom **8 above the window's bottom** (y 792 of 800); the pair centred on the canvas (centre x 410 of x 0–820) | — |
| Material | fill **#3B3B3D** over the canvas #1E1E1F; a 0.5-point lighter rim (#79797C at the very top and bottom edges, #5F5F60 just inside); fully rounded ends | — |
| Glyphs | **white**; centres x 299.8, 333.8, 367.5 (capsule 1) and 415.5 (Rotate), the poses 452.8, 486.5, 520.5: the 34-point pitch of §11.1 | — |
| Divider | 1 point, **#505052**, x 434, y 769–784 (15 tall), between Rotate and the poses | — |
| Current pose | its glyph in the accent colour (#007AFF) | — |

Round 3's values (108 and 145.5 wide, 36.5 tall, 7.5 apart) hold within
a point; the dark material is new.

**Why Ycode shows none.** I.13 (Row 67) draws "its picture alone" for a
simulator Ycode does not operate, and its control capsules only for its
own devices; the captured device was such a simulator. So the absence is
by design, and the council could not see whether the capsules appear for
a booted Ycode simulator. Questions for the implementer:
1. Confirm, with a booted Ycode simulator in the hub window, that both
   capsules show at the place above.
2. Decide whether a device Ycode does not operate should still get the
   capsules with every control disabled, so that the canvas keeps the
   reference's layout (the device centred between the toolbar and the
   capsules' top). The reference was only captured with a running
   device, so it does not settle what it shows for one it cannot drive.

### 12.2 The toolbar's enabled states

| Button | Reference | Ycode now |
|---|---|---|
| Two diagonal arrows pointing inward (§11.4's Open in New Window, the compact window) | **enabled**: glyph #E1E1E1 | **disabled**: #6F6F71 |
| More Actions ("…") | enabled, #E1E1E1 | enabled, #FFFFFF |
| Capture Keyboard | enabled, #E1E1E1 | enabled, #FFFFFF |
| The resize-mode toggle beside it | disabled, #6C6C6E | disabled, #6F6F71 (its glyph differs; Ycode keeps its own drawing) |

Target: enable the compact-window button whenever the window shows a
device. Enabled toolbar glyphs are #E1E1E1 in the reference, a little
below Ycode's pure white.

## 13. Council round 5 (2026-11-06): the second capsule for a foldable

The same still as round 4 (1100 × 800, sidebar hidden, the iPhone Duo on
iOS 27.1 at its Home screen, dark, 2x); Ycode `a1f82372` showed the same
simctl device, which it does not operate, now with its capsules drawn
disabled (I.14). Both device pictures are centred (the pair's centre x 410
in both; a judge's "125 points to the right" is not borne out). Checklist
rows 131–132 in `fidelity-council.md`.

### 13.1 The two capsules, measured

| | Reference | Ycode now |
|---|---|---|
| Capsule 1 | Home · Screenshot · Record, x **279–388** (109), y **756–792** (36) | x 332–440 (108), y 756–792; glyphs grey #9E9E9F (disabled) |
| Capsule 2 | **Rotate │ three posture buttons**, x **395–541** (146), y 756–792 | **Rotate only**: x 448–488 (40 × 36) |
| Gap, centre | 7 apart; the pair centred on x 410 | 7.5 apart; centred on x 410 |
| Fill | #3B3B3D–#3C3C3D, rim as §12.1 | the same |

Capsule 2, left to right (glyph ink boxes; centres on §11.1's 34-point
pitch after the divider):

| Item | Box | Centre x | Look (in words; Ycode draws its own) |
|---|---|---|---|
| Rotate | x 406–425, y 763.5–785 (19 × 21.5) | 415.5 (20.5 from the capsule's left end) | a square outline with a **curved arrow at two opposite corners**: one over the top-left corner pointing right, one under the bottom-right corner pointing left; white |
| Divider | x 433.5–434.5, y 764–784 | 434 | 1 point, #505051 |
| Posture 1, closed (current) | x 447.5–458, y 767.5–781 (10.5 × 13.5) | 452.75 | a narrow upright phone outline with a small dot near its top-right corner, **accent #007AFF outline, dark blue fill #2D4B6D** (the current posture) |
| Posture 2, half open | x 478.5–494.5 (16 × 13.5) | 486.5 | an open book seen from above: a wide outline whose top and bottom edges dip toward the middle; white outline, grey fill #6C6C6D |
| Posture 3, flat | x 512–529 (17 × 13.5) | 520.5 | a wide rounded rectangle with a short bar near its bottom edge (a tablet laid flat); white outline, grey fill #6C6C6D |

The last centre is 20.5 from the capsule's right end. Capsule 1's glyph
centres: 299.75, 333.75, 367.5 (Home 12.5 × 12.5, Screenshot 14.5 × 14.5,
Record 15 × 15).

**Target.** For a **foldable** device type the second capsule always
holds Rotate, the divider and the three posture buttons (146 wide), the
current posture in the accent colour; for other iPhones and iPads it
holds Rotate alone. A device Ycode does not operate keeps this layout
with every control disabled (I.14's choice), so the capsules do not
change width between a running and a non-operated device of the same
type. Ycode's Rotate glyph (a square with one arrow at its top-right)
should show the two opposite arrows.

### 13.2 Not settled by round 5

- The capsule's content for other device kinds (a classic iPhone, an
  iPad, a watch) in the same window: only the foldable was captured.
- The posture buttons' order when the device is rotated, and whether the
  current posture follows a posture change made from the Device menu.

## 14. Council round 6 (2026-11-07): the device's scale at Zoom to Fit

One Retina still of each window, **1100 × 800**, sidebar hidden, the
Settings inspector shown (x 820.5–1100), **light** appearance, the window
key. The device was a new iPhone Duo (iOS 27.1) at its Home screen, in
its closed posture (the cover display, **466 × 678 points**,
`foldable.md`). Ycode `0f1408a4` showed the same simctl device, which it
does not operate, with a black screen and its capsules disabled. Values
in window points, half-point precision. Checklist rows 154–156 in
`fidelity-council.md`. The council's top finding this round; the
capsules, toolbar, title and inspector layout match within a point.

### 14.1 Which zoom segment was selected

Both windows had the **second of the four zoom segments** selected:
Zoom to Fit (§4.2, §11.4). A judge read it as Actual Size; the selected
glyph is the magnifier holding four small arrowheads pointing outward
(Zoom to Fit), and the third segment, the magnifier holding a "1", was
not selected. Ycode's Zoom to Fit glyph is a magnifier holding one
diagonal two-headed arrow; draw four outward arrowheads instead (Ycode's
own drawing).

### 14.2 The frame and the screen, measured

| | Reference | Ycode now |
|---|---|---|
| Screen (the cover display's picture) | x **289–537**, y **224–584**: **248 × 360** | x 195–626.5, y 90–717.5: 431.5 × 627.5 |
| Scale (screen points per device point) | **0.532** across, **0.531** down: about **0.53** | **0.926** |
| Frame, outer box (with the button bars) | x **274.5–548.5**, y **213–592.5**: 274 × 379.5 | x 180.5–640.5, y 78–729.5: 460 × 651.5 |
| Frame band (top, right, bottom) | **8.5**: 4.5 of black (#000000) next to the screen, then about 4 of mid grey (#505050–#6F6F6F) outside it | 11.5: a 1-point grey rim (#525252) outside 10.5 of near-black #121212 |
| Frame band, hinge side (left, closed posture) | **14.5**: 4.5 of black, then a **10-point grey step** (#444344–#575755), the folded half's edge seen behind the cover, running from y 221 to 587 | 11.5, like the other sides |
| Button bars | **two on the top edge** near the middle, x 401–435.5 and 444–478.5 (34.5 long, 8.5 apart), 2.5 high above the band (y 213–215.5); **one on the right edge**, x 545.5–548.5, y 323.5–383 (59.5 long). None on the left (hinge) edge | three bars on the left edge (y 186–215.5, 238–293.5, 309.5–365) and one on the right (y 254–332.5) |
| Centre | x **411.5**, y **402.75** | x 410.5, y 403.75 |
| Gap to the toolbar's bottom (52) and to the capsules' top (755.5) | **161** above, **163** below | 26 above, 26 below |

In device points the reference's band is about 16 (8.5 ÷ 0.531), its
hinge-side step about 19, the top bars about 65 long and 16 apart, the
right bar about 112 long, starting about 208 below the frame's top. The
1.7 the council quoted is the ratio of the scales (0.926 ÷ 0.531 = 1.74).

**What Ycode does now.** I.13's interim rule (§11.2: one device point to
one Mac point, shrunk only to fit between the toolbar and the capsules
with a margin) shrinks the 678-point screen to the free height minus 26
above and below, so the frame fills 93 % of the free height. The
reference fills 54 %.

### 14.3 The scale rule: what the captures settle

- **Settled.** At Zoom to Fit in the **1100 × 800** window, sidebar
  hidden, inspector shown, the reference draws the Duo's cover at about
  **0.53** of its point size and centres the frame between the toolbar
  and the capsules. Rounds 3, 4, 5 and 6 measured the same box (274 ×
  379.5) in this window in both appearances; it is not an effect of the
  appearance or the build.
- **Not settled: whether the scale follows the window size.** Every
  round captured the one window size, so the captures cannot tell a
  fixed scale from a fit with a large margin. 0.53 is not a fraction the
  candidates explain: fitting the frame to the free height would give
  about 0.93 with Ycode's 26-point margins and nearly 1 without; the device's physical size on this display would give
  about 0.83 (127 Mac points per inch against the device's 153 points
  per inch); fitting the open posture's inner display (669 × 951 points)
  to the free height would give about 0.71. §4.2 (level 1) says Zoom to
  Fit rescales with the window, which a fixed scale would contradict.

**Target until a second window size is captured.** At Zoom to Fit, scale
the device so that **the frame fills 54 % of the free height** (the
toolbar's bottom to the capsules' top: 379.5 of 703.5 here) **and at
most 33 % of the canvas width** (274 of 820.5), whichever is smaller,
and centre it in that space. In the captured window this gives the
reference's 0.53 exactly, and it rescales with the window as §4.2
requires. Draw the band at about 16 device points (8.5 Mac points at this
scale) in two tones (black inside, mid grey outside), the hinge-side step
for a foldable's closed posture, and the button bars where the reference
draws them for the cover (Ycode's own drawing; the places are the
observed layout).

Zoom In and Zoom Out step from this scale; Actual Size stays §4.2's
physical size. The open and half-open postures, a classic iPhone and an
iPad were not captured, so the 54 % / 33 % rule is extrapolated for them.

### 14.4 Not settled by round 6

- The scale rule (§14.3): capture the same device at Zoom to Fit in a
  second window size (for example 1400 × 1000) and with the inspector
  hidden, and a classic iPhone and an iPad in the 1100 × 800 window.
- The open posture's frame and scale (the posture buttons were not
  pressed).
- What the reference shows for a device it cannot drive (both rounds
  showed a running device in the reference).

## 15. Council round 7 (2026-11-08): every device at Zoom to Fit, the iPad's outline, the subtitle, the glyphs

Round 7 answered §14.4: the same window at **two sizes** (1100 × 800 and
1400 × 900), with the inspector shown and hidden, and **three devices**:
the iPhone Duo (iOS 27.1, closed posture; cover display 466 × 678
points), an **iPhone 17** (iOS 27.2; screen 402 × 874 points) and an
**iPad Air 11-inch (M4)** (iOS 27.2; screen 820 × 1180 points, portrait).
Zoom to Fit was pressed in every step from 02. Retina stills, sidebar
hidden, the system in **Dark**, both windows key. Ycode `0afb3bd7` showed
the same devices with a black screen (it does not run them on this Mac).
Values in window points (half-point precision); "dp" is a device point.
Checklist rows 170–175 in `fidelity-council.md`. The judges scored the
classic iPhone 5.6–5.9 and the iPad 4.2–4.3 (the lowest steps of the
round); the Duo steps now average 8.6.

Device Hub's View ▸ Inspectors menu offers no Show item once the
inspector is hidden, so its inspector stayed hidden in steps 06 and 08
while Ycode's came back. That is the capture, not a difference: compare
steps 07 and 09 (hidden in both) for the classic iPhone and the iPad.
Device Hub's canvas is the whole window behind a glass toolbar (no line
under the toolbar); the toolbar's capsules span y 8–44 and the bottom
capsules start **44 above the window's bottom** (y 756 at 800, 856 at
900).

### 15.1 The device's box at Zoom to Fit, measured

The body is the device's outline (outer edge of the frame); the
silhouette adds the buttons that stand out of it on the top or bottom
edge. Screen boxes are the wallpaper's edges.

| Step | Device, window | Reference: body | Reference: screen (scale) | Ycode now: body |
|---|---|---|---|---|
| 02 | Duo, 1100 × 800, inspector shown | x 274.5–548.5, y 213–592.5: **274 × 379.5** | 248.5 × 360 (**0.531**) | 273.5 × 379.5 (match) |
| 05 | Duo, 1100 × 800, inspector hidden | x 414.5–688.5: 274 × 379.5 | the same | 273.5 × 379.5 (match) |
| 03 | Duo, 1400 × 900, inspector shown | 314 × **435**, y 235–670 | 285 × 412.5 (**0.608**) | 312 × 433.5 (match within 2) |
| 04 | Duo, 1400 × 900, inspector hidden | 314 × 435, x 544.5–858.5 | the same | 312 × 433.5 (match within 2) |
| 06 | iPhone 17, 1100 × 800 | x 387.5–712, y 67–741.5: **324.5 × 674.5** | x 401–699, y 81–727.5: 298 × 646.5 (**0.740**) | x 319–501, y 214–594: **182 × 380** (0.56 of the reference) |
| 07 | iPhone 17, 1400 × 900, inspector hidden | x 514–885.5, y 68–840.5: **371.5 × 772.5** | x 529.5–870.5, y 83.5–824.5: 341 × 741 (**0.848**) | x 594–804, y 237–671: **210 × 434** (0.56) |
| 08 | iPad Air, 1100 × 800 | x 307.5–793, y 68.5–739.5: **485.5 × 671**; top button to y 66.5 | x 338.5–762, y 99.5–708.5: 423.5 × 609 (**0.516**) | the **iPhone 17's outline**: 182 × 380 |
| 09 | iPad Air, 1400 × 900, inspector hidden | x 422–978, y 69.5–838.5: **556 × 769**; top button to y 67.5 | x 458–942.5, y 105.5–802.5: 484.5 × 697 (**0.591**) | the iPhone 17's outline: 210 × 434 |

Width over height of the body: iPhone 17 **0.481**, iPad Air **0.724**,
the Duo's closed body 0.722. Ycode's iPhone outline has the right
proportion (0.484) and its buttons in about the right places; it is only
too small. Ycode draws **every device at the Duo's height** (380 at
1100, 434 at 1400), and the iPad with the iPhone's outline.

### 15.2 The rule: fit the silhouette to the free height

Let **H** be the window's height and **F = H − 96** the free height: the
toolbar band (0–52: 8 + 36 + 8) and the capsule band (the last 44) taken
off. F is 704 at 800 and 804 at 900. In every captured case the device's
silhouette height in Mac points is

> **S = 0.98 F − 16**, that is, a margin of **8 + 1 % of F** above and
> below (15 at 704, 16 at 804),

so the scale is **s = S ÷ (the silhouette's height in device points)**.

| Device | Silhouette height (dp) | s at F = 704 (S 673.9) | measured | s at F = 804 (S 771.9) | measured |
|---|---|---|---|---|---|
| iPhone 17 | body **911.5** (no button on the top or bottom edge) | 0.7393 | 0.7397 | 0.8469 | 0.8478 |
| iPad Air 11 (portrait) | body 1300 + the top button **4** = **1304** | 0.5168 | 0.5161 | 0.5920 | 0.5907 |
| iPhone Duo (closed) | **1269** (the box Device Hub reserves for the Duo; its closed body is 714.7) | 0.531 | 0.531 | 0.6083 | 0.6084 |

Every case is within 0.2 % (half a Mac point). The Duo's 1269 is 1.78
times its closed body; by its size it is the box of a larger posture
(probably the open one, which was not captured), kept so that the scale
does not change when the posture changes. Ycode keeps the Duo as it is
now (it already matches) and fits every other device to its own
silhouette.

**Placement.** The silhouette is centred vertically between y 52 and
H − 44 (centre 404 at 800, 454 at 900; measured 404.25 and 454.25) and
horizontally in the canvas, the window's width less the inspector when
it is shown (the sidebar hidden): the iPhone 17 at x 549.75 and the iPad
at 550.25 in the 1100 window with the inspector hidden.

**Width.** No captured device was limited by the width (the widest, the
iPad at 1400, used 556 of 1400). Until a landscape iPad or a narrow
window is captured, Ycode also caps the silhouette's width at the
canvas's width less the same margin form (8 + 1 % of that width) on
each side, and takes the smaller scale (a Ycode decision).

**Replaces** §14.3's interim 54 %/33 % rule: that rule described only the
Duo, whose 1269-point box makes it look small.

Zoom In and Zoom Out step from this scale; Actual Size stays §4.2's.

### 15.3 The iPad's outline (step 08, 09)

Device Hub draws the iPad as a **tablet**, not a phone: a wide
rounded-rectangle body with an even, wide black border round a screen
with small corner radii.

| Part | Reference (1100 / 1400) | In device points |
|---|---|---|
| Body | 485.5 × 671 / 556 × 769, width 0.724 of the height | 940 × 1300 |
| Body corner | radius **42.6** / **49.9** (a circular fit, rms 0.1–0.5) | about **83** |
| Border, outside in | an anti-aliased edge (#222223, #373738); a **light line** about 1 point wide (#626263–#7B7C7B); a **#2C2C2C** band 2 / 2.5 wide; then **black** (#010101–#020202) 26.5 / 32 wide to the screen | light line about 2, grey band about 4, black about 51.5: **60** from the body's edge to the screen on every side |
| Screen | 423.5 × 609 / 484.5 × 697, inset **31 / 36** on all four sides | 820 × 1180 |
| Screen corner | radius **9.8–10.7** / **10.0–10.7** | about **18–20** |
| Top button | a bar on the **top edge** near the right corner, x 702.5–749.5 / 875–928, standing **2** above the body (y 66.5–68.5 at 1100) | about 91 long, ending 84 from the right edge, 4 high |
| Volume buttons | two bars on the **right edge** near the top, y 131–158 and 163–190 at 1100 (139.5–173.5 and 176.5–210.5 at 1400), drawn flush with the edge as a slightly lighter strip (they do not stand out) | about 52 long, 10 apart, starting 121 below the body's top |
| Home indicator, notch | none drawn on the frame (the screen's own content shows the system's indicator) | — |

**Target.** Draw the iPad Air with this anatomy (Ycode's own drawing,
the observed proportions), and give every device type its own outline
from its own metrics: the body size and corner, the border (light line,
grey band, black band) in device points, the screen's inset and corner,
and the buttons on their edges. The iPhone outline stays for iPhones;
the Duo stays as it is.

### 15.4 The iPhone 17's outline (steps 06, 07)

| Part | Reference (1100 / 1400) | In device points |
|---|---|---|
| Body | 324.5 × 674.5 / 371.5 × 772.5 | 438.5 × 911.5 |
| Body corner | radius **61.7** / **70.4** (circular fit, rms 0.8–0.9: the corner is a continuous curve, slightly squarer than a circle) | about **83** |
| Border, outside in | edge #222223, #2B2B2C, #3D3D3E; a **light line** about 1.5 wide (#565657, #7A7A7A, #818182, #404040); a **#2C2C2C** band 3 / 3.5 wide; #1B1A1B, #040404; **black** 7.5 / 8 to the screen | light line about 2, grey band about 4, black about 10–11: **18.25** to the screen |
| Screen | inset **13.5 / 15.5** on all sides | 402 × 874 |
| Screen corner | radius **47.0** / **53.6** | about **63.5** |
| Buttons, left edge | three bars standing **3.5** out: y 185–212, 230.5–279, 289–337.5 at 1100 | from 159.5, 36.5 long; from 220 and 299, 65.5 long each; 4.7 out |
| Buttons, right edge | one bar y 260.5–337 at 1100 | from 261.5, 103.5 long |

Ycode's iPhone outline is close to this (its buttons at 150, 223 and
322.5 dp on the left and 246 dp on the right, its band a single
#5E5E5E grey 3 wide then black); the targets are the scale (§15.2) and
the two-tone border with its light line.

### 15.5 Title, subtitle and toolbar glyphs (step 09; the same in 02–08)

| Item | Reference | Ycode now |
|---|---|---|
| Subtitle for the iPad | **"iPadOS 27.2"** | "iOS 27.2" |
| Subtitle for the iPhones | "iOS 27.2", "iOS 27.1" | the same |
| First toolbar capsule (keyboard, layout) | the keyboard glyph, then the **layout glyph: an outline rounded rectangle with a bar across its top and a narrow panel along its right side**, drawn **dimmed** (disabled for this device); **no separator** between the two | the keyboard glyph, a **separator**, then a **filled** grey rounded rectangle with a lighter rim |
| Fit-to-content glyph (third capsule, first item) | **two arrows on the rising diagonal** (bottom left to top right), each pointing **inward** to the centre | two arrows on the falling diagonal (top left to bottom right), pointing inward |
| Inspector capsule (settings, file, info) with the inspector **hidden** | no item drawn selected; a separator between each pair (two separators) | the settings item still drawn **selected** (a grey circle behind it) and no separator between it and the file item |
| The same with the inspector shown (02) | the settings item selected (a grey circle), one separator, between file and info | the same |

**Targets:** the OS name per device family in the subtitle (iPadOS for
an iPad; iOS for an iPhone; watchOS, tvOS, visionOS likewise); the
layout glyph's outline form and dimmed state; no separator inside the
first capsule; the fit glyph's arrows on the rising diagonal; with the
inspector hidden, no item selected and both separators shown. Ycode's
own drawings.

### 15.6 The bottom capsules: glyph contrast and shapes (steps 02, 09)

| Item | Reference | Ycode now |
|---|---|---|
| Glyph colour (Home, Screenshot, Record, Rotate, postures) | **#FFFFFF** on the capsule fill (luminance about 59–60) | **#9E9E9E** (drawn disabled: Ycode does not run the device on this Mac) |
| Home glyph | a 3 × 3 grid of small **rounded squares** | a 3 × 3 grid of circles |
| Rotate glyph | a square with **two small hooked arrows at two opposite corners** (top right, bottom left) | a square circled by two curved arrows |
| Duo, open-posture glyph (02) | a flat sheet whose top and bottom edges curve slightly (an unfolded panel), outlined | an open book |
| iPad (09) | Home, Screenshot, Record in one capsule; Rotate alone in a circle; no posture capsule | the same layout |

**Target:** draw the bottom glyphs at full contrast (#FFFFFF in dark)
whenever the device is shown, as Device Hub does for a running device;
show a disabled state only for a control that cannot act, and say why
in its tooltip (owner's rule 2 for a Ycode-only state). Ycode's own
drawings with the reference's shapes as above.

### 15.7 Not settled by round 7

- The Duo's 1269-dp box: which posture it is (press the posture buttons
  and capture the open posture at Zoom to Fit).
- Whether the width ever limits the fit (a landscape iPad; a 1100 × 800
  window with the inspector shown and an iPad).
- Device Hub's own drawing for a device it cannot drive (every round's
  devices were running in the reference).

## Ycode decisions (2026-11-17)

The owner asked that Device Hub be fully usable on macOS and on Linux, for
example to turn a simulator on from the hub. These decisions settle the
options of `parity-inventory.md` §4 item 2 for that goal; the rest of P-172
to P-175 stays with beta 9.

- **Ycode's own simulators** run, on both platforms, on a Linux simulator
  host: on macOS through the remote-simulator settings (Settings ▸
  Components ▸ Simulator Host), on Linux through the hosts paired over
  Ycode's link, a host on the same computer included. Their live screen
  shows in the hub's canvas, and the canvas's controls act on it.
- **The Mac's own simulators** are the ones Apple's public `xcrun simctl` lists. The hub now runs them, not only lists them.
  - **Start** boots the device with `simctl boot`, then opens the Mac's **simulator viewer** app.
  - **The viewer** is the first of these that Launch Services can find:
    1. Device Hub, bundle id `com.apple.dt.Devices`, inside the active developer folder's app bundle (`Contents/Applications`). Xcode 27 and later use it.
    2. Simulator, bundle id `com.apple.iphonesimulator`. Xcode 26 and earlier use it.
  - **Opening the viewer:** open Device Hub with its bundle id (`open -b com.apple.dt.Devices`). It lists the booted device as Booted, with no extra arguments. Open Simulator on the device (`open -a Simulator --args -CurrentDeviceUDID <udid>`).
  - **No viewer found:** the device stays booted, and the hub's banner says that no simulator viewer is installed and the device is running without a screen. It is not a start failure: the row shows Booted.
  - **Shut Down and Restart** use `simctl shutdown` and `simctl boot`.
  - **Erase All Content and Settings…** uses `simctl erase` on a shut-down device, behind the hub's existing confirmation.
  - **The canvas while a device runs:** the screen stays in the viewer. The canvas shows the device's picture with a glass capsule that names the device and its state, "Running in the simulator viewer", and a "Show in Viewer" button. The button opens the viewer again as above. This replaces the earlier notice that Ycode does not run the device.
  - **Screenshot** acts through `simctl io <udid> screenshot <file>`.
    - **A device with several screens** (iPhone Duo): simctl refuses with "Cannot choose between N displays. Specify one with --display:", followed by one line per screen, for example `--display=1  LCD (primary) 1398x2034`, and exits with code 22 ("Invalid argument").
    - **Then Ycode captures each listed screen** with `--display=<id>`.
    - **It keeps every picture that is not entirely black.** An off screen, such as the inner screen of a closed Duo, is a black picture.
    - **The saved files** are named as before, with the screen's name in parentheses before `.png` when more than one is kept.
    - **If every picture is black,** Ycode keeps the first listed screen's.
    - **The banner** says "Screenshot Saved", or "2 Screenshots Saved".
  - **Failure messages** read "Could not <action> the simulator: <simctl's last line>", where the action is a whole phrase, for example "take a screenshot of", "start", "shut down" or "erase".
  - **The other controls** are shown with a tooltip: "The simulator viewer has these controls."
  - **Names:** Ycode's UI names no Apple product beyond the device and runtime names simctl reports. "simulator viewer" is Ycode's own generic term.
  - **Correction, 2026-11-24:** this bullet first said Ycode opens the Simulator app. Xcode 27 ships no Simulator.app (see the top of this spec), so `open -a Simulator` fails there.
- **The hub opens with or without a workspace**, from Product ▸ Destination
  ▸ Manage Devices… and Ycode ▸ Open Developer Tool ▸ Device Hub, on both
  platforms. (There is no Window ▸ Devices and Simulators item: the
  reference has none, `devices.md`.)
- **macOS and Linux one to one, HIG and Liquid Glass for Ycode-only UI**
  still hold; the status capsule follows the hub's other glass capsules.
- **One stream per device.** The display stream takes one viewer at a time.
  On Linux, Run's device window (`ycode-sim-viewer`) and the hub's canvas
  each connect on their own; the newer one takes the display and the other
  shows "Another viewer has this device" with Take Back. On macOS the hub
  and the compact window share one session per device, as before.

## I. Ycode implementation (HUB-UI, 2026-10-28)

Clean-room work from this spec, `simulator-features.md` §7 and its
"Ycode implementation", `foldable.md` §4 and §10, `liquid-glass.md`,
`liquid-glass-ycode.md`, `display-stream.md`, `hid-input.md`, `devices.md`,
Apple's public AppKit documentation and the public SF Symbols names. No
Apple binary, Xcode, Device Hub or Simulator was opened, run or observed;
no Apple artwork is used: Ycode draws its frames from its own device data.

### I.1 Where the code is

| Module | What |
|---|---|
| `YcodeDeviceModel` (every platform) | `DeviceFrameSpec` (each Ycode device type's panels: pixels, scale, pixels per inch, corner radii, family — the values of `ycode-simd`'s `DeviceTypes.swift`), `DeviceFrameGeometry` (band, body, screen, buttons, hinge, turning), `DevicePosture`, `DeviceOrientation`, `DeviceZoom` and `CompactWindowLayout` (scale and window-size math), `HubSidebarModel` (sections, filter, search, sort, collapse), `HubCanvasState`, `DeviceCommand` (titles and key equivalents), `DeviceCaptureNames` |
| `YcodeDeviceUI` (macOS) | `DeviceLiveSession` (one device's display-stream connection, shared by every window that shows it), `DeviceView` (the screen: touch, keys, Capture Keyboard), `DeviceFrameView`, `DeviceControlsRow`, `DeviceCanvasView`, `DeviceWindowController` (the compact window and its expanded form), `DeviceMenus`, `ScreenRecorder`, `ViewerConnection` and `ViewerSettingsMenu` (moved from the viewer) |
| `ycode-sim-viewer` | the command line, the menu bar, the script runner; one compact window |
| `YcodeUI` | `DevicesController` (now the hub), `DeviceHubToolbar`, `DeviceHubRemote.swift` (display socket, ssh forward, Start / Shut Down) |
| `ycode-simd` | the display hello's new `deviceType` and `osVersion` (`display-stream.md` §3.1) |

### I.2 Per gap item (§9)

| # | Item | Status | What Ycode does |
|---|---|---|---|
| 1 | Compact device window | done | `DeviceWindowController` (viewer and IDE): unified toolbar, no separator; title = the device type's name ("iPhone 18 Pro"; the hub's title is the row's, "iPhone 18 Pro (Ycode)"), subtitle = the OS from the hello ("iOS 27.1"); one capsule Expand (`arrow.up.left.and.arrow.down.right`, help "Expand to view all controls") │ More Actions (`ellipsis`); the device in Ycode's frame, 17 points from each side, 4 below the toolbar; the control row 8 above the bottom edge. `windowWillResize` keeps the device's aspect (the width decides), so resizing scales the device; a rotation, the Duo's other panel or Show / Hide Bezels reshapes the window at the same scale, keeping its top centre. The window is at least 340 points wide (AppKit's toolbar needs it for the capsule beside the title; the reference's saved window was 296 wide); a portrait iPhone 18 Pro opens at 340 × 751. Scale and position are kept per device type. The push buttons, the fold bar and the status line are gone |
| 2 | Hub window | done (Ycode's own simulators operate; others are listed) | Manage Devices… (⇧⌘2) and Ycode ▸ Open Developer Tool ▸ Device Hub open it. `NSSplitViewController`: sidebar 240 (full height), canvas, inspector 280 with a one-point divider. Sidebar: search field (placeholder "Search"), "Available" / "Unavailable" headers that collapse, 46-point rows (32-point disc: glyph `iphone`, `ipad` or `vision.pro` in the accent colour on white while running, grey on grey otherwise; name over "Simulator" or the model; major.minor version 16 from the right edge), the no-results view, multiple selection ("Multiple Devices Selected"; double-click opens a compact window per running device). Toolbar in §3's order (I.3). Canvas: the live screen of a running Ycode simulator, the status view with **Start** for a stopped one, "No Selection". Inspector: Settings hosts FEAT-IMPL's boxes unchanged (`settingsControls()`), followed by CAMERA-GUEST's Camera box (`cameraControls()`, after Sound, shown for a stopped device too; `devices.md` §Camera), Reports ("No Diagnostic Reports"), Info (Info · Apps · Profiles; Info rows in a rounded group box with inset separators and Edit Visibility / Done). The Devices / Simulators switch is the Filter menu. Open in New Window and Expand move a device between the window kinds |
| 3 | iPhone Duo controls | done | [Rotate │ Closed · Partially Open · Open] after Rotate, the current pose's button on a recessed pill; Option-drag on a pose button or on the Duo's frame shows the hinge slider (I.4). The always-visible slider and segmented control are gone (viewer and IDE); the presets are named "Closed", "Partially Open", "Open" everywhere (menus, context menu, Info's Fold row) |
| 4 | Device frame | done | `DeviceFrameGeometry`: a band of 12 points (phone) or 20 (iPad) all round, outer radii = screen radii + band (per corner: the Duo's cover has 8-point corners on its hinge side), buttons as 3-point bars — phone: Action, Volume Up, Volume Down on the left, Sleep/Wake on the right; iPad: top button on the top edge near the right corner, volume on the right edge near the top; the open Duo: Sleep/Wake and volume on its right edge, Action on the top edge. Drawn near-black with a lighter rim, buttons a step lighter; the screen keeps its rounded corners (a mask). The frame turns with the device. Clicking a button presses it on the device (down on mouse down, up on mouse up: a click is a press, a hold a long press); tooltips name them. Partially Open: the inner panel's frame with a hinge line and the left half in shade (Ycode's flat stand-in for the perspective view). visionOS: no frame. Show / Hide Bezels in the viewer's View menu and in More Actions (viewer and IDE), kept as a preference |
| 5 | Zoom | done | Hub canvas (and the viewer's expanded window): toolbar segments Zoom Out · Zoom to Fit · Zoom To Actual Size · Zoom In (`minus.magnifyingglass`, `arrow.up.left.and.down.right.magnifyingglass`, `1.magnifyingglass`, `plus.magnifyingglass`), Zoom to Fit selected by default; View menu Zoom In ⌘+, Zoom Out ⌘−, Zoom to Fit ⌘9, Physical Size ⌘0 (viewer). Physical size: one device point = scale ÷ pixels per inch inches, the Mac display's points per inch from its size in millimetres. The canvas scrolls when the device is larger. Half Size / Point Accurate / Pixel Accurate are retired; the compact window has no zoom (its width sets the scale) |
| 6 | Menus | done (viewer); IDE: toolbar, context and More Actions menus | Viewer: View (zoom, bezels, Show Frame Rate, Enter Full Screen), Device (Accessibility ▸, Appearance ▸, Color Filter ▸, Location ▸, Orientation ▸, Sound ▸, Keyboard ▸ Keyboard Capture ⇧⌘K, Fold ▸ for the Duo, Refresh Display), Controls (Home ⇧⌘H, Lock ⌘L, App Switcher, Action Button, Rotate Left ⌘←, Rotate Right ⌘→, Screenshot ⇧⌘S, Record Screen / Stop Recording ⇧⌘R, Volume Up ⌥⌘↑, Volume Down ⌥⌘↓), Window (Expand, Open in New Window). Items a device lacks are hidden (Action Button, Fold). IDE: its menu bar stays Xcode's (golden-tested); the hub and compact windows take the same key equivalents (the canvas handles them before the menu bar), Start / Shut Down / Restart / Force Shut Down are in More Actions and the row's context menu. Edit's clipboard items: not done (Ycode does not sync the pasteboard yet) |
| 7 | Rotation | done | One Rotate control: click = Rotate Left, Option-click = Rotate Right; the frame and the compact window turn. Ycode's stream turns foldables only (`display-stream.md` §11): for other devices Rotate is shown disabled |
| 8 | Screenshot and recording feedback | done | Screenshot (button, ⇧⌘S): the server's full-resolution PNG, saved to the system's screenshot location when one is set, else the Desktop, as "Screenshot <device> <yyyy-MM-dd at HH.mm.ss>.png"; banner "Screenshot Saved". Record: the shown pictures become an H.264 QuickTime movie on the Mac (`ScreenRecorder`), "Screen Recording <device> <time>.mov"; the button turns into a red stop symbol; Stop Recording writes it ("Recording Saved"); a dropped connection stops it with "Screen recording was stopped because the device disconnected." |
| 9 | Status line | done | Gone; More Actions ▸ Show Frame Rate (viewer: also View) shows the old line (phase, fps, KB/s, input → screen, round trip, the Duo's panel and hinge) at the canvas's bottom edge. Boot progress and connection problems are written on the device's screen in the canvas |
| 10 | Keyboard capture | done | Toolbar toggle (hub, expanded window), Device ▸ Keyboard ▸ Keyboard Capture (viewer). While on, command shortcuts go to the device too, a glass notice "Capturing Keyboard" / "Hold Escape to cancel" shows, and holding Escape for one second ends it. Off: unchanged (keys without ⌘ go to the device while its screen has focus; **Ycode decision**) |
| 11 | Scrolling | unchanged | scroll-as-drag stays until the guest takes scroll events; Option-drag two-finger gestures stay as a **Ycode extension** |
| 12 | Empty and error states | done | "No Selection", "Multiple Devices Selected", "No Results for “…”" with "Check the spelling or try a new search.", "Start the simulator to customize behavior and appearance." (FEAT-IMPL's), "Connecting display", "Starting… N s", "The device is not running or the connection dropped; reconnecting", "Waiting for the first frame" on the device's screen |
| 13 | Inspector content | partial | Settings: FEAT-IMPL's boxes and the Camera box for Ycode's simulators, else "No settings are available for the selected device. …"; Info: Name, OS, Model, State or Connection, Identifier, Available, the Duo's Fold row, Erase status, with Edit Visibility; Apps ("No Apps"), Profiles ("No Profiles") and Reports ("No Diagnostic Reports") are placeholders |
| 14 | Persistence | done | Ycode's preferences: the hub window's frame (autosave "YcodeDeviceHub") and split widths, the selected device, the inspector tab and Info sub-tab, collapsed sections, the filter, whether the sidebar is shown (View ▸ Hide Sidebar through the hub), zoom, bezels, hidden Info rows; the compact window's scale and position per device type |
| 15 | Resize mode, pairing | not planned | the resize toggle is left out (§4.7); Pair Nearby Device… is listed disabled |
| 16 | Add Device ▸ Apple Vision Pro… | done (IDE-SMALL, §I.11) | with a visionOS runtime root set up: the New Simulator form, a created Apple Vision Pro, Start to its room, Delete… |

### I.3 The hub's toolbar and menus

Items in §3's order: [Add Device (`plus`) · Filter
(`line.3.horizontal.decrease`, drawn filled while a filter other than All
Devices applies)], the system's sidebar toggle, the sidebar tracking
separator (the title and subtitle follow it), Capture Keyboard (`keyboard`),
the zoom segments, [Open in New Window
(`arrow.down.right.and.arrow.up.left`, help "Switch to compact window") ·
More Actions], the inspector tracking separator, and the inspector tabs
(`slider.horizontal.3` Settings, `doc.text` Reports, `info.circle` Info).
Capture Keyboard, zoom and More Actions are dimmed with nothing selected;
Open in New Window needs a running Ycode simulator.

- Add Device: iPhone…, iPad… (they open Settings ▸ Simulators, where
  Ycode's runtimes and device types are set), Apple Watch… and iPhone with
  Paired Watch… (§I.9), Apple Vision Pro… (§I.11), Apple TV… (disabled),
  —, Pair Nearby Device… (disabled). **Ycode decision.**
- Filter: All Devices, Simulators, Physical Devices, —, Sort By ▸ Name, OS
  Version. **Ycode decision (Q10):** no sort is chosen by default: physical
  devices first, then simulators by platform, name and version (`simctl`'s
  list), Ycode's own simulators last; choosing the checked sort again
  returns to that order.

### I.4 Canvas and controls

- Scale: Zoom to Fit fits the frame into the canvas less the control row
  (37 + 2 × 10) with a 24-point margin; steps ¼ … 4 (Q7). The control row
  sits 10 points under the device, never below the canvas's bottom less 8.
- The control row's groups: [Home `circle.grid.3x3.fill` · Screenshot
  `camera.viewfinder` · Record `record.circle` / `stop.circle.fill`] and
  [Rotate `rotate.left`] — plus │ Closed `iphone` · Partially Open `book` ·
  Open `ipad.landscape` for the iPhone Duo; visionOS has no Rotate. Each
  group is one `NSGlassEffectView` capsule 37 tall (a material view before
  macOS 26), groups 8 apart.
- The hinge slider (Q12): Option-drag on a pose button or on the Duo's frame
  shows a glass capsule above the control row with a 0–180° slider and the
  angle; 1.2 points of drag per degree from the angle the hinge is at;
  releasing sweeps the hinge there (`display-stream.md` 0x89).
- The status view of a stopped simulator: its frame with a dark screen
  (62 % of the canvas's height), its name, its OS, and Start; while
  Start or Shut Down runs, a spinner instead (Q1).
- Frame buttons → the stream's buttons: Sleep/Wake and the iPad's top button
  → `lock`, volume → `volumeUp` / `volumeDown`, Action → `side`
  (`hid-input.md` §5.5). **Ycode decision.**

### I.5 Commands and key equivalents (Q9, Q11, Q13)

| Command | Keys | Notes |
|---|---|---|
| Home | ⇧⌘H | |
| Lock | ⌘L | |
| App Switcher | — | Home pressed twice, 250 ms apart (**Ycode decision**) |
| Action Button | — | the side usage; shown for devices with one |
| Rotate Left / Right | ⌘← / ⌘→ | the cycle portrait → landscape left → landscape right (upside down is not offered by Rotate; the guest path refuses it) |
| Screenshot | ⇧⌘S | the reference's |
| Record Screen / Stop Recording | ⇧⌘R | |
| Volume Up / Down | ⌥⌘↑ / ⌥⌘↓ | Ycode's |
| Zoom In / Out / to Fit / Physical Size | ⌘+ / ⌘− / ⌘9 / ⌘0 | hub and expanded window |
| Keyboard Capture | ⇧⌘K | |
| Closed / Partially Open / Open | ⌥⌘1 / ⌥⌘2 / ⌥⌘3 | the iPhone Duo |

Orientation ▸ (Q13): Portrait, Portrait Upside Down (disabled), Landscape
Left, Landscape Right, Face Up, Face Down — the stream's rotate codes 1–6.
The banner (Q9): a glass capsule centred 12 points under the top of the
canvas, 2 s ("Screenshot Saved", "Recording Saved"), 3–4 s for notices and
failures.

### I.6 Lifecycle and windows (Q1–Q6, Q8)

- **Start** (status view, More Actions, context menu) runs the launcher
  over ssh without an app, with the display server (`RemoteSimulator.
  startCommand`: `mkdir -p <data>/display; echo YCODE-REMOTE-PID $$; exec
  env YCODE_WARM_BOOT=… <launcher> --device DEV --runtime-root RR
  [--device-type T] --display-server unix:<data>/display/<device dir>.sock
  [extra options]`) — warm boot restores the saved device as for a run.
  **Shut Down** sends SIGINT to the launcher (with warm boot the device is
  saved), **Force Shut Down** SIGKILL to it (no save), **Restart** both in
  turn. A run on a started device shuts it down first; Shut Down of a
  device a run uses stops the run. Devices started in the hub belong to
  the IDE session and end with it (Q3).
- **Every IDE run** now passes `--display-server unix:<data>/display/<device
  dir>.sock` (and the upload's `mkdir` makes `<data>/display`), so a
  running device can be shown. The option is part of the launcher's
  snapshot fingerprint, so the first run after this change boots cold once.
- **The live display** of a running device: `ssh -N -o
  ExitOnForwardFailure=yes -o StreamLocalBindUnlink=yes -L
  <tmp>/ycode-hub-<pid>-<n>.sock:<host socket> <destination>` (keys only),
  restarted when it ends; one `DeviceLiveSession` per device feeds the
  canvas and the device's compact window together (the stream takes one
  viewer at a time, so they share it). The session reconnects every second
  while the device boots.
- Running state in the sidebar follows runs and started devices (polled
  every 2 s while the hub is shown).
- Expand (Q5): the IDE brings the hub forward with the device selected and
  closes the compact window; one compact window per device. The
  standalone viewer has no hub: its Expand turns the window into the
  expanded form (the hub's canvas toolbar without sidebar or inspector);
  Open in New Window returns to the compact form.
- More Actions (Q6): IDE — Start, or Shut Down, Restart, Force Shut Down;
  Show / Hide Bezels, Show Frame Rate; Erase All Content and Settings….
  Compact window — the IDE's lifecycle items, then Show / Hide Bezels, Show
  Frame Rate, Refresh Display. Sidebar context menu — Start or Shut Down /
  Restart / Force Shut Down, Open in New Window, the Duo's poses and Rotate
  Left / Right, Erase All Content and Settings….
- Q4: choosing an inspector tab shows a collapsed inspector; clicking the
  selected tab does nothing more.
- Q8: no rotation animation.
- Launch options of Ycode.app for verification runs (the argument
  domain): `-YcodeOpenDeviceHub YES` opens the hub once the first
  workspace window shows; `-YcodeDeviceHubSelect <row name>`,
  `-YcodeDeviceHubSearch <text>`, `-YcodeDeviceHubTab
  settings|reports|info`, `-YcodeDeviceHubStart YES`,
  `-YcodeDeviceHubCompact YES` (the compact window once the display is
  live). `YCODE_DEVICE_CAPTURE_DIR` puts screenshots and recordings in
  another directory (tests).
- The viewer's command line is unchanged except `--zoom` (now the compact
  window's scale; default: the saved one). Script commands added:
  `control <command>`, `expand`, `compact`, `window-size <width>`,
  `window-shot <path>` (`screencapture -l` of the viewer's own window),
  `expect-banner <text>`, `frame-button <kind> [ms]` (a mouse click on a
  drawn frame button).

### I.7 Verification

All on Ycode's own simulator on the Thor (iOS 27.1 runtime 24A94401 and
27.0 runtime 24A434, this branch's `ycode-simd` with the hello's new keys,
the launcher `scripts/ycode-sim.sh` with warm boot) and Ycode's own windows
on the Mac (`screencapture -l <window id>` of the viewer's and Ycode.app's
windows only; Ycode.app run as a test bundle with its own preferences
domain and the launch options of I.6's `-YcodeOpenDeviceHub` family).

| Check | Result |
|---|---|
| Viewer, iPhone Duo (`ycode-sim-viewer --script`) | compact window 391 × 621 titled "iPhone Duo" / "iOS 27.1" (from the hello); frame with the cover's 8-point hinge-side corners, Action, volume and Sleep/Wake bars; control row with the Closed pill. Open → the window turns wide at the same scale (inner panel, 2853 × 2007 upright); Partially Open → hinge line and shaded half, pill on Partially Open; Rotate Left → tall window, frame turned; Rotate Right back; Closed → portrait again; `window-size 420` keeps the aspect; Hide Bezels → the screen alone; Capture Keyboard → the notice; Expand → the expanded form (Capture Keyboard, zoom segments with Zoom to Fit selected, Open in New Window │ More), Open in New Window → compact |
| Frame buttons | `frame-button side` (a mouse click on the drawn Sleep/Wake bar) locked the device (lock screen, 82 % of the picture changed in 2.75 s); again + Home unlocked it; `frame-button volumeUp` showed the guest's volume indicator |
| Screenshot, recording | Screenshot: "Screenshot Saved", a 1398 × 2034 PNG of the cover; Record → Stop after 4 s: "Recording Saved", an H.264 movie 1398 × 2034, 4.0 s |
| Hub, iPhone Duo | Device Hub from the launch option, the Duo selected, **Start** → warm restore (home screen 7.7 s after `ycode-simd` started); the canvas showed the live screen in the frame with the control row; the Settings tab read the device's settings (Light, …, System) once live; its compact window opened from the same session (both live at once) |
| Hub, iPhone 18 Pro (27.0) | Start → "Starting… N s" on the frame's dark screen, then a cold boot to the home screen in 76.9 s; canvas, compact window 340 × 751 ("iPhone 18 Pro" / "iOS 27.0"), Info tab (Name, OS, Model, State Booted, Identifier, Available, Edit Visibility); Rotate shown disabled (the stream turns foldables only) |
| Hub, iPad (A16) (27.1) | Start → cold boot, home screen in 120.6 s; iPad frame (20-point band, top button near the right corner, volume on the right edge) in the canvas and the compact window |
| Quit | quitting Ycode sent Shut Down to the started device: "stop: the device was saved", the next Start restored it |
| Sidebar | the Mac's own `simctl` simulators and paired devices listed with Ycode's (Available; a disconnected device under Unavailable), search "Ycode" narrowed the list, the running row's glyph lit on a white disc |
| visionOS | not run this round (no visionOS device in this data area); the canvas draws it without a frame by `DeviceFrameSpec.visionPro` (unit tests) |
| Created Apple Vision Pro (IDE-SMALL, §I.11) | the hub's Start command for a device created by Add Device ▸ Apple Vision Pro… (`--device-type vision-pro`, the visionOS 27.0 runtime root, the display server, cold boot) run over ssh with the host's launcher: the device directory was made at boot, `ycode-simd` reported "device type vision-pro (Apple Vision Pro, RealityDevice14,1, 3840x2160 @2)", and the 180 s frame showed the room with the Home View; Shut Down (SIGINT to the printed pid) stopped it in 11 s, and Delete…'s command (`ycode-sim --erase --device …`) erased it |

Before and after (outside the repository): the old viewer (title "Ycode
Simulator Viewer", stream filling the window, the fold bar, push buttons,
status line) and the old Devices and Simulators window (switch, list,
bold key-value details) against the compact window and the hub above.

Tests: `YcodeDeviceModelTests` (frame geometry, turning, hit testing,
zoom, physical size, compact layout, sidebar sections, filter, search,
sort, collapse, canvas states, commands, key equivalents, capture names;
also on Linux), `YcodeDeviceUITests` (window title and shape, aspect on
resize, reshaping on the Duo's panel and rotation, bezels, More Actions,
the expanded form and zoom, canvas states and controls, frame hit testing
and button mapping, Capture Keyboard and banners, the hinge slider, the
menus' titles, keys and validation), and in `YcodeUITests`
`FoldControlsTests`, `OrganizerTests`, `SimulatorSideR37Tests`,
`RunTargetTests` (the display server in the run command),
`MenuBarGoldenTests` and `MenuBarBehaviorTests` (Open Developer Tool ▸
Device Hub), `noTrademarkSymbols` (now also over the device windows'
sources).

### I.8 Not done

- Apps, Profiles and Reports content (placeholders); Edit's clipboard
  items; the New Simulator dialog for iPhones and iPads (Add Device ▸
  iPhone… and iPad… open Settings ▸ Simulators; watches and paired phones
  have their forms since I.9); TV controls; watch input beyond
  the frame's crown and side button (`watchos.md` W3); resize mode. (The
  watch frame, row and sidebar glyph: `watchos.md` §11.3.)
- visionOS's own canvas controls beyond VISIONOS-R9's: the canvas takes
  gaze, pinch, two-hand gestures, camera moves and the Digital Crown from
  the mouse, trackpad and keys (`visionos.md` §5.5.8 item 4), Controls ▸
  Reset Camera and Device ▸ Room (the six rooms, switched live) are
  there; the reference's segmented interaction modes, Capture Pointer and
  the Settings inspector's Simulated Scenes are not (Ycode's mapping uses
  modifiers instead of modes).
- Physical devices are listed (from `devicectl`) but not shown or operated;
  other `simctl` simulators are listed with their picture and no Start.
- Rotation of devices other than foldables waits for the stream's rotate
  path (`display-stream.md` §11, `hid-input.md` §10).

### I.9 Pairs of phones and watches (PAIR-IDE, 2026-10-30)

Clean-room work from `specs/simulator/device-pairing.md` (§2, §6, §8.2,
§11.4, P-8, P-9), `watchos.md` §8, §12 and this spec's §4.1, §5.2. Ycode's
results and runs are in `device-pairing.md` §13. Every change is one
`ycode-sim` pairing command over ssh; the hub then reads the host's pairs
again (`ycode-sim list-pairs --json`). No Apple simulator, Xcode or
Device Hub was run or observed.

- **Pairs shown.** A Ycode iPhone with an active pair shows the capsule
  "Paired with <watch row name> ›" between the device and its control row
  (§4.1; under the picture when it is not running); a paired watch shows
  "Paired with <phone row name> ›" (**Ycode decision**: §4.1 names the
  phone's capsule only). Clicking it selects the other device. A glass
  capsule 28 points tall, a trailing `chevron.right`. Info adds, for an
  iPhone: Active Watch (its name, or "None"), Paired Watches (each name,
  "(active)" after the active one), Pair ("(active, connected)" as
  `list-pairs`); for a watch: Paired With (the phone, or "None") and Pair;
  and Pairing (the last command's outcome: "Pairing…", "Paired (<UUID>)",
  "Unpaired; the watch was erased", "Active", "Failed: …"). These rows show
  only when a watchOS runtime root is set up or a pair exists.
- **Context menu** (Q6, **Ycode decision**), after Open in New Window: an
  iPhone's **Pair Watch…**, then per pair **Make “<watch>” Active** (the
  inactive ones) and **Unpair “<watch>”**; a watch's **Unpair from
  “<phone>”**; **Delete…** for a device created in the hub (not while it
  runs; refused while it is paired: "Unpair “<name>” before deleting it.").
  Unpair asks first ("Unpair “<watch>” from “<phone>”?", "The watch is shut
  down and erased: its apps, their data and its settings are deleted. The
  iPhone is kept.", Unpair / Cancel), as `ycode-sim unpair` erases the
  watch (P-3).
- **Pair Watch…** (§7's Device ▸ "Pair Apple Watch…" names the command;
  its form was not observed, §10 Q6 of `device-pairing.md`): a sheet
  "Pair a Watch with “<phone>”" with **Watch:** (the Ycode watches that have
  no pair — a watch pairs with one phone, `device-pairing.md` §2.3 — then
  "New Watch"), and the New Simulator form's rows (§2.3) for a new watch,
  **Name:** (placeholder: the model), **OS Version:** ("watchOS 27.0", one
  per watchOS runtime root), **Model:** (the watch types that runtime
  offers, `watchos.md` §11.3), enabled for New Watch only; Pair / Cancel.
- **Add Device ▸ Apple Watch…** (now enabled when a watchOS runtime is set
  up) creates a watch with the same three rows. **Add Device ▸ iPhone
  with Paired Watch…** (**Ycode decision** for "create an iPhone with a
  paired watch in one step"; §2.3 lists no such item) creates an iPhone
  (Name, OS Version "iOS 27.0", Model: the phone that runtime offers,
  `iphone-types.md` §5 I3) and a watch (under a "Paired Watch" header) and
  pairs them; the phone's first pair is active (`device-pairing.md` §2.2).
- **Created devices** (**Ycode decision**): `RemoteCreatedDevice` {name,
  type id, runtime root, directory} in the defaults key
  `Ycode.remote.createdDevices` (JSON); the directory is `<device
  name>-<type id>-<runtime version>-<8 hex digits>` under `<data>/devices`.
  Each is a hub row with its own name (subtitle "Simulator"), a run
  destination (identifier `ycode-remote-simulator:device:<directory>`) and
  the other Ycode-simulator commands. Delete erases it on the host
  (`ycode-sim --erase`) and forgets it.
- **Commands.** Pair: the devices that never booted get their type record
  first (`ycode-device-type`, what a boot writes; `ycode-simd` refuses to
  pair a directory without one, `device-pairing.md` §8.2), then
  `exec env YCODE_SIM_DEVICE_SET='<data>/devices' '<launcher>' pair
  '<watch dir>' '<phone dir>'`; the last line that is a UUID is the pair.
  Unpair and Make Active: `… unpair <pair>`, `… pair-activate <pair>`.
  The hub reads the pairs when it opens, after each command and every
  eighth state poll (about 16 s) while it shows; the listing is kept in the
  defaults (`Ycode.remote.pairs`) so the run destinations stay put across
  launches.
- **The watch's compact window** is the existing one (`watchos.md` §11.3,
  §12): Open in New Window on a running watch row; the scroll wheel turns
  the crown.

Code: `YcodeUI` `DevicesController+Pairing.swift` (`HubPairing`,
`HubDeviceForm`, `HubDeviceFields`), `WorkspaceWindowController+RemotePairing.swift`,
`DeviceHubToolbar.addItems`; `YcodeDeviceUI` `DeviceCanvasView.pairedTitle`;
`YcodeIDECore` `RemotePairing.swift` (`RemoteDevicePair`,
`RemotePairListing`, `RemoteCreatedDevice`, `RemotePairsStore`, the
commands). Tests: `PairIDEHubTests`, `PairIDETests`, the opt-in
`PairedRunEndToEndTests`.

### I.10 Make Active and Restart iPhone; a watch's buttons (WATCH-W7, 2026-10-31)

Clean-room work from `specs/simulator/device-pairing.md` §14 (P-14) and
`watchos.md` §5.2. No Apple simulator, Xcode or Device Hub was run or
observed.

- **Make “<watch>” Active on a running iPhone** (P-14, **Ycode
  decision**): the reference's phone apps keep their WatchConnectivity
  session with the previous watch until the phone restarts
  (`device-pairing.md` §14.1), and so do Ycode's. After the switch the hub
  shows an alert "“<watch>” is now the active watch of “<phone>”." with the
  text "Apps on the iPhone keep using the previous watch until the iPhone
  restarts. Restart the iPhone now to connect its apps to “<watch>”." and
  the buttons **Restart iPhone** (the row's Restart: Shut Down, then
  Start) and **Later**. The Info tab's Pairing row says "Active; apps on
  the iPhone keep the previous watch until the iPhone restarts" (Later)
  or "Active; restarting the iPhone". A shut-down iPhone gets no alert
  (its apps see the new watch when it starts); Pairing says "Active".
- **A watch's buttons in the device window** (`watchos.md` §5.2, §13): the
  crown on the frame is the crown press (stream button `home`), the side
  button `side` (it was Sleep/Wake, `lock`), an Ultra's Action button the
  stream's new button `action` (value 6, `display-stream.md` §5.3) when the
  server lists "action" in its hello, else `side` as before. Controls ▸
  Lock sends the screen toggle (0x0C/0x30). The usage pairs come from one
  table, `DeviceButtonTable` (YcodeDisplayStream), which the server's
  input bridge and the `button` command use.

Code: `DevicesController+Pairing.swift` (`HubPairing.offerPhoneRestart`,
`restartTask`, `DevicesController.activate(_:)`),
`YcodeDeviceUI` `DeviceLiveSession.displayButton(for:)`. Tests:
`PairIDEHubTests.makeActiveOffersToRestartARunningIPhone`,
`WatchWindowTests` (the frame buttons).

### I.11 Add Device ▸ Apple Vision Pro… (IDE-SMALL, 2026-10-31)

Clean-room work from §2.3 (the New Simulator form), §I.9 (created devices)
and `specs/simulator/visionos.md` §2.1, §3 (V-1: the Apple Vision Pro type,
`vision-pro` in `ycode-simd`, runs only on visionOS (xrOS) runtimes). No
Apple simulator, Xcode or Device Hub was run or observed.

- **visionOS runtimes.** A runtime root of Settings ▸ Simulators whose
  `SystemVersion.plist` names `xrOS` (read from the host), or, before it
  is read, whose own name (the last path component, past a runtime
  bundle's `Contents/Resources/RuntimeRoot`; not the directories above it)
  names `xrOS` or `visionOS`, is a visionOS runtime (the same rule for
  `watchOS`).
  It gives one fixed hub row "Apple Vision Pro (Ycode)" (device directory
  `<device name>-vision-pro-<runtime version>`, `RemoteSimulatorSettings.visionTargets`),
  and its roots no longer produce iPhone and iPad rows (they did when every
  root that was not watchOS counted as iOS).
- **Apple Vision Pro…** is enabled when a visionOS runtime is set up. It
  opens the New Simulator form (§2.3), "New Apple Vision Pro Simulator":
  **Name:** (placeholder "Apple Vision Pro"), **OS Version:**
  ("visionOS 27.0", one per visionOS root), **Model:** ("Apple Vision
  Pro"); Create / Cancel. Create records a `RemoteCreatedDevice` (type
  `vision-pro`) as §I.9's forms do and selects its row (platform visionOS,
  subtitle "Simulator", no frame, `vision.pro` glyph).
- **Start** sends the hub's start command with `--device-type vision-pro`
  and the visionOS runtime root; the launcher makes the device directory
  at its first boot, which ends in the room. **Delete…** (not while it
  runs) erases it on the host (`ycode-sim --erase`) and forgets it.
- **Not yet** (**Ycode decision**): Vision Pro rows are not run
  destinations; visionOS apps run from the command line
  (`ycode-sim --install-app`, `visionos.md`). Apple TV… stays disabled
  (no tvOS simulator).

Code: `YcodeIDECore` `RemoteSimulatorTargets.swift`
(`YcodeSimulatorDeviceType.visionPro`, `visionTargets`,
`runtimePlatform(forRoot:)`), `RemotePairing.swift`
(`newDeviceTypes(platform:root:)`); `YcodeUI`
`DevicesController+Pairing.swift` (`presentNewVisionDevice`,
`canCreateVisionDevices`, `HubDeviceForm.Kind.newVision`),
`DeviceHubToolbar.addItems`. Tests: `VisionHubTests` (a stand-in ssh and
launcher). Thor check: see §I.7's table (IDE-SMALL row).

### I.12 A Vision Pro in a headset: onboarding and switching (XR-HUB, 2026-11-02)

Clean-room work from `specs/simulator/xr-viewer.md` (the headset viewer),
`display-stream.md` §1 (one viewer at a time), `sim-link.md`,
`visionos.md` §5.5–§5.6 (pose, gaze, the display's size sets the field of
view), `simframebuffer.md` (Ycode's framebuffer library), WiVRn's user
documentation and its running server's D-Bus properties (an external
program, studied black-box as an interoperation target; no WiVRn code
read or used), Meta's public Quest documentation and the Khronos OpenXR
loader's documentation. No Apple binary, Xcode, Device Hub or Simulator was
opened, run or observed; this is a Ycode feature (the reference has no
headset view of a simulator).

**What it is.** A running Ycode Vision Pro moves between the hub's canvas
and an OpenXR headset (a Meta Quest through WiVRn on a Linux PC, the
**viewer host**), both ways, without restarting the device. A guided
setup, **Set Up Headset…**, gets a developer from nothing to a working
headset: what must be on the viewer host and on the headset, each with a
live check, its reason and its exact fix.

#### I.12.1 Where it shows

- **Settings tab** of a Ycode visionOS simulator: a **Headset** box — the
  status capsule (**Not Set Up** / **Ready** / **In Headset**), **Set Up
  Headset…**, **View in Headset** / **Back to Desktop**, the **Display**
  pop-up (§I.12.5) and a one-line note (what step needs the user, or that
  View in Headset connects the headset first).
- **Toolbar**: an item before Capture Keyboard (symbol `eyeglasses`,
  `macwindow` while in the headset), titled View in Headset / Back to
  Desktop, hidden for other devices (macOS 15 and later; disabled before).
- **More Actions** and the row's **context menu**: View in Headset ⌃⌘H
  (Back to Desktop), Set Up Headset….
- **Compact window**: the same toggle in its toolbar
  (`DeviceWindowController.headsetToggle`).
- **Keys**: ⌃⌘H (`DeviceCommand.viewInHeadset`, also the Controls menu's
  last item in the viewer's menus, hidden unless the owner offers it).
- **Canvas while the headset has the device**: the last picture dimmed
  (to 55 %, so the glass has something to read against) under a real glass
  capsule (`GlassCapsule`) "In Headset" with **Back to Desktop**, a borderless
  accent button on the glass; the
  control row is disabled (input belongs to the headset). If some *other*
  viewer takes the display (a second window, a script), the capsule says
  "Another viewer has this device" with **Take Back**.

**The onboarding's look** is `liquid-glass-ycode.md` §11, the paged
assistant: one centred page per step (glyph, title, summary, then the
choices and the step's checks in a grouped box), page dots for progress
that also jump between steps, and Back / Re-check / Continue (Finish on the
last step) in the footer, with a push between pages (a crossfade under
Reduce Motion). Step glyphs: Viewer Host `server.rack`, Workstation `shippingbox`,
Headset `eyeglasses`, Tracking `hand.raised`, Connect `link`.

#### I.12.2 The checklist (`HeadsetChecker`, YcodeIDECore)

Five steps (the onboarding's left column, each with its state): **Viewer
Host**, **Workstation**, **Headset**, **Tracking**, **Connect**. Every
check runs read-only commands on the viewer host through a
`HeadsetCommandRunner` (this machine, or ssh with a key: `BatchMode`, one
shared connection, `ControlPersist` 60 s). State is ok, missing or unknown;
each has a reason and at most one fix.

| Check | Command (read-only) | States and fix |
|---|---|---|
| Viewer host | `uname -s` | Mac hub without a host: missing, "WiVRn does not run on macOS, so the headset view runs on a Linux PC"; fix: name one (`user@host`, key only). Not Linux: missing. ssh fails: missing, fix `ssh-copy-id <host>`. A Linux hub: this machine |
| GPU with Vulkan | `vulkaninfo --summary` | discrete (else integrated) GPU's name: ok; only `PHYSICAL_DEVICE_TYPE_CPU`: missing "only a software renderer"; fix `sudo ubuntu-drivers install`; no vulkaninfo: unknown, fix `sudo apt install vulkan-tools` |
| OpenXR loader | `ldconfig -p \| grep libopenxr_loader.so.1` | fix `sudo apt install libopenxr-loader1` |
| OpenXR runtime | `$XR_RUNTIME_JSON` or `~/.config/openxr/1/active_runtime.json` (or `/etc/openxr/1/…`), and `/usr/share/openxr/1/openxr_wivrn.json` | names WiVRn: ok. Another or none but WiVRn's manifest is there: ok — WiVRn makes itself the active runtime while a headset is connected (its documentation), and the viewer is started with `XR_RUNTIME_JSON` naming WiVRn's manifest for its own process; nothing in the user's configuration changes. No manifest: missing |
| WiVRn server installed | `wivrn-server --version` ("WiVRn version 26.9") | fix `sudo apt install wivrn-server wivrn-dashboard` |
| WiVRn server running | `pgrep -x wivrn-server` | fix `systemctl --user start wivrn` (or start the dashboard) |
| ycode-xr-viewer | `<viewer> --help` | missing, or "too old for switching" without `--state-file`; fix: build it on the viewer host (`swift build -c release --product ycode-xr-viewer`) or copy it, and name its path |
| Route to the simulator | `ssh -o BatchMode=yes <simulator host> true` (ssh route) | link route: ok; no device selected: unknown; fails: fix `ssh-copy-id <simulator host>` |
| adb | `command -v adb` | missing over USB (fix `sudo apt install adb`); unknown over Wi-Fi |
| Headset on USB | `adb devices -l`, `lsusb -d 2833:` (Meta's USB vendor) | `device`: ok, the model ("Quest Pro"); `unauthorized`: "Put the headset on and accept Allow USB debugging"; `no permissions`: udev rules, fix `sudo apt install android-sdk-platform-tools-common && sudo usermod -aG plugdev $USER`; on USB but not listed: "developer mode is needed" — turn it on in the Meta Horizon app (Devices ▸ the headset ▸ Headset Settings ▸ Developer Mode; a verified Meta developer account is required); neither: "Not connected." A Quest is preferred when several are listed; emulators are ignored; `-s <serial>` from then on |
| WiVRn app on the headset | `adb shell pm list packages` | the client's package (WiVRn's README: `org.meumeu.wivrn` Meta Store, `org.meumeu.wivrn.github` GitHub releases, `….github.nightly`, `….github.testing`, `….local`); missing: Install on Headset… (below) or the Meta Store |
| App and server versions | `adb shell dumpsys package <pkg> \| grep -m1 versionName` | they must match (WiVRn's README); the matching package is used when several are installed; mismatch: missing, fix Install on Headset… of the server's version |
| Hand tracking | D-Bus `HandTracking` once connected; else `dumpsys` runtime permission `com.oculus.permission.HAND_TRACKING` (`horizonos.…`) | instructions: Settings ▸ Movement tracking ▸ Hand and body tracking (the words say the name varies by software version), and allow it for WiVRn. Optional |
| Eye tracking | D-Bus `EyeGaze`; else the `EYE_TRACKING` permission; the model (a headset other than a Quest Pro has no eye tracking: unknown, "a controller or the head selects instead") | instructions: Settings ▸ Movement tracking ▸ Eye tracking (Settings ▸ Hands and eyes on some software versions); Settings ▸ Privacy and safety ▸ App permissions ▸ Eye Tracking, on for WiVRn. Optional |
| Headset connected to WiVRn | `busctl --user get-property io.github.wivrn.Server /io/github/wivrn/Server io.github.wivrn.Server HeadsetConnected` (and `SystemName`) | ok: the system's name ("Meta Quest Pro"); not connected over USB: **Connect**; over Wi-Fi: instructions; no answer: unknown. The onboarding re-reads it every 3 s while the Connect step shows |

**Ready** = every check ok except the optional ones (connection, hand
and eye tracking) and those that may stay unknown (USB items over Wi-Fi, an
unchecked route, an unreadable GPU). The capsule shows Ready or Not Set
Up after a check; In Headset while the headset has the device.

**Installs are never silent** (Ycode decision). Nothing runs sudo: system
packages are shown as commands with a **Copy** button and "Run this
yourself on <host>". **Install on Headset…** shows first what it is and
where it comes from — WiVRn's headset app, the server's version, from
WiVRn's own releases
(`https://github.com/WiVRn/WiVRn/releases/download/v<version>/WiVRn-release.apk`),
a separate GPLv3 program that Ycode does not bundle, and the Meta Store as
the alternative — and only after **Download and Install** runs on the
viewer host: `curl -fL` into a temporary directory, a check against the
release's published SHA-256 when Ycode knows it (26.9:
`1df6649e…11331`, from GitHub's release API; otherwise the dialog says the
download is not verified), `adb -s <serial> install -r`, and the
temporary directory removed. **Connect** runs, as WiVRn's documentation
shows: `adb -s <serial> reverse tcp:9757 tcp:9757 && adb -s <serial> shell
am start -a android.intent.action.VIEW -d wivrn+tcp://localhost <package>`.
View in Headset runs Connect itself when the checklist is Ready but the
headset is not connected (USB).

**Settings** (`HeadsetSettings`, the IDE's defaults, one set): the viewer
host (ssh destination; empty: this machine on Linux, none on a Mac), the
viewer's path (default `ycode-xr-viewer`), USB or Wi-Fi, the simulator
host as the viewer host names it (empty: the hub's own destination), and
the viewer's options (default `--foveate`).

#### I.12.3 Switching (`HeadsetSwitch`, `HeadsetSwitchController`)

The device keeps running: the display server serves one viewer at a time
and a new connection takes over (`display-stream.md` §1). Switching only
starts or stops the headset viewer and lets the desktop's stream wait or
come back.

| State | Event | Actions → next state |
|---|---|---|
| desktop | View in Headset | hold the desktop stream, start the viewer → entering |
| entering | viewer streaming (its state file) | → in headset |
| entering | start failed / viewer ended | resume the desktop, notice → desktop |
| entering | 45 s without the headset | stop the viewer, resume the desktop, notice → returning |
| entering, in headset | Back to Desktop | resume the desktop (it takes the display back at once), stop the viewer → returning |
| in headset | viewer ended (wearer quit, runtime ended, another viewer took over) | resume the desktop, notice → desktop |
| returning | viewer stop confirmed | → desktop |
| any | the device stopped | stop the viewer → desktop |

- **Hold** (`DeviceLiveSession.holdForHeadset`): the canvas keeps showing
  the live device until the headset's viewer connects; the server's
  takeover notice then closes the canvas's connection and, held, it does
  not reconnect (no banner: the IDE expected it). **Resume**
  (`takeBack`): it connects at once, which takes the display from the
  headset.
- **Not fighting** (`display-stream.md` §1.1, new): every viewer —
  the hub's canvas, the macOS and Linux `ycode-sim-viewer`, the headset
  viewer — that receives the takeover notice stops reconnecting (before:
  each reconnected after 1 s, and two viewers took the display from each
  other forever). The canvas and the Linux viewer offer Take Back (a click
  on the screen in the Linux viewer); the headset viewer ends.
- **The viewer on the viewer host** (`HeadsetViewerPlan`,
  `ScriptHeadsetViewerLauncher`): one directory per device,
  `${XDG_RUNTIME_DIR:-/tmp}/ycode-headset/<device>` (mode 0700), holding
  `viewer.pid`, `forward.pid`, `state.json`, `viewer.log` and, on the ssh
  route, the forwarded display socket. Start: `setsid nohup ssh -N -L
  <dir>/display.sock:<device's socket> <simulator host>` (keys only,
  `ExitOnForwardFailure`), wait for the socket (≤ 5 s), then `setsid nohup
  ycode-xr-viewer --connect unix:<dir>/display.sock --state-file
  <dir>/state.json <options>` with `XR_RUNTIME_JSON` naming WiVRn's
  manifest when it exists (link route: `--link <device> [--host N]`, no
  forward). A viewer already running for the device is left alone. State:
  `state.json` while its PID lives, else the last file, else absent. Stop:
  SIGTERM to the recorded PID only when `/proc/<pid>/comm` is still the
  viewer, SIGKILL after 5 s, SIGTERM to the forward's PID when it is still
  `ssh`; no `pkill`. Polled every 0.2 s while entering, once a second in the headset.
- **Head pose and camera.** Entering: the viewer anchors the stage at the
  wearer's head (`xr-viewer.md` §3), so the headset starts at the guest's
  default eye point, as a fresh headset session does. Returning (**Ycode
  decision**): the desktop sends **its own camera as it was before the
  switch** (`DeviceView.restoreSpatialCamera`, on the new hello); the
  wearer's last head pose, tilt included, never stays on the desktop.
  Reset Camera remains for the start pose.
- **Input ownership** moves with the stream: while held the canvas has no
  connection, its controls are disabled and pointer input goes nowhere;
  the server releases an open pinch when a viewer leaves.

#### I.12.4 The headset viewer's control interface (`xr-viewer.md` §7.2)

`--state-file <path>`: one JSON object rewritten whole (`{"phase":
"waitingForHeadset" | "streaming" | "stopped", "pid": n, "message": …}`),
streaming from the first picture received. SIGTERM and SIGINT end it
cleanly (replay too); a takeover ends it. Nothing in its rendering
changed.

#### I.12.5 The display's size: set at boot, one size for both

The headset wants a tall display (2160 × 3840: 90° × 121°), the desktop
3840 × 2160 (90° × 58.7°; `visionos.md` §5.6.6).

**Can Ycode change it live? No (measured, Thor, 2026-11-02).** A
diagnostic in Ycode's framebuffer library
(`YCODE_FRAMEBUFFER_LIVE_SIZE=1`: a file the library polls on the
display-updated handler's queue, giving a new size and calling the
display-updated handler, or the disconnected-then-connected handlers) and
its call log (`YCODE_FRAMEBUFFER_CALLS=1`) on a visionOS 27.0 boot: the
only process that uses the library asks `SFBConnectionCreate`, `Connect`,
`CopyDisplays`, `DisplayGetType`, `GetCurrentMode`, `GetDeviceSize` (twice)
and `CreateSwapchain` once at start and then only swaps (1022 swaps
logged); it **registers no connected, updated or disconnected handler**,
so the library has no way to tell it of a new size, and five size changes
during the run changed nothing (every screenshot stayed 3840 × 2160, no
crash). The size is read once, when the compositor starts.

**So one size for both, chosen at boot** (Ycode decision):
- **Display ▸ Desktop (3840 × 2160)** (the default, the device type's):
  the headset shows the guest's 90° × 58.7° (letterboxed vertically in the
  Quest Pro's 94° × 96°); the box's note says so.
- **Display ▸ Headset (2160 × 3840)**: `ycode-simd --vision-display
  2160x3840` at the next start (an argument, so it is in the warm boot's
  fingerprint: a snapshot of the other size is not restored). The desktop
  shows **the picture's centre at 16:9**: the same 90° × 58.7° view as the
  desktop display (rows where |tan| ≤ 0.5625 are the centre 31.6 %, 1215 of
  3840), at 2160 × 1215 instead of 3840 × 2160 pixels; the pointer maps
  onto the crop (the shown point size is the device type's 1920 × 1080).
  Costs: 31 % of the desktop's pixels; the guest renders 8.3 MP of which
  the desktop shows 2.6 MP; the stream carries the whole tall picture; the
  guest's picture rate at 2160 × 3840 was 16.7–19.6/s under load against
  23.5 at 3840 × 2160 (`xr-viewer.md` §4.4, to be measured quietly).
- Changing it for a running device asks first ("Restart … with the new
  display?" Restart / Later); never a forced restart.

**Open question for an observation of the reference (Q-HUB-XR1).** On the
reference Apple Vision Pro simulator (visionOS 27), does any guest process
register `SFBConnectionSetDisplayUpdatedHandler` (or the connected /
disconnected handlers) on its framebuffer connection, and does the
reference ever change that simulator's display mode or size while it runs?
If so: which process, what does it call after the handler (`GetCurrentMode`,
`GetDeviceSize`, a new `CreateSwapchain`), and what is the handler's 64-bit
argument (`simframebuffer.md` §9 Q2)? A yes would let Ycode switch the
size live on View in Headset.

#### I.12.6 The Linux shell and the command line

The shell has no device surface yet (its device window is
`ycode-sim-viewer --link`, `sim-link.md` §11). The hook:
`ShellRemoteRun.headsetArguments(destination:toHeadset:)` /
`switchHeadset(…)` give a visionOS link destination's switch, carried out
by `HeadsetCLI` with the viewer on this machine; the shell's device window
waits while the headset has the display and takes it back on a click.

```
ycode sim headset check [--viewer-host user@host] [--wifi] [--viewer PATH] [ROUTE]
ycode sim headset view <device> [--viewer-host …] [--viewer PATH] [--wait S] ROUTE [-- viewer options]
ycode sim headset desktop <device> | state <device>
ycode sim remote [--host N] view <device> --xr --background [viewer options]   (= headset view … --link)
ycode sim remote [--host N] view <device> --desktop [--no-window]             (= headset desktop, then the desktop viewer)
ROUTE: --link [--host N] | --ssh <user@simhost> --socket <path>
```

`check` prints the checklist with the commands to run yourself and exits 0
when Ready.

#### I.12.7 Code and tests

Code: `YcodeIDECore` `HeadsetSetup.swift` (checks, fixes, actions,
runners), `HeadsetSwitch.swift` (state machine, controller, plan,
launcher), `HeadsetCLI.swift`; `YcodeUI` `DevicesController+Headset.swift`,
`HeadsetSetupWindowController.swift`, `DeviceHubToolbar.swift`;
`YcodeDeviceUI` (`DeviceLiveSession` hold / take back and the tall crop,
`ViewerConnection`, `DeviceCanvasView` capsule, `DeviceWindowController`
toggle, `DeviceView.restoreSpatialCamera`); `YcodeRemoteViewer`
(`DisplayStreamClient`, `RemoteDeviceSession` take back);
`YcodeDisplayStream` (`DisplayNotice`); `YcodeXRViewer/XRControl.swift`;
`ycode-simd` `--vision-display`; `SimFramebuffer` live-size diagnostic;
`YcodeIDEShell/ShellRemoteRun.swift`.

Tests: `HeadsetChecklistTests` (every state above with a stand-in runner:
host, GPU, loader, runtime, server, viewer, route, adb, USB states,
packages and versions, tracking, connection, Wi-Fi; checks only look;
actions' exact commands), `HeadsetSwitchTests` (the machine both ways,
failures, timeout, device stop; the controller with stand-in launcher and
desktop; the plan's commands; the plan's shell run for real with a
stand-in viewer), `HeadsetHubTests` (macOS: the onboarding's steps and
Re-check, View in Headset → Back to Desktop twice against a stand-in
display server that hands over as `ycode-simd` does and a stand-in
launcher; another viewer is not fought), `ShellRemoteRunTests.headsetHook`.
Also `DeviceWindowTests.aTallVisionProShowsTheCentreAtTheDesktopsView` (the
crop, its centre, the pointer's tangent at the top edge) and the opt-in
`HeadsetHubTests.realDeviceThroughTheRealPath` (`YCODE_XR_HUB_LIVE`). Runs:
§I.12.8.

#### I.12.8 Runs (2026-11-02, Ycode's own device, no headset)

A tall Vision Pro of this branch (visionOS 27.0, `--vision-display 2160x3840`,
boots `sw1`–`sw3`) on the Thor under other agents' load (load average about
30), the x86 PC as the viewer host, the Mac as the hub. The viewer ran
`--replay <script> --foveate`: **no OpenXR session and no headset**, so
"in headset" here means the viewer's first picture. A real runtime's join is
not in these numbers, and the live run may enter more slowly.

**Whole switch through the real path** (Mac → ssh x86 → ssh Thor):

| What | Rounds | Result |
|---|---|---|
| Hub, enter: click → the canvas loses the display | 10 | 0.32–0.62 s |
| Hub, enter: click → state In Headset (polling every 0.1 s in this test) | 10 | 0.49–0.90 s |
| Hub, back: click → a new picture on the real canvas | 10 | 0.11–0.18 s |
| Hub, back: click → the viewer has stopped (a second's wait at the end of `--replay`) | 10 | 1.13–1.18 s, after the picture is back |
| CLI from the Mac: its "in headset after" figure | 15 | 0.46–0.75 s; one at 1.42 s |
| CLI from the Mac: the whole `view` command | 10 | 0.49–0.59 s |

**Stream only** (a stand-in desktop client on the x86, take back → first frame,
zlib at ¼ scale): 0.030–0.075 s in 10 rounds, 0.070–0.202 s in 4 of an earlier
5. **One miss:** the fourth of those five took 4.58 s (the hello after 8 ms,
the status and the first frame 4.5 s later), with the enter of the next round
at 1.42 s. The cause was not found; it did not recur in the 21 switches back
after it. The target of about 2 s was met in 24 of 25 switches back and in all
25 switches in.

**The device kept running:** the same `ycode-simd` throughout, its status
rising through every switch: uptime 150 → 227 s and `guestFrames` 3404 → 7083
over 5 rounds, 380 → 525 s and 16005 → 24526 over 10. The headset viewer ended
by itself each time the desktop took the display back.

**A real tall stream in the hub** (`realDeviceThroughTheRealPath`): hello
2160 × 3840, the canvas's picture 2160 × 1215, the room and home view in the
right proportions, the pointer's space 1920 × 1080. Checked by eye in Ycode's
window, drawn by the window server over the real picture
(`screencapture -l` of Ycode's own window, placed off the screens): the In
Headset capsule and the setup window's panel. Those windows are inactive
(the test host never takes the focus from the desktop), so the system draws
them flat and Next without its tint; the tint is asserted as a property
only and has not been seen.

**The real workstation's checklist** (`ycode sim headset check`, read-only,
owner's x86 PC with the Quest Pro connected): all 15 checks ok, "status: Ready
(connected)", exit 0: RTX 4060 Ti, WiVRn 26.9 on both sides,
`org.meumeu.wivrn.github`, hands and eyes offered. Nothing was installed or
started on the headset. **Connect** and **Install on Headset…** have been run
only against stand-ins, as asked.

**Found by these runs and the x86 suite, and fixed:** ssh's control path was
too long on macOS (every ssh command of the runner failed with status 255).
On Linux, Foundation's `Process` reports a command's exit only once everything
that inherited its descriptors has closed them, so `view` on this machine hung
for as long as the viewer it had left detached; the runner now uses
`posix_spawn` with a close-on-exec pipe. The rounds above ran before that
change. After it, the same commands were checked with a stand-in viewer
through real ssh from the Mac (view 0.46 s, stop 0.08 s) and locally on the x86
(view 0.24 s, stop 0.06 s), and `check` again: not with a device.

**Not yet done:** the live run with a headset; the Linux viewer shows a tall
picture whole (no crop; only the macOS canvas crops).

### I.13 Council round 3: capsules, cards, canvas (B3-DEVWIN, 2026-11-05)

Clean-room work from §11 (checklist rows 65–67 of `fidelity-council.md`,
"Round 3") and the sections it corrects (§4.4, §6), with Apple's public
AppKit documentation. No Apple binary, Xcode, Device Hub or Simulator was
opened, run or observed; the glyphs on Linux are Ycode's own drawings.

**Row 65, the control capsules (both device windows).** One layout for
macOS and Linux, `DeviceControlsLayout` (YcodeDeviceModel): capsules 36.5
tall, glyphs on a 34-point pitch with the first and last 20 from the
capsule's edges (three controls make 108), a 1-point divider after Rotate
that adds 3.5 (Rotate and the three poses make 145.5), 7.5 between the
capsules, the pair centred on the canvas with its bottom 8 above the
window's bottom edge. Groups: [Home · Screenshot · Record] and [Rotate │
Closed · Partially Open · Open] (the poses for a foldable only); a watch
[Screenshot · Record]; a Vision Pro [Home · Screenshot · Record] [Reset
Camera] (§4.4's "Reset Camera"; its interaction modes are not built). The
current pose's glyph is drawn in the accent colour (the recessed pill is
gone); the other glyphs in the label colour (black in light).
- macOS: `DeviceControlsRow` lays the buttons out on that pitch inside
  `GlassCapsule`s (`NSGlassEffectView` on macOS 26 and later); the canvas
  floats them at its bottom in the hub and the compact window. Each button
  still sends its `DeviceCommand` to the canvas (Rotate: click left,
  Option-click right; Option-drag on a pose: the hinge slider).
- Linux (`ycode-sim-viewer`, the SDL window): `DeviceWindowChrome`
  (YcodeRemoteViewer) gives the same rectangles and each control's state
  and help; the window draws the glass (a soft shadow, a rim shaded #EBEBEB
  → #E7E7E7, a fill #FDFCFC → #FAFAFA in light; Ycode's dark equivalents)
  and Ycode's own glyphs (a 3 × 3 grid of dots, a camera in viewfinder
  corners, a dot in a ring, a square with a curved arrow, the three poses,
  a circular arrow), with the current pose in #007AFF on #BFDDFE. The pose
  buttons send the stream's fold message (as the macOS window); Rotate
  turns left, Alt-click right. **Record is shown disabled** with the
  tooltip "Record Screen is not in this beta" (**Ycode decision**: the
  Linux viewer cannot record yet; the screenshot path gives single PNGs
  only). Tooltips show after 0.6 s over a control, above it.
- Linux, the old push buttons (**Ycode decision**): the window has no
  toolbar, so a 30-point glass circle "…" at its top right, 8 from the
  edges, is More Actions: Lock, Volume Up / Down, Rotate Right, Mute /
  Unmute Sound, Zoom to Fit / Point Accurate / Pixel Accurate (checked),
  Hide / Show Bezels, Show Frame Rate, Refresh Display, with their Ctrl
  shortcuts. A watch's crown, side and Action buttons stay on its frame.
- Linux, light and dark: `--appearance light|dark`, else OpenViews' own
  sources (`OV_COLOR_SCHEME`, the `color-scheme` of its settings file),
  else SDL's system theme (the desktop's portal), else light. The canvas
  is white in light and #1E1E1E in dark. The notices ("Screenshot Saved to
  …", "Starting... N s" on the screen while a first boot is dark) are kept;
  "Screenshot Saved" now shows in a glass capsule at the top.

**Row 67, the canvas.** The device is centred both ways in the space
between the toolbar's bottom (the window's top on Linux) and the capsules'
top. The frame's scale is unchanged (**Ycode decision** while §11.5 is
open): Zoom to Fit fits the frame into that space less 24 points on each
side (Linux: 12), and a fitted device never brings up scroll bars. **No
name or OS label is drawn on the canvas**: the toolbar's title and
subtitle carry them. A stopped device is drawn at the same place and
scale as a running one, and its **Start** (or a spinner and "Starting…"
while it starts) sits in a glass capsule where the control capsules float;
a simulator Ycode does not operate shows its picture alone. Toolbar
(§11.4): with the sidebar hidden, Add Device and Filter are hidden too
(macOS 15 and later); the resize-mode toggle shares Capture Keyboard's
capsule (`rectangle.inset.filled`, "Enter resize mode", shown with a
device and always disabled until resize mode is built, §4.7); the zoom
segments and the inspector tabs never fold into a pop-up; the Info tab is
a plain "i" (`info`); every item fits at 1100 points with the sidebar
shown or hidden (no overflow "»").

**Row 66, the Settings inspector.** `InspectorCard` (YcodeUI): cards 260
wide, 10 inside the 280-point inspector on each side, the first 8 under
the toolbar, 10 apart, radius 12, filled #E6E6E7 in light (a step lighter
than the inspector in dark), no border. Rows 42 tall with a 1-point
separator (#DCDCDD) inset to the label column: a 43-point pitch. Each row:
the symbol 13 wide from 13.5 inside, the label (13 points, regular) from 38
inside, the control at the trailing edge (a switch 13 inside, a borderless
pop-up — its value and up/down chevron — about 14 inside, a slider 108
wide). Cards: Appearance, Liquid Glass, Color Filter, Text Size and the
five switches (9 rows); Location; Sound, Output, Input; then the Camera
card with its note. A stopped Ycode simulator shows the same cards with
every row disabled and "Start the simulator to customize behavior and
appearance." under them; another device shows one card holding "No
settings are available for the selected device. …". The inspector's
scroller is an overlay that shows only when the cards are taller than it.

Code: `YcodeDeviceModel/DeviceControlsLayout.swift`;
`YcodeDeviceUI/DeviceControlsRow.swift`, `DeviceCanvasView.swift`;
`YcodeUI/Window/DeviceInspectorCard.swift`,
`DevicesController+Settings.swift`, `DevicesController+Camera.swift`,
`DeviceHubToolbar.swift`; `YcodeRemoteViewer/DeviceWindowChrome.swift`,
`ViewerLayout.swift` (the capsule band 44.5), `ViewerScript.swift`
(`chrome more|close|hover <control>|click <control>|appearance
light|dark`); `YcodeRemoteViewerSDL/RemoteDeviceWindow.swift`,
`ViewerMain.swift` (`--appearance`), `SDL.swift` (`SDL_GetSystemTheme`).
Tests: `DeviceControlsLayoutTests` (sizes, pitch, divider, position, the
device's centre; also on Linux), `DeviceCanvasR3Tests` (the capsules'
frames in a round-3-sized canvas, the order and each button's command, a
watch's and a Vision Pro's capsules, the stopped device without a label
and its Start capsule), `DeviceHubR3Tests` (the cards' x, width, radius,
heights and 43-point pitch, the message card, the toolbar without overflow
in both sidebar states, Add Device and Filter hidden with the sidebar, the
resize toggle, the plain "i"; opt-in pictures), `DeviceWindowChromeTests`
(the Linux capsules and controls, Record disabled with its help, the
current pose, More Actions and its hit testing, the tooltip's place,
appearance resolution, the light palette).

### I.14 Council round 4: capsules for every shown device, the compact-window button (B4-MERGE, 2026-11-06)

- **Row 104.** A booted Ycode simulator shows both capsules, enabled
  (`DeviceCanvasR4Tests` with a live test session). **Ycode's choice for
  §12.1 question 2:** a device Ycode does not operate (and a booted Ycode
  simulator whose display is not reachable) shows the capsules in the same
  place with every control disabled, so the device keeps the reference's
  place between the toolbar and the capsules; a stopped Ycode simulator
  keeps Start there instead. Nothing in this spec argues for hiding them.
  Dark: glyphs white, the divider #505052 and 15 tall (light #E9E9E9);
  the glass itself is AppKit's. Linux (`ycode-sim-viewer`): the dark
  palette takes §12.1's fill #3B3B3D, rim #79797C (0.5 point), divider
  #505052, accent #007AFF; it only ever shows a running device.
- **Row 105.** The compact-window button is enabled whenever the window
  shows one device. A running Ycode simulator opens in its compact window;
  a stopped one starts, then opens; for a device Ycode does not run, the
  canvas says "Ycode doesn't run this device, so it has no window of its
  own." (Ycode's choice). The Linux device window has no toolbar.

### I.15 Council round 5: the foldable's second capsule, Rotate; the Linux device window (B5-MERGE, 2026-11-07)

- **Row 131.** A simctl device whose type Ycode knows by name (`DeviceFrameSpec.named(name:)`, for example "iPhone Duo") gets that type's picture, so a foldable Ycode does not operate keeps Rotate │ Closed · Partially Open · Open (145.5 wide), every control disabled, Closed current (Ycode's choice: a device Ycode does not run is drawn closed). The postures are Ycode's drawings from `DeviceControlGlyphs` (YcodeDeviceModel): closed 10.5 × 13.5 with a dot near its top-right corner, half open 16 × 13.5 (an open book whose edges dip at the spine), flat 17 × 13.5 with a bar near its bottom edge; the current one an accent outline over #2D4B6D (dark) or #BFDDFE (light), the others the glyph colour over #6C6C6D or #BEBEBE. The macOS canvas and the Linux device window draw the same shapes.
- **Row 132.** Rotate is Ycode's drawing (`DeviceControlGlyphs.rotate`): a rounded square with a curved arrow over its top-left corner pointing right and one under its bottom-right corner pointing left, about 19 × 21.5, on both IDEs (macOS no longer asks the system for a symbol).
- **Linux device window (cross-platform-parity.md §13).** `DeviceWindowFrame` (YcodeRemoteViewer) lays the SDL window out as the macOS device window: a 52-point toolbar (the device's name and OS; [Capture Keyboard │ resize mode] [Zoom Out · Zoom to Fit · Actual Size · Zoom In] [More Actions], 36-point capsules right-aligned over the canvas; the tabs [Settings · Reports · Info] over the inspector), the canvas with the control capsules, and the 280-point Settings inspector (`DeviceInspectorContent`: the macOS cards and rows, 260 wide, 42-point rows; every row disabled with a note until the window can read the device's settings; `RemoteDeviceWindow.settingsContent` is where they go). `ycode-sim-viewer` draws the toolbar and the inspector with OpenViews (rendered to pixels, `DeviceChrome.swift`); the live picture stays the SDL window's (OpenViews has no live-picture view). More Actions hangs from the toolbar and shows or hides the inspector. Ycode's choices: one device per window, so no sidebar, Add Device, Filter or Open in New Window; Zoom In and Out step through Zoom to Fit, Point Accurate and Pixel Accurate. `YCODE_VIEWER_BARE=1` keeps the bare window.


### I.16 Council round 6: the scale at Zoom to Fit, the band, the Zoom to Fit glyph (B6-C, 2026-11-07)

Clean-room work from §14 (checklist rows 154–156 of `fidelity-council.md`,
"Round 6"), with Apple's public AppKit documentation. No Apple binary,
Xcode, Device Hub or Simulator was opened, run or observed.

- **Row 154, Zoom to Fit.** One rule for both IDEs, in one place:
  `DeviceZoom.hubFit(frame:in:)` (YcodeDeviceModel) scales the frame's outer
  box (`DeviceFrameGeometry.outerBox`: the body, a foldable cover's hinge
  step and the button bars) to **379.5/703.5 (54 %) of the free height**
  (the toolbar's bottom to the capsules' top) and **at most 274/820.5
  (33 %) of the canvas width**, whichever is smaller (between 0.05 and 4),
  and the drawing is centred in that space, which centres the body with its
  step. The two shares are the only numbers to refit when a second window
  size is captured (§14.4). macOS: the hub canvas's Zoom to Fit
  (`DeviceCanvasView.effectiveScale`); the compact window keeps its own
  rule (§2.2). Linux: `ViewerLayout` applies it when the device window has
  its toolbar and inspector (`RemoteDeviceSession.hubFit`), in the canvas
  above the capsules; that window now opens at the hub's 1100 × 800 (canvas
  820 × 748) and keeps its size when the device turns or unfolds, as the
  hub does (**Ycode's choice**: before, it took the device's shape); the
  bare window (`YCODE_VIEWER_BARE=1`) keeps fitting the device with a
  12-point margin. Zoom In and Out step from the fitted scale.

  Measured in Ycode (1100 × 800, sidebar hidden, inspector shown, the Duo's
  cover): scale **0.5308**, screen 247.5 × 360 at x 289.5, y 224, frame
  273 × 379.5 from y 213: 161 above and 163 below. At other sizes the rule
  extrapolates linearly with the window: 1400 × 1000 with the inspector,
  0.682; 1100 × 800 without the inspector, 0.531 (the height decides in
  both). The cover is width-bound once the canvas is narrower than about
  1.16 times the free height (818 at 800 tall), so a narrower window
  shrinks it at once. In the captured window an iPhone 18 Pro draws at
  about 0.42 (height-bound), an iPad (A16) at about 0.31, and the **open**
  Duo (951 × 669) at about 0.28, width-bound: its screen only 264 wide, the
  rule's weakest extrapolation. None of these is checked against the
  reference.
- **Row 155, the band and the buttons.** `DeviceFrameGeometry`: a phone's
  band is 16 points (an iPad's 20) in two tones (`innerBand` 8.5 of black
  next to the screen, the rest mid grey #5E5E5E; `Palette`); a watch keeps
  its one-tone band. A foldable's cover (panel 1, the closed posture) has
  `hingeStep`, a darker grey (#4B4B4B) rounded rectangle under the cover
  standing 11.5 out of the band on the hinge side (the left, upright), 10
  short of the cover's top and bottom: 8.5 of black and 19 of grey there,
  27.5 in all (14.5 window points at 0.531). Its buttons: Volume Up and
  Volume Down as bars on the top edge (65 long, 16 apart, from 227 of the
  498-point body), Sleep/Wake on the right edge (112 long, from 203 of
  710), none on the hinge side; a phone's bars stand 5 points out. The open
  posture's buttons are unchanged. The macOS `DeviceFrameView` and the
  Linux `RemoteDeviceWindow` draw the same layers from the shared geometry
  and palette (the step, the buttons, the grey body, the black ring, the
  screen).
- **Row 156, the Zoom to Fit glyph.** `DeviceControlGlyphs.zoomToFit`: a
  lens (radius 4.4, 1.3 stroke) holding four filled arrowheads pointing to
  its diagonal corners, and a handle to the bottom right, in the 16 × 15
  box of the toolbar's other magnifiers. macOS draws it as a template image
  (`DeviceControlGlyphImage.zoomToFit`) in the hub's and the compact
  window's zoom segments; Linux draws the same shapes in the toolbar
  (`DeviceWindowFrame.zoomToFitSymbol`, `ChromeGlyph.drawShared`).
- **Pictures on Linux without a simulator host.** The viewer's script has
  `device-type <type id>` (`RemoteDeviceSession.preview(spec:)`): the
  window draws that type's frame and a black screen before any hello.

Tests: `DeviceFrameR6Tests` (YcodeDeviceModel: the scale and placement in
the captured window, the rule at other sizes, the two tones, the step and
the cover's buttons, the step turning, the glyph's arrowheads),
`DeviceWindowR6Tests` (YcodeRemoteViewer: the framed window's size and
scale, the bare window, `device-type`, the glyph's name), `DeviceHubR6Tests`
(YcodeUI: the hub's scale, screen, frame and gaps, the rule at 1400 × 1000
and with the inspector hidden, the band's colours read back, the segment's
image); `WatchWindowTests` follows the rule.

### I.17 Council round 7: every device at Zoom to Fit, outlines, subtitle, glyphs (B7-A, 2026-11-08)

Clean-room work from §15 (checklist rows 170–175 of `fidelity-council.md`,
"Round 7"), with Apple's public AppKit documentation. No Apple binary,
Xcode, Device Hub or Simulator was opened, run or observed.

- **Row 170, Zoom to Fit.** `DeviceZoom.hubFit(geometry:foldable:in:)`
  (YcodeDeviceModel), one rule for both IDEs: the silhouette
  (`DeviceFrameGeometry.fitSilhouetteHeight`: the outer box's height, the
  body with any button on its top or bottom edge; a foldable's 1269-point
  box in every posture) to **0.98 F − 16**, F the free height measured
  from the reference's 44-point capsule band (`hubFreeHeight`: Ycode's
  capsules are 36.5, so its area plus 0.5); the outer box's width to
  0.98 W − 16 of the canvas (Ycode's width cap); the smaller scale. Round
  6's 54 %/33 % shares are gone. The drawing (symmetric margins) is centred
  in the area, so the body is centred, as the reference's iPad shows. A
  fitted device leaves no room for scrolling (`DeviceCanvasView.layout`).
  Measured in Ycode (macOS, sidebar and inspector hidden, dark): iPhone 17
  body 324.5 × 673.9 at x 387.7, y 66.7 (1100 × 800) and 371.8 × 771.9
  at y 68.2 (1400 × 900); iPad Air 485.8 × 671.9 at x 307.1, y 68.1 and
  556.4 × 769.6 at y 69.4; screens 297.5 × 647 and 424 × 610 at 1100; the
  Duo 0.531 and 0.608. Linux (`ViewerLayout`) gives the same numbers
  (`DeviceWindowR7Tests`).
- **Rows 171–172, outlines.** `DeviceFrameGeometry.bandRings`: tones from
  the body's edge in, corners concentric with the body's. A classic iPhone
  and an iPad: a light line 2 (#707071), #2C2C2C 4, black to the screen;
  body corner 83; the band 18.25 (iPhone) or 60 (iPad); an iPad's screen
  corner 19. A foldable keeps its 16-point two tones. Buttons: an iPhone's
  at 159.5, 220, 299 (left) and 261.5 (right) of a 911.5 body, 4.7 out; an
  iPad's top button 91 long ending 84 from the right edge, 4 out, and its
  volume buttons `flush` strips (#8A8A8B, 2.5 wide, drawn over the band)
  52 long, 10 apart, from 121. `DeviceFrameView` (macOS) and
  `RemoteDeviceWindow` (Linux) draw the rings and the flush strips.
  Simctl devices Ycode does not know by name use their family's type (402
  × 874 for a phone, 820 × 1180 for an iPad: the iPhone 17's and the iPad
  Air's screens).
- **Row 173.** `DeviceFamily.osTitle`: an iPad's "iOS 27.2" is shown
  "iPadOS 27.2" (and "xrOS" "visionOS") in the hub's subtitle
  (`HubDevice.osTitle`), the live session's and the Linux window's.
- **Row 174.** macOS: Capture Keyboard and the resize toggle are two plain
  toolbar items (one glass capsule, no separator); the toggle draws
  `DeviceControlGlyphs.layout` (an outline window with a top bar and a
  right panel), disabled; Capture Keyboard on is drawn prominent (macOS
  26+). The compact-window button draws `compactWindow` (two arrows on the
  rising diagonal, pointing in). With the inspector collapsed the tab group
  selects none (it switches to select-any; a click on a tab shows the
  inspector). Linux: the same layout glyph, separators inside the zoom and
  tab capsules between two unselected neighbours (`DeviceWindowFrame
  .separators`), and the tabs stay at the toolbar's right end with none
  selected while the inspector is hidden.
- **Row 175.** Glyphs at full contrast whenever a device is shown: a device
  Ycode does not run (macOS) or a display not yet live (Linux) keeps its
  controls enabled-looking, each tooltip ending in the reason
  ("Ycode doesn't run this device."), a press showing it as a banner or
  notice; only Record on Linux (not in this beta) and Rotate on a live
  device that does not turn stay disabled. Home is `DeviceControlGlyphs
  .home` (3 × 3 rounded squares), Rotate a square with hooks at its
  top-right and bottom-left corners (20 × 17.5), the half-open posture a
  flat sheet with gently sagging edges, on both IDEs.

Tests: `DeviceFrameR7Tests` (YcodeDeviceModel), `DeviceWindowR7Tests`
(YcodeRemoteViewer), `DeviceHubR7Tests` (YcodeUI; `YCODE_B7_SHOTS`,
`YCODE_B7_VALUES`); rounds 3–6 tests updated where round 7 superseded them.

### I.18 Device Hub usable on macOS and Linux (B5-DEVICEHUB, 2026-11-17)

Clean-room work from this spec, `devices.md`, `display-stream.md`, the
output of `xcrun simctl help` and Apple's public AppKit documentation. No
Apple binary, Xcode, Simulator or Device Hub was opened, run or observed,
and no Apple simulator was booted: the simctl path is tested with fake
command runners.

- **macOS.** `SimctlDeviceControl` (YcodeIDECore) runs the simctl and `open`
  commands of the decisions above through injected runners.
  `DevicesController+Simctl.swift` adds them to the hub: the status view's
  Start, the row's context menu (Start, or Shut Down and Restart; Show in
  Simulator; Erase All Content and Settings…), More Actions, the
  compact-window button (Show in Simulator, or Start), Screenshot, and a
  2-second poll of `simctl list -j devices` for the states. The canvas's
  `showElsewhere` draws the status capsule (48 tall, centred over the
  device) and keeps the control capsules, Screenshot enabled.
  `DevicesController+Standalone.swift` sets the hub up without a workspace,
  so Ycode's simulators are listed and started from the Welcome window too.
- **Linux.** `DeviceHubShellModel`, `DeviceHubScreen` and
  `DeviceHubLinkBackend` (YcodeIDEShell) list the paired hosts' devices,
  start and shut them down with the link's `boot` and `shutdown`, connect
  the display stream (`RemoteDeviceSession`, the device window's client) and
  sample each picture for the canvas. `DeviceHubWindow.swift` and
  `DeviceHubCanvas.swift` (ycode-ide) draw the window: the 52-point toolbar
  (sidebar toggle, title and subtitle, [Open in New Window · More Actions],
  the Settings · Reports · Info tabs), the 240-point sidebar, the canvas
  with the frame drawn from the shared geometry and the control capsules
  (`DeviceControlsLayout`), and the 280-point inspector (Appearance and the
  five accessibility switches read and set over the stream; Info's rows).
  A device that stops by itself shows the host log's last error on its
  picture. OpenViews gained `Image(rgbaPixels:width:height:scale:)` for the
  live picture; the device windows' glyphs moved to `YcodeDeviceViews`.
- **Stand-in host.** `DeviceHubStandInBackend` serves a drawn display over
  the real display-stream protocol in-process, for tests and the Linux walk
  (`YCODE_IDE_HUB_STANDIN=1`) on machines without a simulator host.

### I.19 A live picture of the Mac's simulators (B6-LIVESIM, planned 2026-11-30)

The owner asked (2026-11-30) for a **view-only** live picture of the Mac's
own (simctl) simulators in the hub's canvas, so a user can see a running
device without switching to the simulator viewer. Touch, keys and the
hardware buttons stay in the viewer. This section is the contract; the
measured rates come from a probe of Apple's public `simctl` command line
on 2026-12-01 (level 3), with no Apple binary read.

**What the command line offers.**
- `simctl io <udid> recordVideo <file>` cannot feed a live picture:
  - it writes a QuickTime movie whose data is readable only after the
    recording stops (the file stays empty while recording);
  - it refuses a path that already exists (POSIX error 17), and with
    `--force` it replaces a named pipe with an ordinary file, so it cannot
    write into a pipe;
  - its frames are written only when the screen changes, about 60 per
    second during animation, none while the screen is still.
- `simctl io <udid> screenshot --type=<png|jpeg|bmp> --display=<id> <file>`
  works on a booted device. A path of `-` is taken literally as a file
  named `-` in the working directory, not standard output, so Ycode always
  passes a file path in a private temporary folder and deletes each file
  after reading it.

**Measured rates** (Mac, Xcode 27.1's simctl, iOS 27.2 iPhone 18 Pro and
iOS 27.1 iPhone Duo, 1-minute load about 10–15):

| Request | Median time per picture | Pictures per second | Size |
|---|---|---|---|
| PNG, one at a time | 581 ms (iPhone), 685 ms (Duo outer) | 1.5–1.7 | 3.3–3.5 MB |
| JPEG, one at a time | 456 ms (iPhone), 547 ms (Duo outer) | 1.8–2.2 | 0.4–0.6 MB |
| BMP, one at a time | 607–745 ms | 1.3–1.6 | 11–12 MB |
| JPEG, the simctl binary called directly (not through `xcrun`) | 488 ms | 2.0 | — |
| JPEG, 2 requests in flight | 658 ms | 2.4 | — |
| JPEG, 4 requests in flight | 984 ms | 3.1 | — |

**The rule.**
1. **Polling.** While a Mac simulator is booted and its device is shown in
   the canvas, Ycode polls `simctl io screenshot --type=jpeg` (JPEG is the
   fastest and smallest) with **two requests in flight**, which gives about
   2.4 pictures per second at about 0.7 s latency. More requests in flight
   raise the rate a little and the latency a lot, so two is the default
   (one named constant).
2. **The binary.** Ycode resolves the simctl path once (`xcrun -f simctl`)
   and calls it directly, saving `xcrun`'s lookup on every picture.
3. **Several screens** (iPhone Duo). Ycode takes the screen list from
   simctl's "Cannot choose between N displays" answer (§I above) and polls
   only the screens that are lit. In the probe, `--display=1` and
   `--display=3` answered and `--display=2` timed out after 60 s ("Timeout
   waiting for screen surfaces"). A screen that times out once is left out
   until the device's posture or state changes, and a single request never
   waits longer than 2 s (Ycode kills its own simctl process by PID).
4. **When it stops.** Polling stops when the device is not shown (another
   device selected, the hub window hidden or minimised, or the app
   inactive for more than 10 s), when the device leaves the Booted state,
   and when the hub closes. Nothing polls a device the user is not looking
   at.
5. **Look.** The picture fills the device's screen area in the canvas's
   frame (the same geometry as Ycode's own simulators). The status capsule
   (§I above) keeps the device's name and state, and reads "Live picture —
   use the simulator viewer to interact" while pictures arrive, or "Running
   in the simulator viewer" when they don't. A click on the picture opens
   the viewer (Show in Viewer). The canvas's control capsules keep their
   current enabled states.
6. **No viewer.** When no simulator viewer is installed (the case in §I
   above), the capsule reads "Running without a viewer"; the live picture
   still shows. This replaces the earlier "Running in the simulator
   viewer" text in that case.
7. **Linux.** The Mac's simctl simulators are not reachable from Linux;
   nothing changes there.
8. **Tests** use a fake runner that writes JPEG files, as the existing
   simctl tests do. No test boots an Apple simulator.

## Evidence

| Claim | Level | Source |
|---|---|---|
| No Simulator.app; Device Hub opened by Manage Devices… and Open Developer Tool; compact window on run; expand to sidebar/canvas/inspector (§1, §2.1, §2.2) | 1 | Apple documentation "Device Hub", "Managing your simulated and physical devices in Device Hub", "Running your app on simulated or physical devices"; WWDC26 session 260 |
| Hub window title, subtitle, window-menu entry, 1100 × 800 size, area x ranges, backgrounds, divider (§2.1) | 3 | background window capture and accessibility tree |
| Hide Sidebar behaviour (§2.1) | 3 | pressed through accessibility, captured, restored |
| Tabs and window items (§2.1, §7) | 3 | menu bar read through accessibility (titles only) |
| Persisted state keys (§2.1, §2.2 compact size) | 3 | the app's preferences read with `defaults` |
| Compact window layout, device-control row, landscape reshaping, Duo pose view, visionOS canvas (§2.2, §4.3, §4.4) | 1 | Apple documentation screenshots (compact iPhone portrait and landscape, iPhone Duo, Apple Vision Pro) described in words |
| Multiple selection → compact windows (§2.2) | 1 | WWDC26 session 260 |
| New Simulator dialog fields (§2.3) | 1 | Apple documentation screenshot and text |
| Settings-window labels, "Quit and Shutdown Simulators" (§2.3) | 4 | strings of Device Hub (no level 1–3 source available) |
| Key-combination preference values (§2.3) | 1 | Xcode 27 release notes |
| "Quit and Keep Simulators Running", app menu without Settings… (§2.3) | 3 | menu bar |
| §11 round 3: control capsules (size, position, material, glyph pitch), frame placement and size at Zoom to Fit, no label under the frame, inspector cards and row metrics, toolbar differences | 3 | Council round 3 Retina still of the hub window (1100 × 800, sidebar hidden, iPhone Duo on iOS 27.1, active) and Ycode's matching still; colour runs and ink boxes measured in the dirty room |
| Toolbar items, order, accessibility names and frames (§3) | 3 | accessibility tree; drawn extents from the capture |
| Resize toggle, Zoom to Fit selected, paired-watch capsule, Info/Apps layout (§3, §4.1, §6) | 1 | Apple documentation screenshots |
| Canvas states: Start, View Screen, Pair, status picture (§4.1) | 1 | "Configuring the environment…", "Managing your simulated and physical devices…", "Interacting with your app…" and screenshots |
| "No Selection" in canvas and inspector (§4.1) | 3 | capture |
| "Multiple Devices Selected", problem texts, "Screenshot Saved", "Orientation Locked", recording-stopped text, "Capturing Keyboard" / "Hold Escape to cancel", "No Diagnostic Reports" (§4, §6) | 4 | strings of DeviceKit |
| Zoom items and meanings, compact window resizing (§4.2) | 1, 3 | "Configuring the environment of a simulated device"; View menu |
| No point/pixel-accurate zoom; ⌘W; Option two-finger removal (§4.2, §4.5, §7) | 1 | public developer feedback collected on mjtsai.com; developer forums; Xcode 27 release notes known issue 169537162 |
| Bezel, clickable parts, Show/Hide Bezels, Digital Crown (§4.3) | 1 | "Interacting with your app in Device Hub" |
| Bezel shape in words (§4.3) | 1 | documentation screenshots |
| Rotate click / Option-click, Orientation submenu, Duo pose buttons and Option-drag slider (§4.4) | 1 | "Interacting with your app in Device Hub" |
| Screenshot behaviour and location, ⇧⌘S (§4.4, §7) | 1 | "Capturing screenshots and videos from devices"; Xcode 27 release notes (save-location preference order); Apple engineer's forum reply |
| Recording name and controls (§4.4) | 1 | "Capturing screenshots and videos from devices" |
| Pointer, scroll and transform events, Simulate Trackpad or Mouse, OS minimums (§4.5) | 1 | Xcode 27 release notes; "Interacting with your app in Device Hub" |
| Keyboard capture (§4.6) | 1, 4 | WWDC26 session 260, visionOS documentation; DeviceKit strings for the notice |
| Resize mode (§4.7) | 1 | "Configuring the environment of a simulated device" and its screenshot |
| Sidebar sections, collapse, search empty state, row layout, filter menu (§5) | 3 | capture, accessibility tree, filter control pressed |
| Row glyph colour for running vs shut down (§5.2) | 3 | `ycode-test-hub-iphone` booted and shut down with `simctl`, sidebar captured each time |
| Unavailable section, physical-device subtitle, selection highlight, Filter button fill (§5) | 1, 3 | documentation screenshots; capture |
| Context-menu items, Remove/Unpair, which devices are listed (§5) | 1, 4 | "Managing your simulated and physical devices…", "Configuring the environment…", forum; DeviceKit strings for the Remove message |
| Inspector tabs and sub-tabs, Info rows, Edit Visibility, Apps list and filter (§6) | 1, 3 | "Locating device identifiers", "Managing apps on devices", Xcode 27 release notes; View ▸ Inspectors menu; preferences keys |
| Menus (§7) | 3 | menu bar read through accessibility; Device/Controls items beyond those seen come from OBS-FEATURES (`simulator-features.md` §7.1) and the documentation (Slow Animations, Shake, Stop Recording) |
| Look (§8) | 1, 3 | capture; `liquid-glass.md` |
| Gap list (§9) | — | comparison with `ycode-sim-viewer` and `specs/ide/devices.md`; Ycode decisions |
| Council round 4 (§12): the capsules in dark, the toolbar's enabled states | 3 | Council round 4 device still (Device Hub and Ycode, dark, 2x): capsule boxes from pixels differing from the canvas, rim and fill samples, glyph ink boxes and colours, toolbar glyph brightness |
| Council round 5 (§13): the second capsule's items for a foldable, sizes, centres and colours | 3 | Council round 5 device still (Device Hub and Ycode, dark, 2x): horizontal and vertical colour runs through the capsules, glyph ink boxes and colours |
| Council round 6 (§14): the selected zoom segment, the frame's and the screen's boxes, the scale, the band, the button bars, the gaps to the toolbar and the capsules | 3 | Council round 6 device still (Device Hub and Ycode, light, 2x, 1100 × 800): colour runs along rows and columns through the frame and the screen, classified as wallpaper, black band, grey band and canvas; rounds 3–5's stills for the same box; the cover display's point size from `foldable.md` and `uikit-feel.md` (level 3) |
| §14.3's interim scale rule | — | Ycode decision fitted to the one captured window size |
| Council round 7 (§15): every device's body, screen, corners, border tones and buttons at Zoom to Fit in two window sizes; the fit rule; the subtitle; the toolbar and bottom glyphs and their colours | 3 | Council round 7 device stills (Device Hub and Ycode, dark, 2x; 1100 × 800 and 1400 × 900, inspector shown and hidden; iPhone Duo, iPhone 17, iPad Air 11-inch (M4)): colour runs walked outward from the device's centre along rows and columns, classified as canvas, grey, black and screen; screen and body boxes at three scan lines each; circular corner fits on the outer and screen edges; button bars from columns just outside the body; glyph colours from the brightest pixel per glyph; the screens' point sizes from Apple's published device specifications (level 1) |
| §15.2's width cap | — | Ycode decision (no captured case was width-limited) |
| Ycode implementation, round 3 (§I.13): the capsules' layout, the Linux glyphs and More Actions, the cards, the canvas placement | — | §11's measurements; Ycode decisions; public AppKit API (`NSToolbarItemGroup.controlRepresentation`, `NSToolbarItem.isHidden`), SDL 3's public `SDL_GetSystemTheme` (level 1) |
| Ycode implementation (§I): frame proportions, symbols, steps, banners, lifecycle, persistence, the answers to Q1–Q13 | — | Ycode decisions; public AppKit API (`NSSplitViewController`, `NSToolbarItemGroup`, `NSMenuToolbarItem`, `NSGlassEffectView`, `NSTrackingSeparatorToolbarItem`), public SF Symbols names, AVFoundation (`AVAssetWriter`) and Core Graphics (`CGDisplayScreenSize`) documentation (level 1) |
| Device panel data (§I.1): pixels, scale, pixels per inch, corner radii | — | Ycode's own device types (`Sources/ycode-simd/DeviceTypes.swift`, `device-capabilities.md`, `foldable.md` §10) |
| Pairs in the hub (§I.9): capsule on phone and watch, Info rows, menu items, forms, created devices | 1, 3 | §4.1 and §7 for the phone's capsule and Pair Apple Watch…; `device-pairing.md` §2 (level 2–3) for the rules; the rest Ycode decisions; `PairIDEHubTests` |
| Add Device ▸ Apple Vision Pro… (§I.11) | — | Ycode decisions on §2.3 (level 1) and `visionos.md` §3 V-1 (level 2–3); `VisionHubTests`; the Thor check |
| Make Active's note and Restart iPhone; the watch's frame buttons (§I.10) | — | Ycode decisions from `device-pairing.md` §14.1 (level 3) and `watchos.md` §5.2 (level 2–3); `PairIDEHubTests`, `WatchWindowTests` |
| Headset onboarding and switching (§I.12): checks, fixes, states, the switch, the display-size choice | — | Ycode decisions; WiVRn's README (client packages, version match, USB `adb reverse` and `wivrn+tcp://` link, the runtime taken while connected; level 1 for WiVRn as a documented external program), WiVRn 26.9's D-Bus properties read with `busctl` on the owner's workstation (`HeadsetConnected`, `HandTracking`, `EyeGaze`, `SystemName`; black-box), GitHub's release API for WiVRn v26.9 (asset name, size, SHA-256), Ubuntu package names (`libopenxr-loader1`, `wivrn-server`, `adb`, `vulkan-tools`); `HeadsetChecklistTests`, `HeadsetSwitchTests`, `HeadsetHubTests` |
| Headset menu paths in the instructions (§I.12.2): eye tracking, per-app permission, hand tracking, developer mode, USB debugging | 1, not checked on a headset | Meta's public pages, read 2026-11-02: "Learn about Eye Tracking on Meta Quest Pro" (meta.com/help/quest/8107387169303764: Settings ▸ Hands and eyes ▸ Eye tracking; Settings ▸ Privacy and safety ▸ App permissions), Meta's developer "Eye Tracking Overview" (Settings ▸ Movement Tracking ▸ Eye Tracking), the Hand and Body Privacy Notice (Settings ▸ Movement tracking ▸ Hand and body tracking), "Test your app on your device" (Meta Horizon app ▸ Devices ▸ headset ▸ Headset Settings ▸ Developer Mode; verified account; Always allow from this computer). Meta's pages differ by software version, and the UI says so; nobody has compared them with the owner's headset menus |
| No live display-size change (§I.12.5) | — | Ycode's own simulator on the Thor with Ycode's own framebuffer library's call log and live-size diagnostic (2026-11-02); Q-HUB-XR1 is for the reference |
| Verification (§I.7) | — | Ycode's own windows on the Mac (`screencapture -l` with their window ids), Ycode's devices on the Thor |
| Ycode decisions (2026-11-17): simctl commands and arguments for the Mac's simulators | 1 | `xcrun simctl help boot`, `shutdown`, `erase`, `io`, `list`; `open(1)` |

Level 5 was not used.
- Simulator viewer (2026-11-24, correction to §I.18's Mac simulators).
  - Level 3: on Xcode 27.1, `open -a Simulator` reports that no application named Simulator exists. `open -b com.apple.dt.Devices` opens Device Hub, which lists a `simctl boot`ed device as Booted (the owner's check, 2026-11-24).
  - Level 4: the app's bundle structure. `Contents/Applications/DeviceHub.app` has bundle id `com.apple.dt.Devices` and a `devices` URL scheme. No Simulator.app is in the bundle.
  - OPEN QUESTION: whether Device Hub can be opened on one particular device.
- Screenshot of a multi-screen simulator (2026-11-24).
  - Level 3: on an iPhone Duo simulator with the iOS 27.1 runtime, `simctl io screenshot` without `--display` fails with the "Cannot choose between 2 displays" list and code 22.
  - With `--display=1` (outer, 1398 × 2034) it gives the lit home screen of the closed device. With `--display=3` (inner, 2007 × 2853) it gives an all-black picture.
  - `simctl io enumerate` reports every screen's power state as On, so it cannot tell which screen is lit.
  - OPEN QUESTION: what the reference's Device Hub saves for a two-screen device.
- Live picture of the Mac's simulators (§I.19, 2026-11-30 and 2026-12-01).
  - Level 3: `simctl io recordVideo` and `simctl io screenshot` run on two test devices (iPhone 18 Pro on iOS 27.2; iPhone Duo on iOS 27.1), timed with a monotonic clock at a 1-minute load of about 10–15. This covers recordVideo's file, path and frame behaviour; the per-picture times for each type; the rates with one, two and four requests in flight; and the Duo's answering screens (1 and 3 answer, 2 times out).
  - The polling rule, the in-flight count, the timeouts, the stop conditions and the capsule texts are Ycode decisions.
