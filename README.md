# EZGG Multi-Stream Chat

An OBS Studio plugin that puts **Twitch, Kick, YouTube, Rumble, Razo and TikTok chat in one dock**, keeps a list of everyone who followed, subbed, gifted, donated or raided, and (in the Full version) shows alerts on stream.

It's EZ Chat from [EZGG Live](https://github.com/TheMishez/EZ-Broadcast), made to work in the normal OBS Studio.

**Download:** https://themishez.github.io/EZGG-Multi-Stream-Chat-Plugin/

## Two versions

| | **EZGG Multi-Stream Chat** | **EZGG Multi-Stream Chat Lite** |
|---|---|---|
| EZ Chat dock (every platform in one chat, settings) | ✓ | ✓ |
| Chat on stream (overlay), click a message to show it | ✓ | ✓ |
| EZ Events dock (who followed, subbed, gifted, donated, raided) | ✓ | ✓ |
| Follows, subs, gifts, donations and raids highlighted in chat, your box color | ✓ | ✓ |
| Combined viewer count | ✓ | ✓ |
| Overlay look: text size, dark box / faint box / text only, icons and badges on or off | ✓ | ✓ |
| Hide bots (Nightbot, StreamElements, BotRix… or your own list) and !commands, off until you turn it on | ✓ | ✓ |
| First-time chatters and messages that mention you highlighted in the dock | ✓ | ✓ |
| Two YouTube streams at once (e.g. horizontal and vertical): both chats, viewers added up | ✓ | ✓ |
| **Alerts that pop up on stream** (pictures, GIFs, sounds, EZ animated alerts) | ✓ | |
| Goal bars, Starting Soon / BRB / Ending screens, webcam frame | ✓ | |

**Lite is only chat and events**, for streamers who already have their own alerts. It stays that way: new EZ Chat features are left out of Lite unless they're chat or events.

Installing one replaces the other, and your settings are kept.

## Install

1. Close OBS.
2. Download **EZGG-Multi-Stream-Chat-Setup** (or **-Lite-Setup**) from [Releases](https://github.com/TheMishez/EZGG-Multi-Stream-Chat-Plugin/releases/latest) and run it.
3. Open OBS. Turn on **EZ Chat** and **EZ Events** in the **Docks** menu, then drag them where you like.
4. In EZ Chat, click the gear and fill in the platforms you stream to.

Needs **OBS Studio 30 or newer on Windows** (64-bit). Uninstall from Windows' **Apps** settings.

**Chat on stream:** in EZ Chat's settings, copy the overlay URL and add a **Browser** source in OBS with it. Under **Overlay** pick the text size and background; **Bots & commands** hides bot messages (tick **Hide bot messages** to turn it on); **Highlights** marks first-time chatters and mentions in the dock.

**If EZ Chat says it can't connect:** restart OBS. EZGG Live has EZ Chat built in, so if you also use EZGG Live, close it before using this plugin.

## How it works

- The plugin (`ezgg-multi-stream-chat.dll`) starts **EZ Chat** (`ez-chat.exe`, a small local web server on `127.0.0.1:17770`) when OBS starts, and stops it when OBS closes, even if OBS crashes.
- The **EZ Chat** and **EZ Events** docks show its pages (`/` and `/tracker`) in OBS's built-in browser.
- Installed to `%ProgramData%\obs-studio\plugins\ezgg-multi-stream-chat`. Your settings, events and uploads live in `%APPDATA%\EZGG Multi-Stream Chat`.
- EZ Chat's code is in [EZ-Broadcast/ez-chat](https://github.com/TheMishez/EZ-Broadcast/tree/main/ez-chat), shared with EZGG Live. This repo builds it with `-X main.product=plugin` (plus `-tags lite` for Lite).

## Building

GitHub Actions builds both installers on every push (download them from the run's artifacts) and publishes a release when you push a tag like `v1.0.0`.

To build on Windows yourself, from a Visual Studio x64 developer PowerShell with Go, CMake and Inno Setup 6:

```powershell
git clone https://github.com/TheMishez/EZ-Broadcast ..\EZ-Broadcast
./scripts/build.ps1 -Version 1.0.0 -EzBroadcast ..\EZ-Broadcast
iscc /DAppVersion=1.0.0 /DEdition=full /DIconFile=..\EZ-Broadcast\branding\ezgg-live.ico installer\ezgg-multi-stream-chat.iss
iscc /DAppVersion=1.0.0 /DEdition=lite /DIconFile=..\EZ-Broadcast\branding\ezgg-live.ico installer\ezgg-multi-stream-chat.iss
```

`deps.json` pins the OBS version the plugin is built against (the oldest one it supports) and which EZ-Broadcast branch or tag EZ Chat comes from.

`third_party/obs-browser/browser-panel.hpp` is from [obs-browser](https://github.com/obsproject/obs-browser) (GPL-2.0), at the version OBS 30.0.2 ships.
