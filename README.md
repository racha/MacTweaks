# MacTweaks

MacTweaks is a menu bar app for macOS 14 and later. It has two parts, Pad and Bar.

This is a beta. It has been used on one MacBook Pro with Apple silicon and macOS 26, so expect problems on other Macs. Please report them under Issues, with your Mac model and macOS version.

## Install

You need a Mac with Apple silicon and macOS 14 or later.

1. Download `MacTweaks.zip` from [Releases](https://github.com/racha/MacTweaks/releases), open it and move MacTweaks to your Applications folder.
2. Open MacTweaks. macOS blocks it, because the beta isn't signed with an Apple Developer certificate or checked by Apple.
3. Open System Settings, Privacy & Security, scroll down to Security and choose Open Anyway next to MacTweaks. If you would rather not do that, build it yourself as described under [Build and run](#build-and-run).
4. Allow Accessibility when MacTweaks asks for it. [Accessibility](#accessibility) says what it is for.

After installing a newer beta, macOS asks for Open Anyway and Accessibility again.

Before you delete MacTweaks, choose Quit MacTweaks in its menu. That takes the spaces for widgets out of the Dock.

## Pad

Hold a key (right ⌘ by default) and the trackpad becomes a control pad: sliders along the edges, a row of buttons at the top and a space in the middle for drawing shapes. Let go and it is a normal trackpad again.

Slide along the buttons to choose one and lift to run it, or move down into the middle to cancel. The trackpad vibrates as you go: volume and brightness feel stronger towards 100 %, and other sliders the further you move. Settings sets how strong the vibrations are and how often a bump comes while you slide. It can also play the macOS volume sound when you change the volume, which is off by default.

Each app can have its own layout. Settings has templates to start from, and layouts can be exported and imported as `.mactweakspad` files. Files exported by HoldPad (`.holdpad`) import too.

## Bar

Bar puts widgets inside the macOS Dock, left of Downloads and the Trash. Click a widget for its quick action, or hold it to open its card. The card closes when the pointer leaves it and its widget. It stays open if the Dock hides while the pointer is on the card. Some widgets have buttons of their own. Choose and order the widgets in Settings, up to 12 spaces: Now Playing takes 4, Timer 3, Up Next and Activity 2 each, and the others 1.

Widgets and their cards are always dark. The Flat and Transparent styles don't change them.

Now Playing shows the song from Music or Spotify, with its cover, and controls that player. For songs from Spotify, MacTweaks downloads the cover over HTTPS from Spotify's image servers (`scdn.co`). It sends no cookies and keeps the last 20 covers in memory only. This is the only thing MacTweaks uses the internet for. Music hands over its covers on your Mac.

Bar is off at first. Turning it on adds blank spaces to the Dock and restarts it, which takes about a second. A thin line right of the widgets has a small space of its own. Before the first change, MacTweaks saves the Dock's settings as `Dock-before-Bar.plist` in `~/Library/Application Support/MacTweaks`. The note is saved there too, as `note.txt`.

Turning Bar off or choosing Quit MacTweaks takes the spaces out again. If MacTweaks ends in another way, such as at logout, they stay in the Dock and the next launch uses them. If something doesn't fit, for example after you drag a space out of the Dock, the Bar page says so and doesn't change the Dock until you choose Repair.

Bar needs Accessibility and the Dock at the bottom of the screen.

## Settings

Opening MacTweaks shows its settings. When macOS opens it at login, it stays in the menu bar.

Settings has two styles, which the Pad's indicator follows too. Transparent blurs what is behind the window. Flat uses solid surfaces.

## Build and run

You need Xcode with Swift 5.10 or later.

```bash
scripts/build-app.sh debug   # or release
open build/MacTweaks.app
swift test
```

The app icon is drawn by a script. After changing it, run `swift scripts/make-icon.swift Resources/AppIcon.icns`.

Settings are stored in `~/Library/Application Support/MacTweaks/config.json`. MacTweaks was called HoldPad before. If there are no settings yet, the first launch copies them from `~/Library/Application Support/HoldPad/config.json` and leaves that file as it is. To try something without touching them, use another file. For example:

```bash
open -n build/MacTweaks.app --args --config /tmp/mactweaks-test.json
```

## Accessibility

MacTweaks needs Accessibility to see the key, hold the pointer still and send shortcuts, and to see where the Dock shows the spaces for widgets. In the settings, open the Pad or Bar page and choose Allow Accessibility…. This removes the entry from an earlier build, opens the list in System Settings and shows a card with the MacTweaks icon. Drag the icon into the list, and turn MacTweaks on if it's off. It starts working within a second, without a relaunch.

The build script signs the app ad hoc, and macOS then forgets the permission after every rebuild. To keep it, create a certificate once: in Keychain Access, choose Certificate Assistant, Create a Certificate, name it `MacTweaks Dev` and pick the type Code Signing. The script uses it when it is there.

## Probe

The probe prints live touches and tests holding the pointer still on your hardware. It needs Accessibility too.

```bash
build/MacTweaks.app/Contents/MacOS/MacTweaks --probe
```

## Simulator

The simulator plays a script of keys, touches and clicks into the real engine and on-screen indicator. It needs no trackpad and no permission.

```bash
swift build
for script in scripts/simulations/*.json; do
	.build/debug/MacTweaks --simulate "$script" --screenshots /tmp/mactweaks --dry-run
done
```

Every script runs in both indicator modes and both positions. `--dry-run` prints the actions and haptics instead of performing them. The pointer really is held still while a script holds the key. Without `--dry-run` the actions are real: `volume.json` and `brightness.json` change the level and put it back, while `button.json` and `browse.json` control your music and `circle.json` opens Mission Control.

## Private frameworks and Dock settings

MacTweaks reads the trackpad and drives its vibration motor through Apple's private MultitouchSupport framework, and sets display and keyboard brightness through DisplayServices and CoreBrightness. A macOS update can break these, and the App Store doesn't accept them. They are loaded while MacTweaks runs, so if one is missing the app still opens: without MultitouchSupport the pad doesn't work, and without the other two brightness changes in steps. If only the motor can't be used, MacTweaks falls back to the system's haptics, which have no strengths.

The blank spaces in the Dock use its own settings, which Apple doesn't document. A macOS update can break Bar. Pad doesn't depend on it.

## Licence

[MIT](LICENSE)
