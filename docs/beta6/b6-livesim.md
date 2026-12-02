# B6-LIVESIM (1.0.0-beta.6): a view-only live picture of the Mac's simulators in Device Hub

Clean-room workstream. The contract is `specs/ide/device-hub.md` §I.19 ("A
live picture of the Mac's simulators"), with the "Mac's own simulators"
bullets of "Ycode decisions (2026-11-17)" and §I.18. Facts from the spec and
Ycode's own code only. No Apple simulator was booted, no real `simctl` ran
against a device, and Xcode, Simulator and Device Hub were not run or
watched: every test uses a fake simctl runner that writes JPEG files the
test draws itself.

## What was built, per rule of §I.19

| Rule | macOS | Linux |
|---|---|---|
| 1. Polling | `SimctlLivePoller` (`YcodeIDECore/Session/SimctlDeviceControl+LivePoller.swift`) polls `simctl io <udid> screenshot --type=jpeg [--display=<id>] <file>` with **`requestsInFlight` = 2** loops, each sending its next request as soon as the last one ends. Each picture is written into a private temporary folder (`ycode-live-<uuid>`, mode 700), read, and deleted at once; the folder goes when polling stops. | Not reachable (rule 7): nothing changes. |
| 2. The binary | `SimctlLiveRunner` (`…+LiveRunner.swift`) resolves simctl with `xcrun -f simctl` on first use and keeps the path (one lookup per runner; the Mac's runner `SimctlLiveRunner.thisMac` is a single shared value), then runs the binary directly. | — |
| 3. Several screens | The plain request's refusal ("Cannot choose between N displays …") gives the screen list (`SimctlDeviceControl.displays(inScreenshotRefusal:)`, as Screenshot already does). Each screen is asked once; afterwards only the **first lit screen** in simctl's order is polled (lit: a picture that is not entirely dark, every pixel of a 48-pixel thumbnail ≤ 16 of 255, since JPEG's black is not always 0); the others are asked again every `screenRecheckInterval` (5 s, Ycode decision) so a screen that lights up takes over. No request waits longer than **`requestTimeout` = 2 s**: the runner kills its own simctl process by its exact PID (`SIGKILL`, only while that process is still running). A screen that timed out is left out until `resetScreens()`, which the hub calls when the device's state changes. When every screen is left out, polling ends until then. | — |
| 4. Stop conditions | `SimctlLivePictureRule` (YcodeIDECore) decides: the device is selected alone, operated through simctl, not busy, and Booted; the hub window open (not ordered out or closed), visible and not minimised; the app active, or inactive for at most **`inactiveLimit` = 10 s**. `HubLivePicture` (`YcodeUI/Window/DevicesController+LivePicture.swift`) applies it on every canvas refresh (selection, state, busy), on the hub's 2-second poll, on the app's activation notifications (with a one-shot timer at the 10-s limit) and on the window's minimise, restore and close notifications; `viewWillDisappear` stops it. A stopped poller's pictures in flight are dropped. | — |
| 5. Look | The picture becomes the frame's screen content (`DeviceCanvasView.setElsewherePicture`): the same `DeviceView` and mask Ycode's own simulators use, so it fills the screen area with its rounded corners and the device's geometry does not move (the test compares the screen's rectangle with and without the picture). The status capsule keeps the name and state; its second line is **"Live picture — use the simulator viewer to interact"** while pictures arrive (the latest at most `pictureStaleLimit` = 3 s old, Ycode decision) and **"Running in the simulator viewer"** when they don't; the last picture stays. A click on the picture is Show in Viewer (`ElsewherePictureTarget` over the screen: pointing-hand cursor, tooltip and accessibility button "Show in Viewer"). The control capsules keep their enabled states (Screenshot acts, the others say the viewer has them). | — |
| 6. No viewer | The capsule reads **"Running without a viewer"**; the picture still shows. This replaces the earlier "Running in the simulator viewer" in that case (the old test now expects the new text). | — |
| 7. Linux | Nothing changes. | Nothing changes. |
| 8. Tests | Fake runners only (below). | — |

The live runner is off unless asked for: `SimctlDeviceControl.liveRunner`
defaults to nil, so a control made with fake runners never reaches the real
simctl. The app's two places that make the Mac's control
(`WorkspaceWindowController`'s hub and `configureStandalone`'s default) now
use `SimctlDeviceControl.thisMac()`, which sets it.

## Named values (one constant each)

| Value | Constant |
|---|---|
| 2 requests in flight | `SimctlLivePoller.requestsInFlight` |
| 2 s per request | `SimctlLivePoller.requestTimeout` |
| 10 s inactive | `SimctlLivePictureRule.inactiveLimit` |
| 3 s until pictures no longer "arrive" (Ycode decision) | `SimctlLivePictureRule.pictureStaleLimit` |
| 5 s between checks of a screen not shown (Ycode decision) | `SimctlLivePoller.screenRecheckInterval` |
| 0.5 s pause after another failure (Ycode decision) | `SimctlLivePoller.failureBackoff` |

## Decisions and limits

- **Which screen shows.** The canvas draws one screen: the first lit one in
  simctl's list (the outer screen of a closed iPhone Duo). The frame stays
  the stopped device's (closed for a foldable); an opened Duo's inner
  picture is drawn in that screen area too. Reshaping the frame to the
  screen shown is a candidate (below).
- **Posture.** The rule resets left-out screens when "the posture or state
  changes". The hub sees a Mac simulator's state (the 2-second `simctl list`
  poll) but not its posture, which changes in the viewer; so only a state
  change (and a new poller for another device) resets them.
- **The capsule's place.** It stays centred over the device (§I.18), so it
  covers the middle of the picture; the rule keeps it.

## Tests

- `YcodeIDECoreTests/SimctlLivePollerTests` (9): the request's arguments;
  two in flight, the rate, the 2-s limit on every request, the private
  folder removed, the path resolved once per runner; a screen that times out
  left out, only the first lit screen delivered, the dark screen asked again
  after the recheck interval (injected clock), the reset; every screen
  timed out ends polling until a reset; stop drops the requests in flight;
  a failing device is asked after a pause; dark pictures; the real runner
  kills its own process after the limit (a `sleep` stand-in, not simctl);
  the stop conditions.
- `YcodeUITests/DeviceHubLivePictureTests` (4, offscreen guard on): the
  picture in the screen area with the live text, the geometry unchanged,
  the controls' states; a click on the picture opens the viewer; the three
  capsule texts; polling stops for another device, the app inactive past
  10 s (injected clock), Shut Down, the window ordered out and closed.
- `DeviceHubSimctlTests.withNoViewerTheDeviceStaysBootedAndTheBannerSaysSo`
  now expects "Running without a viewer".

## Runs (Mac, 2026-12-01; load 5–56, other agents and a capture sharing it)

- Build with tests: clean (`swift build --build-tests`, own scratch path).
- **Poll rate against the fake runner:** 36 pictures in 2.01 s = **18.0 per
  second** at 104 ms per request (ideal 2 / 0.104 = 19.2), and 17.9 per
  second at 108 ms in a second run; at most 2 requests in flight. For the
  probe's 0.66 s per request, the same rule gives the spec's ≈ 2.4–3 per
  second.
- Focused: `SimctlLivePollerTests` 9 of 9, `SimctlScreenshotTests` and
  `SimctlDeviceControlTests` pass, `DeviceHubLivePictureTests` 4 of 4,
  `DeviceHubSimctlTests` 8 of 8.
- Full `YcodeUITests` (under the suite lock, load 30–56): 1006 tests, 12
  failed. My 3 hub tests missed their 5-s picture waits there (the main
  actor is shared by the parallel suites); the waits are now 30-s
  deadlines and the stop checks wait for the requests in flight, and the
  suite passes alone. Unrelated, passing alone: `SimulatorSideR37Tests`,
  `HeadsetHubTests`, `DeviceHubYcrunTests`, `AgentModeUITests`,
  `B5NewProjectUITests.welcomeOpenClosesWelcomeFirst` (time limits under
  load). Unrelated, failing alone too (no editor code changed here; the
  editor is 82 columns where they expect 80):
  `CouncilRound4EditorTests.bandsWrapToThreeRowsPerLine` and
  `.blockRunsAreOneRectanglePerRow`,
  `CouncilRound5EditorTests.splitPanesWrapBeforeTheirOwnMinimaps`,
  `CouncilRound6EditorTests.spaceRuleAtTheSplit`.
- Lint: `ycode/scripts/lint.sh` clean.
- Screenshots: `.build-ide/b6-shots/mac-hub-live-picture.png` (the hub),
  `mac-hub-live-picture-canvas.png`, `mac-hub-live-picture-no-viewer.png`
  (drawn off screen with `cacheDisplay`, so glass is flat and the canvas
  white).

## Candidates

- Reshape the frame to the screen shown (an opened iPhone Duo's inner
  screen), which needs the posture the hub cannot read for a Mac simulator.
- The status capsule covers the picture's middle; a capsule below the
  device (where Start sits) would show the whole picture. Needs a spec
  decision.

## Fix round (2026-12-01): the full-suite failure on the main line

`theLivePictureFillsTheDevicesScreenAndTheCapsuleSaysSo` failed in both of
the main line's full runs: its wait for three pictures ran out after
about 70 s, though the test passes alone in about 7 s.

- **Cause.** In the full suite, other suites hold the main actor for tens
  of seconds at a time (synchronous nested run loops). The wait's deadline
  was wall-clock time. After a stall, the test's own continuation ran
  before the pictures queued behind it on the main queue, found the
  deadline passed, and failed. The app-inactive rule was not involved: the
  tests set `livePicture.isAppActive = { true }`, which is the explicit
  hook for this. Nothing in other suites hides, closes or deactivates the
  hub's window.
- **Fix.**
  - Test: a wait now counts only the time the test actually spends waiting,
    at most `longestStep` (0.1 s) per step, so a stall counts as one step.
    A failure's message now gives the poller's state (requests, pictures,
    shown, canvas state, window, inactive).
  - Code: the poller's two loops each block for their whole life, so they
    now run on threads of their own rather than on Dispatch's shared
    workers.
- **Proof.** Full `YcodeUITests` under the suite lock (load 4–9):
  `DeviceHubLivePictureTests` passed all 4 tests, each in 230–330 s of
  wall time, so the stalls were real. The run had 1036 tests in 244
  suites, with 7 unrelated failures that pass alone. The four editor-wrap
  tests that failed before now pass.

## Review fixes (2026-12-02)

- **S2 (real).** `start()` resolved simctl's path on the caller's thread,
  and the hub calls it on the main thread: the first lookup runs `xcrun`
  (up to 30 s). Now each poller thread resolves the path (one lookup per
  runner, as before), and the generation check before its first request
  sees a stop that came during the lookup. Test:
  `startReturnsAtOnceAndSimctlIsResolvedOnThePollersThreads` (a 1-s lookup:
  `start()` returns within 0.3 s, the lookup runs on a poller thread, and a
  stop during it means nothing is asked).
- **S6 (real).** A loop decided to end inside `nextJob` but counted itself
  out later, under a second lock. A `resetScreens()` in between saw a live
  loop and did not restart, leaving the poller running with no loops. Now a
  loop counts itself out in the same locked step that decides it ends. Test:
  `aResetWhileTheLoopsEndStartsPollingAgain` (every screen times out; the
  second loop's end resets with a screen that answers; pictures must come).
- Both tests fail on the previous poller source (built with only the test
  hook added): `took < 0.3` and the thread check for S2, no pictures for
  S6. With the fixes, the focused suites pass: `SimctlLivePollerTests` 11
  of 11, `DeviceHubLivePictureTests` 4 of 4, `DeviceHubSimctlTests` 8 of 8.
