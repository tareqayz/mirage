# Mirage

A small native menu bar replacement for macOS 27, made for [AeroSpace](https://github.com/nikitabobko/AeroSpace). It sits straight on the wallpaper, and its dropdowns are Liquid Glass tiles with real Mac controls.

![The five dropdowns at night](docs/night.png)
![The five dropdowns by day](docs/day.png)

<sub>Networks, devices and weather in these pictures are made up.</sub>

## What it does

- **Workspaces:** every AeroSpace workspace with windows, with the icons of the apps in it. Click one to go there.
- **Agents:** how many AI agents are working, with an orange dot when one waits for you. The dropdown lists Claude Code and Codex sessions; a click opens the session's app, and in iTerm its tab. Other AI apps are listed with whether they're open.
- **The notch:** it widens while music plays, when an agent needs you and when one has finished longer work. Point at it or click it for the sessions and the player. Over full-screen apps it only shows when an agent needs you, for a few seconds.
- **Focus:** the current Focus, and a click to switch it, also for one or two hours.
- **Battery:** level, time left, charger, Low Power Mode, capacity and cycles.
- **Wi-Fi, Sound, Bluetooth, Weather, Calendar:** a dropdown each. Switch networks and sound outputs, connect devices, see batteries, change the volume.
- **Apple menu:** About, System Settings, Lock, Sleep, Restart, Shut Down.
- **Surprise switches:** when another program pulls you to a different workspace, the bar says "Figma brought you here" and offers a way back. Useful when AI agents open apps while you work.
- Colours follow light and dark mode, and the text turns dark on a pale wallpaper.

## Install

You need:

- macOS 27 and Swift 6.4 (Xcode or its command line tools)
- AeroSpace, running
- Two fonts: `brew install --cask font-sketchybar-app-font font-hack-nerd-font`
- The system menu bar set to hide automatically (System Settings → Menu Bar)

Then:

```sh
git clone https://github.com/tareqayz/mirage.git
cd mirage
make install
```

This builds the app, puts it into `~/Applications`, starts it and links the `mirage` and `who-switched` tools into `~/.local/bin`. Mirage starts at login from then on; you can turn that off in System Settings → General → Login Items.

With an Apple Development certificate in your keychain, macOS remembers the app's permissions between builds. Without one it asks again after each build.

## Permissions

macOS asks for each one the first time you use the feature. Everything else works without them.

| Permission | Why |
| --- | --- |
| Location | macOS only tells apps the names of Wi-Fi networks if they may use your location. Mirage doesn't read the location itself. |
| Bluetooth | To list and connect your devices. |
| Automation | To open the Restart and Shut Down dialogs, and to show an agent's tab in iTerm. |

Focus and Low Power Mode can only be switched through Apple's Shortcuts app. The Focus and Battery dropdowns offer to add a shortcut named "Mirage Helper" for that; click Add Shortcut when Shortcuts shows it.

## Privacy

Mirage has no account and no tracking. Its only request goes to [wttr.in](https://wttr.in) for the weather, which guesses your place from your internet address.

Surprise switches are noted in `~/Library/Logs/Mirage/switches.log` on your Mac.

For the agents, Mirage reads the state, title and times of sessions in `~/.claude/sessions` and `~/.codex`. None of it leaves your Mac. Neither does what you are playing, which the notch shows.

## Shortcuts and tools

- `mirage restart`, `mirage status`, `mirage sound` and so on control it from a terminal. `mirage help` lists everything.
- `open -g mirage://sound` opens or closes a dropdown. Also: `agents`, `focus`, `battery`, `wifi`, `bluetooth`, `weather`, `calendar`, `close`, and `back` to undo a surprise switch.
- `who-switched` lists which apps came to the front in the last few minutes and which program asked for it.
- `make test` runs the tests. `make check-clicks` checks that every part of the bar receives clicks; run it after a macOS update.

## Limits

- Mainly tested on one 14-inch MacBook Pro with a notch, on macOS 27.3.
- There is no settings file. Items, colours and sizes are in the source.
- App icons come from the icon font. An app it doesn't know gets its first letter in a tile; you can pick an SF Symbol for it in `Sources/Mirage/Design/AppIcons.swift`. After updating the font, `make icons install` picks up its new icons.
- The Bluetooth power switch and `who-switched` use macOS functions that Apple doesn't document, so an update could break them.

- Agents: Codex doesn't record when it waits for you, so it only shows as working or idle. Agents that run in the cloud don't show. Claude Code and Codex don't document the files Mirage reads.
- The notch needs a display that has one. macOS has no official way to see what other apps play; Mirage asks a private framework through `/usr/bin/perl`, so an update could break the music part.
- Focus: the list has Apple's standard modes unless Mirage has Full Disk Access. A change made elsewhere can take five minutes to show in the bar. A timed Focus only ends while Mirage is running.

## Credits

- The rules that keep the bar clickable are adapted from StableBar by Sebastien Graf and Steve Mendes Reis (MIT, see `Support/StableBar-LICENSE`).
- The way to read what is playing: idea from [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter).
- App icons: [sketchybar-app-font](https://github.com/kvndrsslr/sketchybar-app-font).

MIT licensed, see [LICENSE](LICENSE).
