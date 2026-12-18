# MyNotch: Phase 1A reference study

This is a study of three open-source notch apps, done to decide how MyNotch should be built.
Everything below is a summary in my own words of techniques and public or private APIs. **No code is
copied.** MyNotch's implementation will be written from scratch.

| Repo | Commit studied | License | What it is |
|---|---|---|---|
| `refs/boring.notch` (TheBoredTeam) | `b7611bb` (2026-10-31) | **GPL-3.0** | Full-featured notch app: media, shelf, calendar, HUDs, webcam |
| `refs/NotchDrop` (Lakr233) | `e70b3d7` (2026-05-19) | MIT | Small notch file tray plus AirDrop |
| `refs/DynamicNotchKit` (MrKai77) | `cd0b3e5` (2026-02-18) | MIT | SPM library for temporary notch popovers ("expanded" and "compact" states) |
| `boring.notch/mediaremote-adapter` (ungive/Jonas van den Berg) | vendored | **BSD-3** | Perl + framework bridge to MediaRemote on macOS 15.4+ |

> **Licensing rule for MyNotch:** boring.notch is GPL-3.0. Copying its code would make MyNotch GPL too.
> We use it **only as documentation of what works**, and we re-implement from the underlying Apple APIs.
> We can depend on or adapt the MIT and BSD code (NotchDrop, DynamicNotchKit, MediaRemoteAdapter), with attribution in the README.

---

## 1. The notch window

### 1.1 Window class and flags (side by side)

| | NotchDrop | DynamicNotchKit | boring.notch |
|---|---|---|---|
| Class | `NSWindow` subclass | `NSPanel` subclass | `NSPanel` subclass |
| Style mask | `.borderless, .fullSizeContentView` | `.borderless, .nonactivatingPanel` | `.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow` |
| Level | `.statusBar + 8` | `.screenSaver` | `.mainMenu + 3` |
| collectionBehavior | `.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle` | `.canJoinAllSpaces, .stationary` | same as NotchDrop |
| canBecomeKey | `true` (and it calls `NSApp.activate` on open) | `true` | **`false`** (never steals focus) |
| Other | `isOpaque=false`, `backgroundColor=.clear`, `hasShadow=false`, `isMovable=false` | fades `alphaValue` in and out to hide frame glitches | forces `.darkAqua` appearance; `sharingType = .none` option hides it from screen recording; `isFloatingPanel = true` |
| Window size | full screen width × 200 pt strip at the top | half the screen × half the screen, top-centered | **fixed** 640 × 210 (open size plus 20 pt shadow padding) |

**Common pattern:** all three use a transparent, borderless, non-movable window that never resizes
while it animates. The window is created at (or near) the *maximum* size. The notch shape is drawn inside it
in SwiftUI, and only that shape changes size. This avoids window-resize jank, so all animation stays
in SwiftUI/Core Animation. The fully transparent pixels of a non-opaque borderless window are click-through
by default, so the big window does not block the menu bar. NotchDrop's comment about needing
`opacity(0.001)` to catch drops confirms this. An alpha-0 view receives no events at all.

### 1.2 Full-screen apps and the lock screen

- `.canJoinAllSpaces` + `.fullScreenAuxiliary` + `.stationary` is the **public-API** way to show on every
  Space, including the full-screen Space of another app. All three rely on it.
- boring.notch goes further with **private CoreGraphics Services (CGS / SkyLight)** calls. At launch it creates a
  dedicated CGS space at the maximum absolute level (`CGSSpaceCreate`, `CGSSpaceSetAbsoluteLevel`,
  `CGSAddWindowsToSpaces`) and puts its windows in it, so they stay above full-screen content.
  For the **lock screen** it uses the `SkyLightWindow` package (Lakr233), which delegates the window to the
  lock-screen space via `SLS*` calls loaded with `dlopen/dlsym`. It turns this on only while
  the screen is locked, using the `com.apple.screenIsLocked` / `screenIsUnlocked` distributed notifications.
- **For MyNotch:** start with the public flags only. Add the private CGS-space path behind an
  "experimental: stay above full-screen apps" setting, and only if testing shows the public flags fall short.
  Skip lock-screen display for v1.

### 1.3 Frame math (screen coordinates, origin bottom-left)

All three compute the hardware notch the same way. The approach is simple and correct:

