# Auto Clicker

A small native auto clicker for Apple Silicon Macs, written in Swift and SwiftUI.

- Fixed click interval (hours / minutes / seconds / milliseconds) or a random interval range,
  with one-tap presets for the common speeds
- Left, right, or middle mouse button
- Repeat N times or until stopped
- Global start/stop hotkey (default ⇧⌘S); click the hotkey button and press a new shortcut to change it
- Clicks are skipped while the pointer is over the app's own window, so Stop is always reachable
- Menu bar item with live status, click count, and start/stop, so the window can stay closed.
  Closing the window keeps the app running in the menu bar; quit from that menu (or ⌘Q)

## Building

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
scripts/build.sh              # build Release and install to /Applications
scripts/build.sh --no-install # build only
```

To work in Xcode, run `xcodegen generate` and open `AutoClicker.xcodeproj`. The project file is
generated from `project.yml`, so make project setting changes there.

## Permissions

Auto Clicker needs **Accessibility** access to send clicks to other apps
(System Settings › Privacy & Security › Accessibility). The app shows a banner with a shortcut to
that pane until access is granted.

## Code signing

macOS ties the Accessibility permission to the app's code signature. Builds are signed with a
local self-signed identity named **AutoClicker Local Signing** (kept in
`~/Library/Keychains/autoclicker-signing.keychain-db`) so the signature — and the permission —
survives rebuilds. `scripts/build.sh` runs `scripts/setup-signing.sh`, which creates that identity
the first time and unlocks its keychain on every build, using a random password it keeps in your
login keychain, so you never get a keychain password prompt. To use your Apple ID instead, set `CODE_SIGN_IDENTITY` to `Apple Development`
and `DEVELOPMENT_TEAM` to your team ID in `project.yml`.

The app isn't sandboxed (sandboxed apps can't post mouse events), so it can't be distributed
through the Mac App Store.
