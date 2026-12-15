<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/icon-dark.png">
  <img src="docs/assets/icon-light.png" alt="CamNotch app icon" width="128" height="128">
</picture>

# CamNotch

**Your MacBook notch, alive.**

A menu bar app that turns the notch into a Dynamic Island: live activities beside the camera, a bubble for the next
one, and system notices, in the native macOS style.

[![Download the latest release](https://img.shields.io/github/v/release/vdqvinh2004/cam-notch?style=for-the-badge&label=Download&logo=apple&color=F28C28)](https://github.com/vdqvinh2004/cam-notch/releases/latest)

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-black)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Install](#install) · [Features](#features) · [Privacy](#privacy) · [Build](#build-from-source)

<img src="docs/assets/island.png" alt="The closed island shows a FaceTime call with its timer; a bubble beside it shows a screen recording, +1 more" width="760">

</div>

## Features

- **Live activities beside the camera.** The island shows the most important thing going on: a track with its
  waveform, the next event with the minutes left, a call or screen recording with its timer, the app using the
  microphone or camera, a download or AirDrop with its progress, files you hold.
- **A bubble for the next one.** A second activity sits in a bubble beside the island, with **+N** when more are
  running, so two activities stay in sight at once.
- **Hover to open.** Hover or swipe down for full pages: Now Playing with controls, the live event with *Join* for
  meetings, a Live page for calls, capture and transfers, the File Tray and weather.
- **System notices** in the island: volume, brightness, audio output, Bluetooth devices and their batteries, Mac
  battery, Focus.
- **Lock Screen widgets** (optional): player, batteries, Focus, weather and the next event below the clock.
- English and Tiếng Việt.

<table>
  <tr>
    <td width="50%"><img src="docs/assets/live.png" alt="The Live page: a FaceTime call, a screen recording and a download at 62%"></td>
    <td width="50%"><img src="docs/assets/calendar.png" alt="The calendar page: the current meeting with 20 min left and Open Calendar"></td>
  </tr>
  <tr>
    <td align="center"><sub>Live: calls, recording and transfers together</sub></td>
    <td align="center"><sub>The event under way, with the time left</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/assets/notice.png" alt="A notice in the island: AirPods Pro connected, battery 76%" width="760"><br>
  <sub>A device notice: AirPods connected, with their battery</sub>
</p>

## Install

Requires **macOS 15 or later on Apple silicon**. CamNotch has no Apple Developer ID, so macOS blocks the first launch.
You do these steps once.

1. Download `CamNotch-<version>-macos-arm64.zip` from the
   [latest release](https://github.com/vdqvinh2004/cam-notch/releases/latest).
2. Unzip it and drag **CamNotch.app** to **Applications**.
3. Open CamNotch. macOS says it cannot verify the app: click **Done**, not *Move to Trash*.
4. Open **System Settings › Privacy & Security**, scroll down, click **Open Anyway** next to CamNotch and confirm with
   your password. CamNotch opens.

<details>
<summary>Or clear the block in Terminal</summary>

```sh
xattr -dr com.apple.quarantine /Applications/CamNotch.app
```

</details>

<details>
<summary>Check the download first</summary>

Each release's notes list the zip's SHA-256 and the app's code hash.

```sh
shasum -a 256 ~/Downloads/CamNotch-*-macos-arm64.zip                  # must match the release notes
codesign -dv --verbose=2 /Applications/CamNotch.app 2>&1 | grep Authority   # Authority=CamLid Release Signing
```

</details>

**Updates** install from *Settings › Updates*, checked against the same certificate, so you do not repeat these steps.
Calendar, location and Bluetooth are asked for only when you turn those features on.

## Privacy

- Nothing leaves the Mac except the update check to GitHub (daily, can be turned off) and, with Weather on, your
  location rounded to about 1 km, sent to [Open-Meteo](https://open-meteo.com/).
- Calendar notices carry counts, not event names. The File Tray keeps references to your files, not copies.

## Build from source

```sh
swift test
sh scripts/build-app.sh          # build/CamNotch.app, ad-hoc signed
sh scripts/release.sh            # a signed release (needs the release certificate)
```

`CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA sh scripts/build-app.sh` adds the staged QA scenes used for the screenshots
(`CAMNOTCH_QA=call,files=3,…`). Design rules: [DESIGN.md](DESIGN.md) and [docs/](docs).

## Credits

[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause) for Now Playing; weather by
[Open-Meteo](https://open-meteo.com/) (CC BY 4.0).

## License

MIT, see [LICENSE](LICENSE). Security reports: [SECURITY.md](SECURITY.md).

---

<div align="center"><sub>
Part of the Cam apps: <a href="https://github.com/vdqvinh2004/cam-lid">CamLid</a> · <b>CamNotch</b> ·
<a href="https://github.com/vdqvinh2004/cam-face">cam-face</a>, built on <a href="https://github.com/vdqvinh2004/cam-kit">CamKit</a>.
</sub></div>