```
hasNotch    = screen.safeAreaInsets.top > 0
              (equivalently, auxiliaryTopLeftArea and auxiliaryTopRightArea are both non-nil)
notchHeight = screen.safeAreaInsets.top
notchWidth  = screen.frame.width
              - auxiliaryTopLeftArea!.width
              - auxiliaryTopRightArea!.width
notchRect   = (x: screen.frame.midX - notchWidth/2,
               y: screen.frame.maxY - notchHeight,
               w: notchWidth, h: notchHeight)
menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
                (0 when the menu bar auto-hides)
window origin = (screen.frame.midX - windowWidth/2, screen.frame.maxY - windowHeight)
```

Details worth copying conceptually:
- boring.notch adds about 4 pt to the computed width so the black shape fully covers the anti-aliased hardware edge.
  NotchDrop instead shrinks its *hit* rect by 4 pt, so hovering exactly on the edge doesn't trigger.
- Use `screen.frame`, not `visibleFrame`, for positioning. The window must sit *over* the menu bar.
- Identify displays by **`CGDisplayCreateUUIDFromDisplayID`** (boring.notch). `NSScreen` instances and
  `CGDirectDisplayID`s are not stable across reconnects, but the UUID is. Persist the user's preferred display by UUID.
- `CGDisplayIsBuiltin` (NotchDrop) finds the internal panel.

### 1.4 The notch shape

DynamicNotchKit and boring.notch use the same idea: a custom SwiftUI `Shape` with two **animatable**
parameters, `topCornerRadius` and `bottomCornerRadius` (via `animatableData: AnimatablePair`):
- The top corners are *concave* "ears": quad curves that flare outward into the menu bar line, so the island
  looks like it grows out of the bezel.
- The bottom corners are normal convex rounded corners.
- Typical values: closed top 6 / bottom 14; open top 15–19 / bottom 20–24.
- A black `Rectangle` with negative padding sits behind the content and is *masked* by the shape, so spring
  overshoot never shows a gap.
- NotchDrop instead builds the ears from rectangles with `blendMode(.destinationOut)`. This works but is clumsier.

**For MyNotch:** write our own `IslandShape: Shape` with animatable radii plus our own corner curve
(continuous or squircle-style rather than plain quad curves, so it looks different).

---

## 2. Hover detection and expand/collapse

Two different strategies:

**A. SwiftUI `.onHover` on the notch view (boring.notch, DynamicNotchKit).**
The hosting view's tracking areas fire even though the app is not active, because non-activating panels still get
`mouseEntered` and `mouseExited`. boring.notch's flow:
1. On hover enter: mark `isHovering`, fire a haptic (`NSHapticFeedbackManager` `.alignment`, or SwiftUI
   `.sensoryFeedback`), then start a cancellable `Task.sleep(minimumHoverDuration)`. If the pointer is still hovering
   when it ends, open.
2. On hover exit: a cancellable 100 ms task, then close, unless a "prevent close" flag is set (share sheet open,
   popover active, drag in progress).
3. Open uses `spring(response: 0.42, dampingFraction: 0.8)`. Close uses a critically damped `spring(response: 0.45, dampingFraction: 1.0)`.
   These are applied as `.animation(_, value: notchState)` on the layout.
4. Optional trackpad gestures: scroll-wheel "pan down to open, pan up to close" through a custom `NSEvent` scroll monitor.

**B. Global event monitors (NotchDrop).**
`NSEvent.addGlobalMonitorForEvents(.mouseMoved / .leftMouseDown / .leftMouseDragged / .flagsChanged)`
feeds Combine subjects. On each move, the app compares `NSEvent.mouseLocation` against the notch rect in screen
coordinates and switches between `closed`, `popping` (a small "I see you" grow plus haptic), and `opened`. Clicking outside the opened rect closes it.
Global *mouse* monitors need **no** Accessibility permission. Only key-event monitoring does.

DynamicNotchKit's animations are `.bouncy(0.4)` to open, `.smooth(0.4)` to close, and `.snappy(0.4)` to morph between states.
Content uses a combined `blur + scale(y: 0.6, anchor: .top) + opacity` transition. NotchDrop uses
`interactiveSpring(duration: 0.5, extraBounce: 0.25)`.

