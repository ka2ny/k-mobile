# k-hole for iPhone

The native app around the phone app. Its screens are the phone app's own (Home, Remote, k-beam, Agents, Projects,
Assistant, Wallpaper, the floating menu: served by the computer's khole-web, one design for both); the app adds what a
web page can't do on an iPhone:

- **Pairing by one scan** of the code Settings > Remote > Pair a phone shows (`https://<computer>:<port>/#ticket=…`), or
  by the computer's address. The app keeps a computer only once k-hole has answered there; when it can't be reached
  later, the app says why and offers another try or another computer.
- **Setting up a k-chain** (the companion board) over Bluetooth: pick the board, type the six-digit code on its screen,
  give it your Wi-Fi. The contract is ka2ny/k-chain-os `k-moon/docs/phone-setup.md` (Espressif's provisioning,
  Security 1); the app keeps neither the code nor the password, and pairing with the computer stays on the board.
- **Widgets** on the Home Screen and the Lock Screen (agents that need you, the computer's battery or free space), from
  the readings the phone app's Home already took: a widget never asks the computer.
- **The Share Sheet's k-beam**: anything shared from another app goes to the computer through k-beam, in parts, so a long
  video fits. It leaves the phone's inbox only when the computer has it.
- **Big files from k-beam**: what is too big for the page to hold (over 64 MB) is written to disk as it comes, then offered
  in the system's sheet (`Downloads.swift`). It needs k-hole open while it downloads.

## Build

A Mac with Xcode 16.4 (the PX13 can't build iOS). Codemagic pins Xcode 16.4, XcodeGen (`tools/xcodegen.sh`
fetches one release) and ESPProvision (`exactVersion` in `project.yml`): bump them by hand, in a commit.

```sh
ios/tools/xcodegen.sh && open ios/KHole.xcodeproj
```

`KHoleTests` holds the unit tests for the pure parts (pairing addresses, `khole://` links, the share inbox, the
readings); `xcodebuild … test` (Product > Test) runs them, and Codemagic does.

To run it on an iPhone, set your team in `project.yml` (`DEVELOPMENT_TEAM`): an Apple Developer account for TestFlight;
a free Apple ID installs from Xcode for seven days.

Without a Mac: Codemagic (`codemagic.yaml`, started by hand) builds it for the simulator, runs the unit tests, keeps
screenshots and the build logs, and packs an unsigned IPA. Whoever signs that IPA must give all three parts (the app, the
widgets, the Share Sheet) the App Group `group.os.khole`: without it the widgets stay empty and sharing can't reach the
app, and both say so.

## Words

Every word is lowercase, in k-hole's seven languages: `Shared/Localization/<language>.lproj` (one table for the app, the
widgets and the Share Sheet). `python3 -m pytest -q tests` checks on any computer that each language has every word the
Swift files show.

## How the page and the app talk

[docs/PWA-HOOKS.md](../docs/PWA-HOOKS.md) has every message. Only the paired computer's own pages are heard; any other
address opens in Safari.
