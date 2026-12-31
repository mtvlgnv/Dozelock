<div align="center">

# Dozelock

**Your Google Authenticator codes, in the Mac menu bar.**

<a href="docs/dozelock.mp4"><img src="docs/dozelock.webp" width="760" alt="Dozelock opening from the menu bar, finding a code and copying it"></a>

**[Download for Mac](https://github.com/mtvlgnv/Dozelock/releases/latest/download/Dozelock.dmg)** · [Watch in full quality](docs/dozelock.mp4)

</div>

Click the padlock or press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>K</kbd>, type a few letters, press <kbd>Return</kbd>. The code is on your clipboard. Or drag a code straight from the list into the box that wants it, and your clipboard stays as it was.

| Light | Dark |
| :---: | :---: |
| <img src="docs/light.png" width="360" alt="Dozelock in light mode"> | <img src="docs/dark.png" width="360" alt="Dozelock in dark mode"> |

## Bring your codes over

<img src="docs/welcome.png" width="300" align="right" alt="Dozelock's first screen, with a button to scan the QR code">

1. On your phone, open Google Authenticator › menu › **Transfer accounts** › **Export accounts**.
2. In Dozelock, press **Scan the QR code** and hold your phone up to the camera.

You can also paste or choose a picture of a QR code, or paste a setup key. Your phone keeps its codes. Accounts you add there later need a new export.

**Won't scan?** Turn your phone's brightness down, or export two or three accounts at a time. That gives the QR code bigger squares.

<br clear="right">

## Lucky codes

<img src="docs/lucky.webp" width="300" align="right" alt="The padlock dancing in a party hat because 777 777 came up">

When a code like 777 777 or 012 345 comes up, the padlock throws a tiny party. About 1 in 840 codes is lucky, so with ten accounts that's roughly one in every 84 times you open it.

<br clear="right">

## Make it yours

Everything is in the **⋯** menu, or a right-click on a code.

- **Logos:** codes named after a known brand show its logo.
- **Pictures:** right-click a code › **Choose Picture** to use your own instead.
- **Lock:** ask for Touch ID before showing codes. It stays open for a minute after you use it.
- **Backup:** save everything to one encrypted file. Restore it from the **+** menu.
- **Shortcut:** swap <kbd>⌃</kbd><kbd>⌥</kbd><kbd>K</kbd> for keys you like better.

## Private by design

- **Offline.** The app is sandboxed without network access, so macOS itself stops it from going online.
- **In your keychain.** Secrets are stored only in the macOS login keychain.
- **Careful with the clipboard.** Copied codes stay on this Mac and are cleared after 60 seconds.

Without the lock, anyone using your unlocked Mac can open Dozelock. Read the [privacy policy](PRIVACY.md).

## Install

Needs an Apple silicon Mac with macOS 26 or later.

1. [Download Dozelock](https://github.com/mtvlgnv/Dozelock/releases/latest/download/Dozelock.dmg) and open it.
2. Drag Dozelock into Applications, then open it from there.

The download is signed and checked by Apple. It has no updater, because the app can't go online. New versions appear under [Releases](https://github.com/mtvlgnv/Dozelock/releases).

### Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/mtvlgnv/Dozelock.git
cd Dozelock
./build.sh --logos install
open /Applications/Dozelock.app
```

Leave out `--logos` for plain letters instead of brand logos.

Without a Developer ID certificate, macOS may ask for keychain access again after each rebuild.

## Develop

Swift and SwiftUI, no dependencies. `project.yml` makes the Xcode project, using [XcodeGen](https://github.com/yonaskolb/XcodeGen).

| Command | What it does |
| --- | --- |
| `./build.sh` | Builds and signs `build/Dozelock.app` |
| `./test.sh` | Checks code generation (RFC 6238), importing, scanning, storage and backups |
| `./test-ui.sh` | Runs the real panel through a script. `./test-ui.sh --extras` covers the lock, pictures and backups, `./test-ui.sh --treats` the lucky codes, `./test-ui.sh --drag` dragging, and `./test-ui.sh --rest` checks that a closed panel does nothing |
| `./build.sh --logos` | Builds it with brand logos next to your codes |
| `python3 Tools/logos.py` | Collects the logos again |
| `./Tools/release.sh` | Makes the download and has Apple check it |
| `open -n build/Dozelock.app --args --demo` | Opens with made-up accounts |

---

Not affiliated with Google. Google Authenticator is a trademark of Google LLC.

Brand logos come from [Simple Icons](https://simpleicons.org). Some have [licenses of their own](https://github.com/simple-icons/simple-icons/blob/develop/data/simple-icons.json). They are trademarks of their owners, who don't endorse this app. Want yours taken out? [Open an issue](https://github.com/mtvlgnv/Dozelock/issues).