**For MyNotch:** use approach A as the primary trigger. A precise `NSTrackingArea` on the island only
(`.mouseEnteredAndExited, .activeAlways, .inVisibleRect`) is cheap and works without permissions. Use a
B-style **global `.leftMouseDown` monitor** only to close when the user clicks elsewhere. State machine:
`closed → peeking (hover, slight grow + haptic) → open (after hoverDelay, default 0.15 s) → closed (0.3 s after exit)`.
Pause the exit timer while a drag, menu, share picker, or approval prompt is active.

---

## 3. Now Playing on macOS 15.4+

### The problem
`MediaRemote.framework` (private) has always backed system-wide now-playing:
`MRMediaRemoteGetNowPlayingInfo`, `MRMediaRemoteRegisterForNowPlayingNotifications`, and `MRMediaRemoteSendCommand`.
In **macOS 15.4** Apple put the *read* side (`mediaremoted`) behind an entitlement check. Unentitled third-party
processes now get empty info. **Sending commands** (`MRMediaRemoteSendCommand`, `MRMediaRemoteSetElapsedTime`, and
shuffle/repeat) **still works** from any process.

### boring.notch's workaround (via the BSD-3 `mediaremote-adapter`)
- The app bundles `MediaRemoteAdapter.framework`, `mediaremote-adapter.pl`, and a small test client.
- It launches **`/usr/bin/perl`** as a child process: `perl mediaremote-adapter.pl <framework path> stream`.
  `/usr/bin/perl` is an Apple platform binary that `mediaremoted` still accepts as a client. The Perl script loads
  the adapter framework into the Perl process with `DynaLoader`, and the framework registers for MediaRemote notifications.
- The adapter writes **JSON lines** to stdout. Each line is `{ "payload": {...}, "diff": bool }`, with fields like title, artist, album,
  duration, elapsedTime, timestamp, playbackRate, playing, shuffleMode, repeatMode, base64 `artworkData`,
  bundleIdentifier, and parentApplicationBundleIdentifier. With `diff: true`, missing keys mean "unchanged".
- The app reads the pipe in an actor and merges diffs into a `PlaybackState`. Progress is interpolated
  locally: `elapsed + rate × (now − timestamp)`. There is no polling.
- **Commands** go straight to `MRMediaRemoteSendCommand` (resolved with `CFBundleCreate` + `CFBundleGetFunctionPointerForName`).
  Command IDs: play 0, pause 1, toggle 2, next 4, previous 5.
- **Feature detection:** at launch, run `perl … test` with a 10 s timeout. A nonzero exit means the adapter
  is not entitled on this OS, so the app falls back to per-app controllers.
- **Fallback controllers:** Apple Music and Spotify each get their own controller. They listen for
  `com.apple.Music.playerInfo` / `com.spotify.client.PlaybackStateChanged` **distributed notifications**,
  and they query and control the app with **AppleScript** (`NSAppleScript`, which needs `NSAppleEventsUsageDescription` and the
  `com.apple.security.automation.apple-events` entitlement). The AppleScript path is also used for volume and "favorite" in Apple Music.

**For MyNotch:** same overall design, but our own Swift code throughout.
- `NowPlayingService` protocol → `MediaRemoteAdapterSource` (primary), `AppleMusicSource`, `SpotifySource` (fallbacks).
- Bundle the BSD-3 adapter. Either use the prebuilt framework with license text, or better, build it from the upstream
  source (github.com/ungive/mediaremote-adapter) for a universal arm64 + x86_64 binary.
- The mini visualizer in the closed state is *fake*: animated bars driven by `isPlaying`. Real audio capture would
  need a ScreenCaptureKit/audio-tap permission, which is not worth it. All refs do this.
- Optional: pick an accent color from the artwork's average color for the visualizer and progress bar.

---

## 4. File shelf and AirDrop

### NotchDrop (MIT): simple and robust
- **Drop target:** an invisible (`opacity 0.001`) area somewhat larger than the notch has `.onDrop(of: [.data])`.
  `isTargeted` turning true opens the island ("drag to open"). Leaving the opened rect closes it.
- **Ingest:** for each `NSItemProvider`, try `loadObject(ofClass: URL.self)`, then fall back to
  `loadInPlaceFileRepresentation(forTypeIdentifier: UTType.data)`. **Copy** the file into the app's own storage
  (`…/CopiedItems/<uuid>/<filename>`). Copying means the tray keeps working after the source is moved or deleted.
