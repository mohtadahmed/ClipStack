# ClipStack

A small, open-source clipboard history for macOS, like **Win + V** on Windows.
It lives in the menu bar, remembers what you copy, and pops up a searchable list
with **⇧⌘V**.

- Text and image history (up to 50–1000 items, configurable)
- Global shortcut (⇧⌘V by default; ⌃⌘V, ⌥⌘V or ⌃⌥⌘V also available)
- Search, keyboard navigation, ⌘1–⌘9 quick pick
- Pin items so they're never trimmed or cleared
- Pastes straight into the app you were using (optional)
- Skips passwords: ignores content marked as concealed/transient by password
  managers (1Password, Bitwarden, KeePassXC, etc. — see nspasteboard.org)
- Pause recording from the menu bar
- Launch at login
- No network access, no telemetry. History stays on your Mac in
  `~/Library/Application Support/ClipStack/`

Requires macOS 13 or later. Pure Swift (AppKit + SwiftUI), no dependencies.

## Build and install

You only need Apple's Command Line Tools (or full Xcode):

```bash
xcode-select --install
```

Then, from this folder:

```bash
./build-app.sh --install
```

This builds `build/ClipStack.app`, copies it to `/Applications` and starts it.
A clipboard icon appears in the menu bar.

## First run: permissions

To paste automatically into the app you were typing in, ClipStack sends a ⌘V
keystroke, which needs **Accessibility** permission. macOS will ask on first
launch: open **System Settings → Privacy & Security → Accessibility** and turn
on **ClipStack**.

If you'd rather not grant it, turn off **Paste Automatically** in the menu.
Picking an item then just copies it, and you press ⌘V yourself.

If macOS asks whether ClipStack may **paste from other apps**, choose
**Allow** — reading the clipboard is the whole point of the app.

> Rebuilt the app and auto-paste stopped working? Each build gets a new ad-hoc
> signature, so remove ClipStack from the Accessibility list (–) and add it again.

## Usage

| Key | Action |
| --- | --- |
| ⇧⌘V | Open / close the history |
| type | Search |
| ↑ ↓ | Move selection |
| ↩ | Paste selected item |
| ⌘1 … ⌘9 | Paste item 1–9 |
| ⌘P | Pin / unpin |
| ⌘⌫ | Delete item |
| esc | Close |

Right-click an item for Pin/Delete. The menu bar icon has recent items, pause,
shortcut and history-size settings, launch at login, and Clear History.

## Run from source while developing

```bash
swift run
```

(Launch at Login only works from the bundled `.app`.)

## Project layout

```
Sources/ClipStack/
  ClipStackApp.swift      app entry, menu bar menu, paste flow
  ClipboardMonitor.swift  polls NSPasteboard for new copies
  HistoryStore.swift      history model + JSON/PNG persistence
  HistoryPanel.swift      floating search panel (AppKit + SwiftUI)
  HotKey.swift            global shortcut (Carbon RegisterEventHotKey)
  Paster.swift            sends ⌘V via CGEvent
Resources/Info.plist      bundle info (menu-bar-only app)
build-app.sh              builds and signs ClipStack.app
```

## License

MIT — see [LICENSE](LICENSE).
