# MyNotch

A native macOS menu-bar app that turns the MacBook notch into an interactive island: Now Playing, a file
tray with AirDrop, calendar with one-click Join, an app & Shortcuts launcher, trackpad swipe gestures, live activities, clipboard history, Pomodoro and to-dos, a camera mirror, and
**Claude Code permission approvals right in the notch**.

Written from scratch in Swift/SwiftUI + AppKit. It has an original design and is not affiliated with any commercial notch app.

- macOS 14+, Apple silicon and Intel (universal build)
- A regular app with its own icon. It shows in the Dock, ⌘-Tab and Force Quit (⌥⌘⎋). Turn off *Show in Dock* in Settings for menu-bar-only
- No third-party Swift packages

## Build & run

```sh
./build.sh            # Debug  → build/DerivedData/Build/Products/Debug/MyNotch.app
./build.sh Release    # Release, universal (arm64 + x86_64)
open build/DerivedData/Build/Products/Debug/MyNotch.app
```

`build.sh` sets `DEVELOPER_DIR` to `/Applications/Xcode.app` so it works even when `xcode-select` points at the
Command Line Tools. Or just open `MyNotch.xcodeproj` in Xcode 16+ and press Run. The project uses
file-system-synchronized groups, so new files under `MyNotch/` are picked up automatically.

The app is ad-hoc signed ("Sign to Run Locally"). To share it, set your Developer ID team in the target's
Signing settings and notarize.

**Install:** copy `MyNotch.app` to `/Applications`, then enable *Launch at login* in Settings.

### Debug switches

| Environment variable | Effect |
|---|---|
| `MYNOTCH_DISABLE_MEDIAREMOTE=1` | Skip the MediaRemote adapter; use the Music/Spotify AppleScript fallback |
| `MYNOTCH_DISABLE_NOW_PLAYING=1` | Don't start Now Playing at all |

## Permissions

MyNotch asks only when a feature needs it:

| Feature | Permission | When |
|---|---|---|
| Calendar | Calendars (full access) | When you click *Allow Calendar Access* in the Calendar tab or Settings |
| Now Playing fallback | Automation → Music / Spotify | First time the fallback talks to a running player |
| AirPods / headphone alerts | Bluetooth | Only after you enable it in Settings → Features |
| Mirror | Camera | First time you click *Show Mirror* |
| Weather | Location (or type a city instead) | First time Home loads with no city set |
| Download progress | Downloads folder | When you turn it on in Settings → Features |
| Clipboard history | On newer macOS versions, possibly *Paste from other apps* | If macOS asks, allow it in System Settings → Privacy & Security |
| Claude Code approvals | None (local Unix socket, mode 0600) | — |

Hover, click and drag detection use mouse event monitors, which need **no** Accessibility permission.

## How to test each feature

1. **Notch window.** Hover the notch: it "peeks" (grows slightly, haptic tick), then springs open to a 640×190 island
   after the hover delay (default 0.15 s). Move away and it closes 0.3 s later. Clicking outside closes it immediately.
   On a Mac without a notch, a black pill sits at top-center. Connect an external display and check Settings → General → *Show on*.
2. **Now Playing.** Play something in Music, Spotify or a browser. The closed island grows wings with artwork and a level meter.
   Open it on Home for artwork, title, scrubber and transport controls. Settings → Features shows which source is active.
3. **File Tray.** Drag a file from Finder toward the notch. It opens on the Tray tab, so drop the file there. Drag tiles back out to
   Finder or Mail. Drop onto the **AirDrop** tile to send files immediately, or click it to AirDrop the whole tray. Items expire
   after the retention period (Settings → Features).
4. **Calendar.** Calendar tab → *Allow Calendar Access*. Create an event in the next hour with a Zoom, Meet or Teams link in
   the location or notes. It appears with a **Join** button, which turns green 10 minutes before the start. Home shows "up next".
5. **Live Activities.** Plug in or unplug power: the wings show a bolt and the percentage for 3 s. Home → quick timer **1m**: the closed
   island shows a countdown, then plays a sound and shows "Done". Enable headphone alerts and connect AirPods.
6. **Clipboard.** Copy some text, a link, a screenshot and a file. Open the Clipboard tab, search, and click a row to copy it back.
7. **Focus.** Focus tab: start a Pomodoro (the closed island shows the countdown) and add to-dos (click the field, type, press Return).
   Data lives in `~/Library/Application Support/MyNotch/focus.json`.
8. **Mirror.** Open the Mirror tab → *Show Mirror*. A mirrored camera preview appears (allow Camera the first time).
   The camera light goes off as soon as the island closes, you switch tabs, or you click ✕.