- **Model:** `DropItem { id, fileName, size, copiedDate, previewPNG }` is persisted as JSON in UserDefaults.
  Thumbnails come from `QuickLookThumbnailing` / `NSWorkspace.icon(forFile:)`.
- **Drag out:** `DropItem: Transferable` with a `FileRepresentation` exporter that copies to a temp dir.
  The item view uses `.draggable(item)`.
- **Auto-clear:** a keep interval (1 h / 1 day / … / forever / custom). Expired items are purged at launch.
- **AirDrop:** `NSSharingService(named: .sendViaAirDrop)`, then `canPerform(withItems:)`, then `perform(withItems: urls)`.
  The "AirDrop" drop zone does this immediately on drop. `NSSharingServicePicker` is the generic share sheet.

### boring.notch (GPL): extra pieces worth re-implementing ourselves
- **Drag detection before the window is hit:** a global `.leftMouseDragged` monitor plus `NSPasteboard(name: .drag).changeCount`.
  If the drag pasteboard changed since mouse-down and contains fileURL/url/string, a real content drag is in progress.
  When it enters the open-island rect, the app opens to the shelf tab. This makes "drag toward the notch" feel instant.
- **Sandbox-friendly storage:** security-scoped bookmarks instead of copies (it's sandboxed). It also accepts text and URLs, not only files.
- **Share providers:** it enumerates `NSSharingService.sharingServices(forItems:)` and puts AirDrop first.
  A "prevent close" flag keeps the island open while a share sheet is up.

**For MyNotch:** NotchDrop's copy-in model, stored in Application Support, plus the drag-pasteboard detector,
plus an AirDrop drop target and per-item share. Auto-clear runs on a timer, not only at launch.

---

## 5. Multi-display and Macs without a notch

| | NotchDrop | DynamicNotchKit | boring.notch |
|---|---|---|---|
| Which screens | one: the built-in screen if it has a notch, else `NSScreen.main` | first screen, or the screen under the mouse | the user's choice: **one preferred display** (by UUID; optionally follows `NSScreen.main`) **or all displays** (one window and view model per UUID) |
| Display change | `didChangeScreenParametersNotification` → tear down and rebuild | same | same, but **diffs** the UUID and frame sets first, so it rebuilds only when something actually changed. It also watches `NSWindow.didChangeScreenNotification` |
| No notch | fake 150 × 28 rect | `.floating` style (rounded pill below the menu bar) or a 300 × menuBarHeight fake notch | fake 185-wide notch; height comes from a setting or matches the menu bar height |

**For MyNotch:**
- `ScreenManager` publishes `[DisplayInfo]` (uuid, frame, notchRect?, menuBarHeight, isBuiltin). It diffs on
  screen-parameter changes and on wake (`NSWorkspace.didWakeNotification`, since frames can be stale right after wake).
- `NotchWindowController` per display. Setting: "Show on: built-in display only / main display / all displays".
- No notch: draw a black **pill** at top center (about 200 × menuBarHeight; if the menu bar auto-hides, use a small
  peek tab), with the same island behavior. Hit-testing uses the same rect math with `notchRect` replaced by the pill rect.
- Recompute when the menu bar auto-hide setting or the display resolution changes.

---

## 6. Other features seen in the refs (to be built from scratch later)

| Feature | API used in the refs | Permission |
|---|---|---|
| Calendar | `EKEventStore`, `requestFullAccessToEvents()` (macOS 14+), `predicateForEvents(withStart:end:calendars:)`, `.EKEventStoreChanged` notification | `NSCalendarsFullAccessUsageDescription` (+ legacy `NSCalendarsUsageDescription`), `com.apple.security.personal-information.calendars` |
| Battery | IOKit Power Sources: `IOPSCopyPowerSourcesInfo`, `IOPSCopyPowerSourcesList`, `IOPSGetPowerSourceDescription`, `IOPSNotificationCreateRunLoopSource` (push updates); keys `kIOPSCurrentCapacityKey`, `kIOPSPowerSourceStateKey`, `kIOPSTimeToFullChargeKey`. Low Power Mode via `ProcessInfo.isLowPowerModeEnabled` | none |
| Accessibility / brightness HUD | XPC helper calls `AXIsProcessTrusted`, private `CoreBrightness` | Accessibility (MyNotch doesn't need this for v1) |
| Launch at login | `LaunchAtLogin-Modern` package, which wraps `SMAppService.mainApp` | none |
| Settings persistence | `Defaults` package (sindresorhus) | — |
| Updates | Sparkle | — |

Not present in any ref (our own design): **clipboard history** (poll `NSPasteboard.general.changeCount`
on a 0.5 s timer, since macOS has no clipboard notification), **Pomodoro/to-dos**, and **Claude Code approvals**
(planned: a Claude Code `PermissionRequest`/`PreToolUse` hook script that talks to MyNotch over a Unix domain socket in
Application Support and blocks until the user taps Approve or Deny. The hook JSON contract will be checked against the current Claude Code docs at build time.)

---

## 7. Preliminary takeaways for MyNotch (to be finalized after Phase 1B)

1. **Window:** our own `NotchPanel: NSPanel`, with `[.borderless, .nonactivatingPanel]`, level `.mainMenu + 3` (above the menu bar,
   below system alerts), `[.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`, clear,
   no shadow, fixed size about 700 × 230 (640 × 190 island + shadow/overshoot room), `canBecomeKey` turned on only
   while a text field (to-dos) needs typing. Without that, a non-activating panel never steals focus.
2. **Rendering:** one `NSHostingView` root. The island size and shape radii are driven by a `@Observable` `IslandModel` state
   (`closed / peek / open(tab) / activity(kind)`), animated with springs. `matchedGeometryEffect` moves
   album art and the visualizer between the closed and open layouts.
3. **Services layer** (no SwiftUI): `ScreenManager`, `HoverController`, `NowPlayingService`, `ShelfStore`,
   `CalendarService`, `PowerService`, `ClipboardService`, `FocusTimerService`, `ApprovalServer`.
4. **No sandbox** (Developer ID / local build). Without one, the media adapter's Perl child process, the Unix socket for Claude Code hooks,
   AppleScript to Music/Spotify, and file copies are all simple. Hardened runtime stays on.
5. **Dependencies (SPM):** keep them minimal. `swift-collections` maybe, and possibly `KeyboardShortcuts` later. Write our own
   persistence (`@AppStorage` + Codable JSON in Application Support) and use `SMAppService` directly. No GPL code.
6. **Folders:** `/App`, `/Window`, `/Features/<Feature>`, `/Services`, `/Settings`, `/Resources`.

---

## 8. Final architecture (as built)

Phase 1B (NotchNook analysis) was **skipped**: NotchNook wasn't installed and the REA tools weren't connected.
The design below is based on Phase 1A only.

```
MyNotch/
  App/        Main (also the `--claude-hook` CLI entry), AppDelegate (menu bar item), AppServices (service container + env injection)
  Window/     NotchPanel, IslandModel (closed/peek/open + holds), IslandShape, IslandInteraction (hover/click/drag rules),
              NotchWindowController (one per display), NotchCoordinator (display/placement changes), Root/Closed/Expanded views
  Services/   AppSettings, ScreenManager (UUID-keyed DisplayInfo), PointerMonitor, AppleScriptRunner, Support (paths, JSON, haptics)
  Features/   NowPlaying, Tray, Calendar, LiveActivities, Clipboard, Focus, Approvals, Home
  Settings/   SettingsWindowController, SettingsView, LaunchAtLogin
Vendor/MediaRemoteAdapter   (BSD-3, copied into Contents/Resources by a build phase)
```

Key decisions:
- **Hover via geometry, not tracking areas.** One app-wide set of global and local mouse monitors. Each island compares
  `NSEvent.mouseLocation` with its own closed or open rect in screen coordinates, so hover works the same everywhere.
- **Holds.** Reasons like `drag`, `share` and `approval` keep the island open. Releasing the last hold re-checks the pointer position.
- **Closed-state priority:** Claude Code approval > transient live event > quick timer > Pomodoro > Now Playing.
- **No sandbox.** The app needs the Perl child process, a Unix socket, AppleScript, and `~/.claude/settings.json`. Hardened runtime stays on.
- **Claude Code approvals:** the app binary is its own hook (`--claude-hook`). It sends one JSON line to
  `~/Library/Application Support/MyNotch/claude.sock` and receives one decision line back. A missing app, timeout or
  "Ask in Terminal" produces empty output, so Claude Code shows its normal prompt.
