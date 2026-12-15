# Security policy

CamNotch is a menu bar app with no helper, no root component and no backend. Please report problems privately.

## Reporting a vulnerability

Use GitHub's private vulnerability reporting: **Security › Report a vulnerability** on the repository
(<https://github.com/vdqvinh2004/cam-notch/security/advisories/new>). Please do not open a public issue for a security
problem. Include the macOS version, the CamNotch version, what you did and what happened. This is a one-person
project: expect a first answer within about a week.

## What is in scope

- Anything that makes the app send data off the Mac beyond the update check (GitHub, when you click Check for Updates
  or once a day if the daily check is on, and the release download you start with *Update to <version>*) and, with
  Weather on, the location rounded to about 1 km sent to Open-Meteo over HTTPS.
- Calendar notices showing more than counts, or the File Tray copying files instead of keeping references.
- The hardware key HUD (Settings, off by default) doing more than it says. With the Accessibility permission it taps
  only system-defined key events (brightness, volume, media) for the current session, stops on sleep, screen lock and
  session change, and returns the keys to the system when turned off.
- The lock screen widgets. They use the private SkyLight framework to show a window above the lock screen. CamNotch must
  never lock or unlock the Mac, and never draw over the login controls. Their optional keep-awake
  holds only an idle display-sleep assertion, for the minutes set, and releases it after.
- Now Playing. CamNotch runs the bundled mediaremote-adapter with `/usr/bin/perl` to read what is playing. It must
  read nothing else and run no other program.
- Brightness. CamNotch loads the private DisplayServices framework to read and set display brightness, and only that.

## Verifying a download

Releases are signed with the project's own certificate, not an Apple Developer ID, and are not notarized. Updates are
installed only after the zip's SHA-256, the signing certificate, the bundle identifier and the version are checked
(CamKit's update format). Compare the SHA-256 of the zip with the release notes, or build it yourself from the tagged
commit.

## Supported versions

Only the newest release.
