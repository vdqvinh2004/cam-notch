# CamNotch

A menu bar app that turns the MacBook notch into a Dynamic Island: what is playing, your next event, calls, screen
recording, downloads and AirDrop, held files and system notices, in the native macOS style. Part of the Cam Group apps,
with [CamLid](https://github.com/vdqvinh2004/cam-lid) and [cam-face](https://github.com/vdqvinh2004/cam-face), and uses
[CamKit](https://github.com/vdqvinh2004/cam-kit) for Settings, language and updates.

Requires macOS 15 or later on Apple silicon. Developed and checked on macOS 27.

## What it shows

- **Live activities.** The closed island shows the most important one beside the camera: a track with its waveform,
  the next event with the minutes left, a call or screen recording with its time, the app using the microphone or
  camera, a download or AirDrop with its progress, held files with their count. A second activity appears as a bubble,
  with +N when more are under way. Hover (or swipe down) to open it.
- **Pages.** Now Playing with artwork and controls, the live event with Join for meetings, a Live page for calls,
  capture and transfers, the File Tray and local weather.
- **Notices.** Volume and brightness, audio output and Bluetooth devices, Mac and peripheral battery, Focus, calendar.
- **Lock screen.** Optional widgets below the clock: the player, battery, Bluetooth batteries, Focus, weather and the
  next event.
- **Compact island** (Settings › General) shows only the icon beside the camera.
- English and Vietnamese.

## Install

1. Download `CamNotch-<version>-macos-arm64.zip` from [Releases](https://github.com/vdqvinh2004/cam-notch/releases),
   unzip it and move **CamNotch.app** to `/Applications`. Later versions install from Settings › Updates.
2. The app is not notarized (no Apple Developer account). Open it once, then choose **Open Anyway** in
   *System Settings › Privacy & Security*, or run `xattr -dr com.apple.quarantine /Applications/CamNotch.app`.
3. Calendar, location and Bluetooth are asked for only when you turn those features on.

## Privacy

Nothing leaves the Mac except the update check (GitHub, once a day, can be turned off) and, when you turn Weather on,
your location rounded to about 1 km sent to [Open-Meteo](https://open-meteo.com/). Calendar notices carry counts, not
event names. The File Tray keeps references to your files, not copies.

## Build

```sh
swift test
sh scripts/build-app.sh          # build/CamNotch.app, ad-hoc signed
sh scripts/release.sh            # a release in CamKit's update format (needs the release certificate)
sh scripts/release.sh --adhoc    # a local test build, never published
```

`CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA sh scripts/build-app.sh` adds the QA scenes (`CAMNOTCH_QA=call,files=3,…`) used
for screenshots. The design rules are in [DESIGN.md](DESIGN.md) and [docs/](docs).

## Credits

- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause) for Now Playing; its licence
  ships in the app.
- Weather data by [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).

## License

MIT, see [LICENSE](LICENSE). Security reports: [SECURITY.md](SECURITY.md).
