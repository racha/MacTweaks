<div align="center">

<img src="docs/icon.png" width="128" alt="MacTweaks icon">

# MacTweaks

Turn the trackpad into a control pad, and put live widgets inside the Mac's own Dock.

[![Release](https://img.shields.io/github/v/release/racha/MacTweaks?label=version&color=7a5cff)](https://github.com/racha/MacTweaks/releases)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-3fb2ff)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-only-ff5f8f)
[![MIT licence](https://img.shields.io/badge/licence-MIT-ffa24a)](LICENSE)

**[Download](https://github.com/racha/MacTweaks/releases/latest)** · [Install](#install) · [Pad](#pad) · [Bar](#bar) · [Privacy](#privacy)

<img src="docs/bar.gif" width="900" alt="The Dock with MacTweaks widgets. The pointer starts the song on the Now Playing widget, then its card opens above the Dock.">

</div>

MacTweaks is a free menu bar app with two parts. Use either one or both.

## Pad

<img src="docs/pad.gif" width="900" alt="While the right Command key is held, a finger on the trackpad changes the volume, presses a button and draws a circle. The indicator on screen shows each step.">

Hold a key (right ⌘ by default) and the trackpad becomes a control pad. The pointer stays where it is. Let go and it's a normal trackpad again.

- **Slide along an edge** to change volume, brightness, zoom, playback position and more.
- **Slide along the top row** to choose a button and lift to press it. Move down into the middle to cancel.
- **Draw a shape** in the middle to run an action, such as a circle for Mission Control. You can teach it your own shapes.
- **Feel it.** The trackpad vibrates as you go. Volume and brightness get stronger towards 100 %. Settings has the strength and how often the bumps come.

Every app can have its own layout. There are templates to start from, and you can export a layout and share it as a `.mactweakspad` file. Double-click such a file to add its layout.

## Bar

<img src="docs/cards.png" width="900" alt="Cards for Now Playing, Timer, Battery, Activity and Sound.">

Bar puts widgets inside the macOS Dock, left of Downloads and the Trash. They grow with the icons and hide with the Dock. Click a widget for its quick action, or hold it to open its card.

| Widget | Shows | Click |
|---|---|---|
| Now Playing | What plays in Music, Spotify or a browser, such as YouTube, with its cover and playback buttons | Open the card |
| Timer | Time left | Start or pause |
| Battery | Charge | Open Battery settings |
| Up Next | Your next calendar event | Open Calendar |
| Activity | Processor and memory use | Open Activity Monitor |
| Sound | Volume | Mute |
| Keep Awake | Whether your Mac may sleep | Turn on or off |
| Clipboard | How many texts you copied | Open the last 20 |
| Calculator | | Open the calculator |
| Note | Its first line | Open the note |

Choose and order the widgets in Settings. There is room for 12 spaces: Now Playing takes 4, Timer 3, Up Next and Activity 2 each, and the others 1.

<details>
<summary>What Bar changes in your Dock, and how to undo it</summary>

<br>

Bar is off at first. Turning it on adds blank spaces to the Dock and restarts it, which takes about a second. A thin line right of the widgets has a small space of its own. Before the first change, MacTweaks saves the Dock's settings as `Dock-before-Bar.plist` in `~/Library/Application Support/MacTweaks`.

Turning Bar off or choosing Quit MacTweaks takes the spaces out again. If MacTweaks ends in another way, such as at logout, they stay in the Dock and the next launch uses them. If something doesn't fit, for example after you drag a space out of the Dock, the Bar page says so and doesn't change the Dock until you choose Repair. If it can't tell its spaces from blank spaces of your own, it offers to remove them all.

Bar needs the Dock at the bottom of the screen.

</details>

## Settings

<img src="docs/settings-pad.png" width="900" alt="The Pad page of the settings: a picture of the trackpad with its buttons, edges and shapes, and the actions for the right edge beside it.">

<img src="docs/settings-bar.png" width="900" alt="The Bar page of the settings: a Dock with the chosen widgets, and cards for all ten widgets below it.">

The sidebar has Pad, Bar and General.

- **Pad** shows your trackpad. Click a part of it, such as an edge or a button, and its settings appear on the right. Below the pad are the key to hold, the vibrations and what you see on screen. Your layouts are in the row at the top, and **+** adds one for another app.
- **Bar** shows your Dock. Drag widgets into it, move them around, or drag them out to remove them. Clicking a widget in the list adds or removes it too. The real Dock changes when you choose **Apply changes**.
- **General** has the style, Flat or Transparent, and Open at login. The Pad's indicator follows the style too.

Opening MacTweaks shows its settings. When macOS opens it at login, it stays in the menu bar.

## Install

You need a Mac with Apple silicon and macOS 14 or later.

1. Download `MacTweaks.zip` from the [latest release](https://github.com/racha/MacTweaks/releases/latest), open it and move MacTweaks to your Applications folder.
2. Open MacTweaks. macOS blocks it, because it isn't signed with an Apple Developer certificate or checked by Apple.
3. Open System Settings, Privacy & Security, scroll down to Security and choose **Open Anyway** next to MacTweaks. If you would rather not do that, [build it yourself](docs/DEVELOPMENT.md).
4. In Settings, choose **Allow Accessibility…** at the top of the Pad page and drag the MacTweaks icon into the list that opens. It starts working within a second.

Now Playing follows Music and Spotify right away. For videos in a browser it needs a small helper inside the app, and MacTweaks leaves that off while macOS still marks the app as downloaded. To turn it on, quit MacTweaks, run this in Terminal and open it again:

```bash
xattr -dr com.apple.quarantine /Applications/MacTweaks.app
```

This removes the download mark, so macOS no longer checks this copy of MacTweaks before opening it. Everything else works without it.

After installing a newer version, macOS asks for Open Anyway and Accessibility again.

> [!IMPORTANT]
> Choose Quit MacTweaks in its menu before you delete it. That takes the spaces for widgets out of the Dock.

## Known limits

MacTweaks has been used on one MacBook Pro with Apple silicon and macOS 26, so expect problems on other Macs. It uses private parts of macOS to read the trackpad, make room in the Dock and see what plays in a browser, and a macOS update can break them. Please [report problems](https://github.com/racha/MacTweaks/issues) with your Mac model and macOS version.

## Privacy

- **Accessibility** lets MacTweaks see the key, hold the pointer still, send shortcuts and find its spaces in the Dock.
- **Internet:** for Spotify songs, MacTweaks downloads the cover over HTTPS from Spotify's image servers (`scdn.co`). It sends no cookies and keeps the last 20 covers in memory only. This is the only thing it uses the internet for.
- **Now Playing** asks macOS what is playing, which includes the titles of videos in your browser. That stays in memory on your Mac.
- **Clipboard** only collects after you add the widget. The texts stay in memory and are gone when you quit. It skips what apps mark as secret, but not every app marks passwords.
- **Your settings and your note** stay on your Mac, in `~/Library/Application Support/MacTweaks`.

## Development

Building, the simulator and the private frameworks are described in the [development notes](docs/DEVELOPMENT.md).

The pictures on this page are drawn from the app's own views with made-up songs and numbers. The Dock, icons and trackpad around them are illustrations.

## Licence

[MIT](LICENSE)
