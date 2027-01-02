<img src="Resources/AppIcon.png" alt="" width="128" align="right">

# TilingMac

**Automatic tiling for macOS with a main window and a stack.**

TilingMac is a Swift menu bar app. It arranges standard windows on each monitor automatically. A single window fills almost the whole screen. With several windows, the main window takes 60 % on the left by default and the others share the space on the right. The layout is inspired by River's `rivertile`.

```text
┌───────────────────┬────────────┐
│                   │  Window 2  │
│    Main window    ├────────────┤
│        60 %       │  Window 3  │
└───────────────────┴────────────┘
```

The app is in English, and in German when German is your first system language.

## Status

**0.3.6.** Install it with Homebrew or build it from source. It has been used daily on an Apple silicon Mac with macOS 27 and three displays. The project targets macOS 13 or later.

- **Ten workspaces** with a clickable indicator in the menu bar. **1**, **2** and **3** are always shown; other numbers appear while their workspace is active or holds windows.
- **Layouts per monitor and workspace.** Main window, ratio, rotation, mirroring and order can all be changed.
- **Always as main window.** Rules decide which windows take the main tile when they appear, such as a Teams call. A rule applies to one app and optionally to window titles that contain, or do not contain, some text. A rule wins over the saved position, also after TilingMac restarts. While the window stays open you can move it around as usual.
- **Native tabs** (for example in Terminal) keep their window's place and workspace when you switch tabs.
- **Floating apps.** The exception list starts with System Settings and SonicWall Mobile Connect and can be edited in the menu.
- **Local restore.** TilingMac saves the active workspace, window assignments and layouts. When an app is reopened and TilingMac cannot recognise its window, the app's last assignment is used.
- **Fast switching.** TilingMac parks the windows of inactive workspaces outside the usable screen area and brings them back when you switch. In a local test, the windows of the target workspace were in place about 150–165 ms after they started moving.

### Known limitations

