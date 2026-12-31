# Backup Machine Widget

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Mac desktop widget that shows your backup drive's health and space, and changes how often Time Machine
backs up with one click.

![Healthy drive, daily backups](docs/images/healthy.png)

| Backing up | Drive not connected |
|:---:|:---:|
| ![Backing up, hourly](docs/images/backing-up.png) | ![Drive not connected](docs/images/disconnected.png) |

Unofficial: not made by, affiliated with or endorsed by Apple Inc. Time Machine is their trademark. The
pictures use made-up data.

- **Health**: the drive's SMART status. Teal is healthy, red is failing, stone is disconnected or not
  reported (most network drives).
- **Space**: what's free. A full drive is normal; Time Machine removes old backups as needed.
- **Frequency**: Manual, Hourly, Daily or Weekly. **Manual turns automatic backups off.**

## Before you install

To change the schedule, this app needs two powerful permissions, because macOS gives it no other way:

- **A helper that runs as root**, the Mac's most powerful account.
- **Full Disk Access**, which lets an app read almost everything on your Mac.

[How it's kept safe](#how-its-kept-safe) explains the limits. If you skip both, the widget still shows your
drive and just can't change the schedule.

## What you need

- macOS 26 or later, and a Time Machine drive that's already set up.
- Xcode (free, from the App Store; open it once so it can finish installing) and
  [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
- An Apple developer team with an **Apple Development** certificate. It's how the helper knows a request
  comes from your copy of the app, so there's no version without one. This has been tested with one team; a
  free Apple Account hasn't been tested and may not work.

## Install

1. In Xcode, open **Settings > Accounts**, add your Apple Account, then use **Manage Certificates** to add an
   Apple Development certificate.
2. Find your 10-character team ID. In Keychain Access, open that certificate: it's the **Organizational
   Unit**. It isn't the code in brackets after your name.
3. Click the green **Code** button above, then **Download ZIP**, and open the ZIP.
4. In Terminal, type `cd `, drag the folder in, and press Return. Then run this with your own team ID:
   `TEAM_ID=ABCDE12345 ./build.sh install`
5. Right-click the desktop, choose **Edit Widgets**, and search for Backup Machine.

To change the schedule from the widget, click **Allow Frequency Changes** in the app, then turn on Backup
Machine Widget under **Login Items & Extensions** and under **Privacy & Security > Full Disk Access**.

The widget refreshes about every 15 minutes. To update it soon after you connect a drive, or a backup starts or
ends, turn on **Keep the widget in sync** in the app. It then runs quietly from login, and needs no extra permissions.

## Remove it

1. Choose the schedule you want to keep, and turn off **Keep the widget in sync**.
2. Turn off Backup Machine Widget under Login Items & Extensions, and remove it from Full Disk Access.
3. Remove the widget from the desktop, then move the app to the Trash.

## How it's kept safe

- The root helper can do one thing: set one of the four schedules. Only those four fixed choices are accepted.
- It checks the code signature of whatever calls it, and answers only this app and widget, signed by your
  team. Debug builds are refused, because other programs can take them over.
- Reading your drive's status is done by a separate copy that runs as you, not as root.
- Both quit when idle. Nothing leaves your Mac: the app has no networking of its own.

macOS has no public way to change the schedule, so the helper writes `AutoBackup` and `AutoBackupInterval` in
`/Library/Preferences/com.apple.TimeMachine` and reads them back. A macOS update could break that; the widget
always shows what macOS reports.

## How it works

- `Shared/` the card, its state, and the connection to the helper.
- `Widget/` the widget.
- `App/` the setup window, and the code that draws the pictures and icon.
- `Helper/` one tool that runs as two jobs: status (as you) and schedule (as root).

See [CONTRIBUTING.md](CONTRIBUTING.md) to help out. Released under the [MIT license](LICENSE), with no warranty.
