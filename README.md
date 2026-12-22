<p align="center"><img src="art/icon.png" width="140" alt=""></p>

<h1 align="center">FrontTube</h1>

An unofficial YouTube player for the **jailbroken Apple TV 3**, in the style of YouTube's 2018 TV app. Native, up to 1080p, and it needs nothing but the jailbreak.

| | |
|---|---|
| ![Search](docs/screenshots/search.png) | ![Results](docs/screenshots/results.png) |
| ![Player](docs/screenshots/player.png) | ![Up next](docs/screenshots/up-next.png) |

*Thumbnails and videos in the screenshots belong to their creators.*

## Features

- Search with suggestions, and recent searches
- Sign in for your recommendations, subscriptions, library and history; videos resume where you left off
- Quality choice, seek previews, suggestions, "Up next" autoplay
- Its own tile on the home screen
- Automatic updates, signed, installed after you close the app (can be turned off)
- [Your own icons and pictures](docs/ASSETS.md)
- Log export for bug reports, straight from the TV to your phone

## Install

You need an Apple TV 3 on Apple TV software 7.x with a jailbreak that includes MobileSubstrate.

**From Cydia or apt:** add the repo `http://cydia.aestvus.xyz/`, then install **FrontTube**. Over SSH, as root:

```sh
echo "deb http://cydia.aestvus.xyz/ ./" > /etc/apt/sources.list.d/fronttube.list
apt-get update
apt-get install atv-fronttube
```

Use `http://`, not `https://`: the Apple TV's old software cannot open modern secure addresses in Cydia.

**By hand:** download the `.deb` from the [releases page](../../releases), copy it to the Apple TV and run:

```sh
dpkg -i atv-fronttube_*_iphoneos-arm.deb
```

The home screen restarts and the FrontTube tile appears. To remove it: `dpkg -r atv-fronttube` (`-P` also removes your settings and sign-in).

The first start after installing can take about a minute: the Apple TV is busy after its home screen restarts. Later starts are quick.

## Tested on

| Apple TV | Model | Software | Network | |
|---|---|---|---|---|
| Apple TV 3 (2013) | A1469, AppleTV3,2 | 7.9 (iOS 8.4.4) | | Works. The one it was developed on |
| Apple TV 3 (2012) | A1427, AppleTV3,1 | 7.9 (iOS 8.4.4) | Wi-Fi | Works. Installing, home, search, playback up to 1080p, settings, log export |

Also checked on the A1427 at every picture size its settings offer, from 1080p down to 640 x 480. Other 7.x versions should work but have not been tried. The Apple TV 2 and the Apple TV HD / 4K are not supported.

## Remote

| Button | |
|---|---|
| Menu | Back; opens the side menu, and in the side menu closes the app |
| Up, then Left / Right | Seek while watching |
| Down | Suggestions while watching |
| Play/Pause | Play or pause |

## Known limits

- Live streams, captions, likes and subscribing are not supported yet.
- Videos made for kids stop after about a minute: YouTube cuts them off.
- YouTube changes often. If videos stop playing, look for an update.
- On a slow or uneven connection the picture can drop to a low quality, or pause, before it recovers.

## Reporting a problem

1. Soon after it happens, open **Settings > Export logs** in FrontTube.
2. Scan the QR code with a phone on the same network, or open the address shown, and save the log.
3. [Open an issue](../../issues), say what you did and what happened, and attach the log.

The TV hands the log out itself, only while that page is open; nothing is uploaded. It holds your Apple TV's model and software, the names of its installed tweaks, and what the app did. Searches, video titles, your sign-in and IP addresses are left out. The ids of the videos you played are in it, so read it before you post it.

If the app does not open at all, copy `log.txt` and `tile.txt` from `/var/mobile/Library/FrontTube/` over SSH. Those are the full logs: searches and titles are in them.

## Build

On Linux or WSL with [Theos](https://theos.dev), an iPhoneOS 10.3 SDK, `dpkg-deb`, `fakeroot` and `python3`:

```sh
./build.sh                       # out/atv-fronttube_<version>_iphoneos-arm.deb
./build.sh --assets my-art.zip   # with your own art
tests/run.sh                     # PC tests, also needs gcc and zlib
```

Running your own repo with updates: [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Credits

- Streaming and BotGuard code ported from [TubeReplacer](https://github.com/Preloading/TubeReplacer) (GPL-3.0); the HLS route follows [TubeReplacerPlus](https://github.com/memeguyonyt/TubeReplacerPlus) and TubeX
- [Roboto](https://github.com/googlefonts/roboto) and [Material Icons](https://github.com/google/material-design-icons) (Apache-2.0, licences in `fonts/`)

FrontTube is under the [GPL-3.0](LICENSE).

**Not made by, affiliated with or endorsed by Google or YouTube.** YouTube is a trademark of Google LLC. FrontTube contains none of its artwork. Using it may be against YouTube's terms of service.
