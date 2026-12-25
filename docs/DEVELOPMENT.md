# Development notes

## Build and run

You need Xcode with Swift 5.10 or later.

```bash
scripts/build-app.sh debug   # or release
open build/MacTweaks.app
swift test
```

The app icon is drawn by a script. After changing it, run `swift scripts/make-icon.swift Resources/AppIcon.icns`.

Settings are stored in `~/Library/Application Support/MacTweaks/config.json`. MacTweaks was called HoldPad before. If there are no settings yet, the first launch copies them from `~/Library/Application Support/HoldPad/config.json` and leaves that file as it is. Layouts exported by HoldPad (`.holdpad`) can be imported too. To try something without touching them, use another file. For example:

```bash
open -n build/MacTweaks.app --args --config /tmp/mactweaks-test.json
```

## Signing

The build script signs the app ad hoc, and macOS then forgets the Accessibility permission after every rebuild. To keep it, create a certificate once: in Keychain Access, choose Certificate Assistant, Create a Certificate, name it `MacTweaks Dev` and pick the type Code Signing. The script uses it when it is there.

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

Now Playing gets songs from Music and Spotify directly. For browsers and all other apps it uses a small helper, `Sources/PlaybackHelper`, which asks macOS what is playing through the private MediaRemote framework. macOS answers only its own programs, so the helper runs inside `/usr/bin/perl` and shows up as Perl in Activity Monitor. It starts with the widget and ends with MacTweaks. Nothing it reads leaves the Mac. A macOS update can stop it, and then the widget shows only Music and Spotify. `scripts/build-app.sh` puts the helper into the app, so it's missing after a plain `swift build`. While the app is marked as downloaded (`com.apple.quarantine`), MacTweaks doesn't start the helper, because macOS may refuse to load it.

The blank spaces in the Dock use its own settings, which Apple doesn't document. A macOS update can break Bar. Pad doesn't depend on it.