- Some global shortcuts do not work reliably yet. Affected combinations and apps are tracked in [issue #1](https://github.com/tissanr/tiling-mac/issues/1). `⌘` plus a number is taken system-wide on purpose and can override, for example, tab selection in browsers.
- Mission Control shows windows small, because the parked windows of the other workspaces are laid out as well. Turn on **System Settings → Desktop & Dock → Mission Control → Group windows by application** to fix this.
- Workspaces are virtual and live inside one macOS desktop. Depending on the window and the display arrangement, a thin strip of a parked window can stay visible at a screen edge.
- Dialogs and native full-screen windows are left alone. Apps can enforce a minimum size; when a window is larger than its tile, the menu names the app. TilingMac does not reopen closed apps when it restores a workspace.

## Install with Homebrew

```sh
brew install tissanr/tap/tilingmac
tilingmac
```

Homebrew builds the app from source on your Mac. You need the Xcode Command Line Tools (`xcode-select --install`). The first run of `tilingmac` links the app into `~/Applications` and starts it; after that Spotlight finds it too. To start it at login, add TilingMac under **System Settings → General → Login Items**.

macOS ties Accessibility access to the app's signature. A local build is only signed ad hoc, and that signature changes with every build. So on its first run `tilingmac` creates a self-signed code signing certificate, "TilingMac Local Signing", in your login keychain and signs the app with it. The certificate stays on your Mac and only ever signs your own build. With it, the signature and with it the access stay the same across updates. If macOS asks whether `codesign` may use the key, choose **Always Allow**.

After `brew upgrade tilingmac`, quit TilingMac and run `tilingmac` once, so the new build is signed before it starts. To keep the ad hoc signature instead, set `TILINGMAC_NO_SIGNING=1`; then access has to be granted again after every update.

## Build from source

You need macOS and a Swift 5.9 or later toolchain with the macOS SDK. Run in the project folder:

```sh
make app
open .build/TilingMac.app
```

Or let `make install` copy the app to `~/Applications` (choose another place with `make install INSTALL_DIR=…`), and from then on start only that copy. Because the path changes, Accessibility access has to be granted once more.

On first launch, allow **TilingMac** under **System Settings → Privacy & Security → Accessibility**. The TilingMac menu links there directly with **Open Accessibility settings**. If the numbers do not show up in the menu bar, check under **System Settings → Menu Bar** that TilingMac is allowed to appear.

## Using it

**Left-click** a number to switch workspaces. **Right-click** opens the menu with the status, **Bring back a window**, mirroring per monitor, **Floating apps**, **Always as main window**, **Window gap** and **Pause tiling**.

- **Bring back a window** lists every window that is hidden right now, with its workspace, and any window that got stuck outside the screens. Click one to show it on the active workspace, where it then belongs. If an app is marked *not responding*, macOS cannot move its window either; clicking it offers to quit and reopen the app.
- **Window gap** applies between windows and to the screen edge. Choose 0, 3, 7, 12, 16 or 24 pt, or a custom value up to 64 pt. The default is 7 pt.
- **Always as main window → Rule for the active window …** creates a rule for the window in front. The dialog shows its title and offers *Title contains*, *Title does not contain* or *All windows of the app*. For Teams calls, *title does not contain* with text that only appears in the title of the main Teams window works well.
- **Paused**, TilingMac releases its global shortcuts and brings the windows of all workspaces back onto the screen. When you resume, they go back to their workspaces.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘1` to `⌘0` | Switch workspace |
| `⌥⌘1` to `⌥⌘0` | Move the active window and switch to that workspace |
| `⌃⌘J` / `⌃⌘K` | Focus the next or previous window |
| `⌃⌘Return` | Make the focused window the main window |
| `⌃⌘⇧K` / `⌃⌘⇧J` | Move the focused window one place forward (towards the main window) or back |
| `⌃⌘H` / `⌃⌘L` | Shrink or grow the main area by five percentage points |
| `⌃⌘R` | Rotate windows: window 2 becomes the main window, the others move up, the old main window goes last |
| `⌃⌘⇧R` | Turn the layout: in the stack, the main area moves left, top, right, bottom; in three columns, the main column moves left, middle, right |
| `⌃⌘S` | Swap the first two tiled windows |
| `⌃⌘M` | Mirror the main area to the other side (in three columns: swap left and right) |
| `⌃⌘T` | Switch layout: stack, three columns, three columns with window 2 below the main window |

**Layouts.** `⌃⌘T` cycles each monitor through three layouts modelled on well-known tiling window managers:

- *Stack* (default, like `rivertile` or xmonad's `Tall`): the main window on one side, the others stacked beside it. `⌃⌘⇧R` turns the main area to the left, top, right or bottom; `⌃⌘M` mirrors it.
- *Three columns* (like xmonad's `ThreeColMid`/`ThreeCol`, Amethyst's "3Column Middle/Left/Right", dwm's `centeredmaster`): the main window in one column, the others spread over the other two, filling the column next to the main window first. `⌃⌘⇧R` moves the main column from left through middle to right; `⌃⌘M` swaps left and right.
- *Three columns, 2 below*: like *three columns*, but window 2 sits as a flat, wide window under the main window (30 % of the column height). It applies from four windows on, so no side column stays empty.

`⌃⌘H` / `⌃⌘L` change the width of the main area. With only two windows the stack is always used. The layout is saved per monitor and workspace.

Layout shortcuts act on the monitor of the focused window. If no managed window has focus, they act on the monitor under the pointer. The menu reports combinations that macOS refused to register.

## Development

```sh
swift test
```

`Sources/TilingLayout` holds the layout maths and the geometry for parking windows. `Sources/TilingMac` holds window control through the macOS Accessibility API, the menu bar, global shortcuts and the saved workspace state. Interface text goes through `tr(english, german)` in `Localization.swift`.

`make app` signs local builds ad hoc by default. For a stable signature, put an existing code signing identity in `.signing.local.mk` as `SIGN_IDENTITY := certificate name`, or pass `make app SIGN_IDENTITY="certificate name"`. Switching from an ad hoc signature to a certificate may require granting Accessibility access again.

Changes reach `dev` through pull requests, tested by GitHub Actions. [AGENTS.md](AGENTS.md) has the rules, [docs/pipeline.md](docs/pipeline.md) the jobs that work on the issues.

## Making a release

1. Raise the version in `AppInfo.plist` (`CFBundleShortVersionString` and `CFBundleVersion`).
2. The icon is drawn by `scripts/make-icon.swift`. After changing it, run `make icon` and commit `Resources/`.
3. Tag `main` and create the release: `git tag v0.3.6 && git push origin v0.3.6`, then `gh release create v0.3.6`.
4. In the tap [`tissanr/homebrew-tap`](https://github.com/tissanr/homebrew-tap), put the tag archive's URL and its SHA-256 into `Formula/tilingmac.rb` (`curl -sL <url> | shasum -a 256`).

## License

MIT, see [LICENSE](LICENSE).