9. **Claude Code approvals.** Settings → Claude Code → **Install Hook**. This adds a `PermissionRequest` hook to
   `~/.claude/settings.json` and writes a backup first. Restart Claude Code and ask it to do something that needs permission.
   The island opens with **Approve / Deny / Ask in Terminal**. If MyNotch isn't running, Claude Code shows its usual prompt.
   Manual test without Claude Code:
   ```sh
   echo '{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls -la"},"cwd":"'"$PWD"'"}' \
     | /Applications/MyNotch.app/Contents/MacOS/MyNotch --claude-hook
   ```
   Click Approve in the notch. The command prints Claude Code's decision JSON.
10. **Swipe gestures.** With two fingers on the trackpad, swipe down over the notch: it opens. Swipe up over the open
   island's top bar (tabs row): it closes. While music plays, swipe left or right over the closed notch to skip tracks.
   Turn this off in Settings → General → Gestures.
11. **Launcher.** Open the Launcher tab. Click a tile to open the app, file, folder or website, or to run the Apple Shortcut.
   Drag apps or files from Finder onto the tab to pin them, or click **+** for a file picker, a website, or your
   Shortcuts. Right-click a tile to reorder, unpin or reveal it. Pins are kept in `~/Library/Application Support/MyNotch/launcher.json`.
12. **Notes.** Notes tab: click the editor and type. The note list is on the left; right-click a note to copy or delete it. Saved in `notes.json`.
13. **Prompter.** Paste a script with *Edit Script*, then press play. The text scrolls right under the camera. Use the tortoise and hare buttons for speed, and A−/A+ for text size. The island stays open while it plays.
14. **Claude Usage.** Shows tokens for the current 5-hour window and when it resets, today's total by model, a 7-day chart, and recent sessions.
   Read from `~/.claude/projects/*/*.jsonl`, so nothing leaves the Mac. Plan limits aren't in the logs, so they aren't shown.
15. **Timers.** Home → tap 1m twice: two timers run and the closed island counts down the soonest. When one ends, an alarm chimes
   until you press **Stop** or **Repeat**.
16. **Volume and brightness.** Change either one: the closed island shows an icon and a level bar. macOS's own pop-up still appears too.
17. **Downloads** (Settings → Features, opt-in). Download a file in Safari or Chrome: the notch shows progress, then "Done".
18. **Weather and lyrics.** Home shows the temperature and today's high and low (allow Location, or type a city in Settings). While a song
   plays, the line under the title follows the synced lyrics from LRCLIB when they're available.
19. **Convert.** Right-click a tray file → *Convert to*. Images go to PNG, JPEG, HEIC, TIFF or PDF. PDFs go to PNG pages or text. Video goes to MP4, MOV or M4A.
   Documents go to PDF, TXT, RTF, DOCX or HTML. The result appears in the tray.
20. **Also new.** Shake a dragged file to pop the tray open. Press ⌃⌥N (Settings → General) to toggle the island. Hide it while an app is
   full screen. Set the open island's width and height. Reorder tabs in Settings → Tabs.
21. **Settings.** Menu bar icon → Settings…, or right-click the island. Options: launch at login (`SMAppService`), tabs, black or glass,
   hover and close delays.

## How it works (short)

- `Window/`: a borderless, non-activating `NSPanel` at `.mainMenu + 3`, set to join all Spaces and show over full-screen apps.
  The window never resizes: SwiftUI animates a custom `IslandShape` inside a fixed 760×250 transparent window, and transparent
  pixels pass clicks through. Notch size comes from `safeAreaInsets.top` and `auxiliaryTopLeft/RightArea`. Displays are tracked by UUID.
- `Services/`: settings, screen tracking, a shared global/local mouse monitor, AppleScript runner, JSON persistence.
- `Features/<Feature>/`: each feature's service (`@Observable`) and views.
- `Settings/`: settings window, launch at login.

See [ARCHITECTURE.md](ARCHITECTURE.md) for the reference study and design notes.

### Now Playing on macOS 15.4+

Apple restricted *reading* system Now Playing info to entitled processes in macOS 15.4. MyNotch bundles the
BSD-3-licensed [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which runs inside
`/usr/bin/perl` and streams JSON. Transport commands go directly to MediaRemote, because sending commands is still allowed.
If the adapter's self-test fails on your macOS version, MyNotch falls back to Music and Spotify through their distributed
notifications plus AppleScript.

## Credits

- [boring.notch](https://github.com/TheBoredTeam/boring.notch) (GPL-3.0) was **studied for techniques only**. No code was copied.
- [NotchDrop](https://github.com/Lakr233/NotchDrop) (MIT): notch geometry and file-tray ideas.
- [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) (MIT): notch shape and animation ideas.
- Weather from [Open-Meteo](https://open-meteo.com) (CC BY 4.0). Synced lyrics from [LRCLIB](https://lrclib.net).
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) by Jonas van den Berg and contributors
  is bundled unmodified in `Vendor/MediaRemoteAdapter` (license included).
