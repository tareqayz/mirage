# Mirage

The bar and its dropdowns: a native Swift app (SwiftUI in AppKit panels, macOS 27+), installed as `~/Applications/Mirage.app`. The bar is the "Mirage v1" design (transparent, glyphs and text straight on the wallpaper with a 1 pt shadow); the dropdowns are columns of separate Liquid Glass tiles, like Control Center.

- `make install` builds, signs with the first Apple Development certificate (so macOS keeps the app's permissions between builds), installs and restarts it. The app registers itself to start at login. `make test` runs the unit tests. `make check-clicks` asks macOS which window gets a click on every part of the bar; run it with the desktop in view after macOS updates and after changes in `Window/`.
- `open -g mirage://sound` opens or closes a dropdown (`agents`, `focus`, `battery`, `wifi`, `sound`, `bluetooth`, `weather`, `calendar`), `mirage://close` closes it, and `mirage://back` undoes a surprise switch. `mirage://island` opens or closes the notch. For testing it with made-up data: `mirage://island/music`, `/needs`, `/finished`, `/all`, `/full` (as over a full-screen app) and `/off`. For testing: `mirage://appearance/day|night|auto` and `mirage://sky/light|dark|auto` (the bar's text colour).
- Logs: `log show --last 5m --predicate 'subsystem == "local.mirage.bar"'` (window levels), `~/Library/Logs/Mirage/switches.log` (surprise switches).

Sources (`Sources/Mirage/`):
- `Bar/`: `Bars` (one bar per display, `Model`, what a press does), `BarView` (the items), `BarItem` (hit areas).
- `Window/`: the panels, and `BarLevelKeeper` with its pure rules in `TopOfScreen` (adapted from StableBar, MIT).
- `Dropdowns/`: `Dropdowns` (opening, switching, keyboard), `Tiles` (building blocks), one file per dropdown, `AppleMenu` (a real `NSMenu`).
- `Island/`: the notch. `IslandState` holds the rules for what shows when, `IslandShape` the sizes and hit area, `Island` connects them to the agents, the player and the mouse, `IslandView` draws. Its window (`Window/IslandPanel`) is at level 27 and the only one allowed over full-screen apps.
- `Services/`: one observable class per data source. They follow macOS notifications and `aerospace subscribe`; only the open dropdown polls.
- `Switches/`: "Figma brought you here · Back" when a workspace switch isn't explained by anything the user did.
- `Design/`: `Palette` (Day, Night, and the navy variant for bright wallpapers) and `AppIcons` (app name → glyph from the font's own list, `Support/icon_map.json`, else an SF Symbol or letter tile). `make icons` updates the list.

Things that took measuring:
- **Clicks.** While the menu bar auto-hides on a display with a notch, MenuBarAgent keeps an invisible full-width window at level 25 over it, which takes every click. The bar sits at level 26 while that window is there, and at level 3 while the real menu bar (level 24) shows.
- The dropdown is one transparent, display-wide window. Glass takes clicks, transparent parts pass them on. It becomes key without activating Mirage, so AeroSpace never notices it (accessory apps aren't tiled).
- Closing uses `orderOut` with the window server's own fade, so the next key press already reaches the user's app.
- The bar's text turns navy when macOS would draw dark menu bar text. An empty status item (0 pt) shows that choice in its window's `effectiveAppearance`.
- `AppleFontSmoothing = 0` in the app's own defaults keeps the text as thin as SketchyBar's.
- macOS gives Wi-Fi names only to apps with the Location permission. Everything else comes from CoreWLAN in milliseconds; `system_profiler SPAirPortDataType` takes 12 s.
- `CGEventSource.secondsSinceLastEventType` moves in steps of half a second, and counts keys that software posts at the hardware level as hardware. Clicks do name their sender (`eventSourceUnixProcessID`, 0 = hardware), without any permission. That's why Mirage offers a way back but never takes the focus back by itself.
- IOBluetooth calls its connect and disconnect selectors on a queue of its own, once Bluetooth is allowed. They have to be `nonisolated`, or Swift stops the app at launch.
- Focus and Low Power Mode go through `Helper`, a shortcut Mirage generates and the user adds. Shortcuts' Focus action can't take its Focus from a variable, so each mode has its own branch. Reading `~/Library/DoNotDisturb/DB` needs Full Disk Access; `Focus` uses it if it can. Never put a signed shortcut into the repo: it names its signer.
- Claude Code keeps `~/.claude/sessions/<pid>.json` current: `status` is `busy`, `idle` or `waiting` (with `waitingFor`). Codex logs `task_started`, `task_complete` and `turn_aborted` in its rollout files, and nothing when it waits for an approval.
- Read the output of long-running tools with `Shell.lines`, never `FileHandle.bytes`: Foundation reads all of those in one queue, and the quiet music helper once held up AeroSpace's events that way.
- MediaRemote answers only Apple's own programs. `Support/NowPlaying` is a small library that `/usr/bin/perl` loads; it prints JSON on every change and takes commands on stdin. `osascript` can read the title too, but gets no change notifications.
- Pointing at the top 5 pt brings the menu bar down, also when you point at the notch. The open island then narrows to the notch beside the menus and stays wide only below them.
- Terminals start shells through `login`, which belongs to root: `proc_pidinfo` refuses it, `sysctl` doesn't.
- `networksetup -setairportnetwork` exits with 0 when it fails.
- SF Symbols has no Bluetooth glyph; the bar takes it from Hack Nerd Font.
- `Support/mirage` is the command line tool. It sends `mirage://` links, so a new dropdown needs a word there too.
- `Support/who-switched` is copied into the app; `SwitchLog` parses the first three columns of its table.
