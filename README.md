<div align="center">

<img src="docs/icon.png" width="112" alt="">

# Smidge

**Your MacBook's notch, turned into a small, quiet Dynamic Island.**

![macOS 27](https://img.shields.io/badge/macOS-27-black?logo=apple) ![Swift 6](https://img.shields.io/badge/Swift-6-black?logo=swift) ![No dependencies](https://img.shields.io/badge/dependencies-none-black) [![MIT license](https://img.shields.io/badge/license-MIT-black)](LICENSE)

**[smidge.cc](https://smidge.cc)**

[Install](#install) · [Features](#everything-it-does) · [Privacy](#privacy)

<img src="docs/hero.png" width="820" alt="The notch opens on hover to show the player, then the clipboard, the calendar and a timer, and closes again with the timer running beside it">

</div>

<br>

Rest the pointer on the notch and it opens. Move away and it closes. Smidge doesn't take focus from the app you are using, and clicks around it go through as usual.

## Drop files on it

Drag anything to the notch and it waits there for 5 minutes, or for as long as you pin it. Drag it back out anywhere, or send it with AirDrop. Your originals are never moved, changed or deleted.

<div align="center"><img src="docs/files.png" width="760" alt="An image is dragged to the notch, which opens and keeps it on the shelf with a countdown"></div>

## See things without opening it

A new song slides out for a moment. So does a color you just picked. A running timer and keep awake stay beside the notch.

<div align="center"><img src="docs/glance.png" width="760" alt="The closed notch shows a new song, a picked color, a running timer and the keep awake cup"></div>

## Set a timer by typing it

Click the time, type the digits, press Return.

<div align="center"><img src="docs/timer.png" width="760" alt="25:00 is typed into the timer, which then counts down beside the closed notch"></div>

## Your music on the lock screen

The song, its cover and the controls sit above your password, on glass that takes the colors of your wallpaper. Turn on lyrics in Settings and the words move along beside the cover.

<div align="center"><img src="docs/lock.png" width="760" alt="The lock screen with a large album cover, playback buttons and moving lyrics above the password"></div>

## Light or dark

Smidge follows your Mac, or stays the way you set it.

<div align="center"><img src="docs/look.png" width="760" alt="The open panel switches between dark and light"></div>

## Everything it does

| Feature | What you get |
| --- | --- |
| **Spotify and Apple Music** | Artwork, seek bar and controls for whichever you played last. No login, and Smidge never opens either app by itself. |
| **Lock screen player** | The song, its cover and the controls above your password, on glass that takes the colors of your wallpaper. Turn it off in Settings. |
| **File shelf** | Holds files and images from your browser. Zip a file, convert an image to JPG or make it smaller, always as a new file. |
| **Screenshots** | Option-Shift-4 freezes the screen so you can drag out an area. It is copied, saved in Pictures/Screenshots and put on the shelf. Your last three screenshots land there by themselves, however you take them. |
| **Lyrics** | The line being sung, on the lock screen player. Off until you turn it on in Settings. |
| **Swipe to skip** | Two fingers left on the notch for the next song, right for the previous one. |
| **Claude Code notices** | One drops from the notch when Claude is done, and when it waits for your answer. Turn them on in Settings. |
| **CPU, RAM and storage** | On Home, measured only while the panel is open. |
| **AirDrop** | Drop a file on the AirDrop side, or send what is on the shelf. |
| **Clipboard** | Your last 10 copied texts. Click one to copy it again. |
| **Calendar** | Today's events from Apple Calendar, read-only. |
| **Timer** | Any length up to 3 hours. |
| **Camera** | A quick look at yourself before a call. It runs only while that tab is open, and nothing is recorded. |
| **Keep awake** | One click stops the Mac from sleeping when idle. |
| **Color picker** | Pick any color on screen and its hex code is copied. |

Anything else can send a notice too, such as a long build:

```sh
make; /Applications/Smidge.app/Contents/MacOS/Smidge done "Build" "my project"
```

It also works over fullscreen apps, respects Reduce Motion, and shows a small floating pill on screens without a notch.

## Install

You need macOS 27 and Xcode 27. There is no ready-made download yet, so you build it yourself with one command:

```sh
git clone https://github.com/mqtlock/smidge.git
cd smidge
./build.sh install
```

Smidge is then in `/Applications` and running. Settings, Launch at Login and Quit are in its menu bar icon.

<details>
<summary>What the first build sets up</summary>

It creates a self-signed certificate in its own keychain, in `~/Library/Application Support/Island Signing`. That keeps macOS from asking for permissions again after every build. Your login keychain is not touched.

</details>

## Privacy

No accounts, analytics or tracking. Smidge fetches Spotify album artwork from the internet. If you turn on lyrics, it also sends the song and artist to [lrclib.net](https://lrclib.net) while your Mac is locked. Nothing else goes online. Clipboard history stays in memory, is never written to disk, and skips entries that password managers mark as private. The Claude Code switch adds two hooks to `~/.claude/settings.json`, keeps a copy of the file as it was, and takes them out again when you turn it off.

It is light: about 40 MB of memory, and under 1% of one processor core while closed (14-inch MacBook Pro, M5).

Smidge asks for each permission only when you first use that feature, and the rest keeps working if you say no.

| Permission | Used for |
| --- | --- |
| Automation (Spotify, Music) | Showing the current song and controlling playback |
| Calendars | Showing today's events |
| Paste from Other Apps | Clipboard history |
| Screen Recording | Taking a screenshot with Option-Shift-4 |
| Camera | Showing you yourself in the Camera tab |
| Files and Folders | Previewing screenshots, if macOS asks |

## Development

```sh
swift test          # unit tests
./build.sh debug    # debug build in build/Smidge.app
```

Debug builds can show any state with sample data. The flags are in [`Demo.swift`](Sources/Smidge/Demo.swift):

```sh
SMIDGE_DEMO=home,light build/Smidge.app/Contents/MacOS/Smidge
```

The animations on this page show the real app with sample data, on a drawn desktop with a drawn pointer. [`record-tour.swift`](scripts/record-tour.swift) films them.

Good places to start reading are [`NotchController.swift`](Sources/Smidge/NotchController.swift) for the window and hover logic, and [`RootView.swift`](Sources/Smidge/RootView.swift) for the shape and its animation.

## License

[MIT](LICENSE). Smidge is not affiliated with Apple or Spotify.
