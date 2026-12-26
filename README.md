# Isle

Your MacBook's notch, turned into a small, quiet Dynamic Island. Native Swift and SwiftUI, no dependencies.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/home-light.png">
  <img src="docs/home-dark.png" alt="Isle open on Home: album art, player controls and the next calendar event" width="620">
</picture>

Closed, Isle is the notch. Rest the pointer on it and it opens. Move away and it closes. It never takes focus from the app you are using (except while you type a timer length), and clicks around it go through as usual.

## What it does

- **Spotify and Apple Music.** Artwork, scrubbing and playback controls for whichever you played last. A new song's title slides out for a moment. No API key or login, and Isle never launches either app.
- **File shelf.** Drag files or browser images to the notch, then drag them out anywhere. Each stays 5 minutes unless you pin it. The files you drop are never moved, changed or deleted.
- **Screenshots.** Your last three land on the shelf by themselves.
- **File actions.** Zip a file, convert an image to JPG or make it smaller. The result is always a new file.
- **AirDrop.** Drop a file on the zone, or send what is on the shelf.
- **Clipboard.** Your last 10 copied texts, kept in memory only. Entries that password managers mark as concealed or transient are skipped.
- **Calendar.** Today's events from Apple Calendar, read-only.
- **Timer.** Click the time and type any length up to 3 hours. The countdown sits beside the notch.
- **Keep awake.** One click stops the Mac from sleeping when idle.
- **Color picker.** Pick any color on screen and its hex code is copied.

![Files, Clipboard, Calendar and Timer](docs/sections.png)

![Closed: music playing, a new song, and a running timer with keep awake on](docs/closed.png)

Isle follows the system's light or dark mode, and you can fix it to either in Settings. It respects Reduce Motion. Screens without a notch get a small floating pill instead.

## Install

You need macOS 27 and Xcode 27. There is no prebuilt download, so build it yourself:

```sh
git clone https://github.com/mqtlock/isle.git
cd isle
./build.sh install
```

This builds Isle, puts it in `/Applications` and opens it. Settings, Launch at Login and Quit are in its menu bar icon.

The first build creates a self-signed certificate in its own keychain, in `~/Library/Application Support/Island Signing`. It keeps macOS from asking for permissions again after every build. Your login keychain is not touched.

## Permissions

Isle asks for each one only when you first use that feature. Everything else keeps working if you say no.

| Permission | Used for |
| --- | --- |
| Automation (Spotify, Music) | Reading the current song and controlling playback |
| Calendars | Showing today's events |
| Paste from Other Apps | Clipboard history |
| Files and Folders | Previewing screenshots, if macOS asks |

## Privacy

No accounts, analytics or tracking. The only thing Isle fetches from the internet is Spotify album artwork, from the address Spotify gives it. Clipboard history is never written to disk.

## Development

```sh
swift test          # unit tests
./build.sh debug    # debug build in build/Isle.app
```

Debug builds can show any state with sample data, which is how the pictures above were made:

```sh
ISLE_DEMO=home,light build/Isle.app/Contents/MacOS/Isle
ISLE_DEMO=files,shelf build/Isle.app/Contents/MacOS/Isle
ISLE_DEMO=selftest build/Isle.app/Contents/MacOS/Isle   # clicks through the panel and prints results
```

All the flags are in [`Demo.swift`](Sources/Isle/Demo.swift). Good places to start reading are [`NotchController.swift`](Sources/Isle/NotchController.swift) for the window and hover logic, and [`RootView.swift`](Sources/Isle/RootView.swift) for the shape and its animation.

## License

[MIT](LICENSE). Isle is not affiliated with Apple or Spotify.
