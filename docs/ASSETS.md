# Custom assets

Put any of these files in a zip. Whatever is missing or broken falls back to FrontTube's own. Only use art you have the right to use.

| File | Size | Where it shows |
|---|---|---|
| `icons.ttf` | up to 4 MB | All icons (codes below) |
| `background.png` | 16:9, e.g. 960x540 | Behind the home page |
| `splash.png` | 1984x444 | While the app starts, on dark grey |
| `logo.png` | 480x96, white | Top right of the home page |
| `sheen.png` | square | Shine on the focused settings tile |
| `icon.png` * | 400x400 | App icon |
| `tile@1080.png`, `tile@720.png` * | exactly 282x159 and 188x106 | Home screen tile |

Pictures are at most 2048 pixels a side and 4 MB each; the zip at most 16 MB.

\* Only when building or in an asset package: these belong to root on the Apple TV, so the app cannot change them.

## Ways to use them

- **On the Apple TV:** copy the zip to `/var/mobile/Library/FrontTube/assets.zip` and open the app. Delete it to go back.
- **From an address:** create `/var/mobile/Library/FrontTube/settings.plist`. The zip is fetched while the app is open and used from the next start.

  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <plist version="1.0"><dict>
    <key>AssetsURL</key><string>http://example.com/my-art.zip</string>
  </dict></plist>
  ```
- **When building:** `./build.sh --assets <zip, folder or address>`
- **As a package:** install the files to `/Library/Application Support/FrontTube/Assets/` and run `/Applications/FrontTube.app/apply-art.sh` in `postinst` and `postrm`.

If there are several, the zip on the Apple TV wins, then the package, then the build.

## Icon font codes

| Code | Icon |
|---|---|
| `U+E96B` | search |
| `U+E927` | home |
| `U+E952` | settings |
| `U+E91A` | ellipsis |
| `U+E930` | key delete |
| `U+E924` | my subscriptions |
| `U+E920` | folder |
| `U+E923` | history |
| `U+E92D` | recent search |
| `U+E900` | account glyph of the sign-out toast |
| `U+E93D` | music |
| `U+E93F` | people |
| `U+E908` | check |
| `U+E94E` | player play |
| `U+E94D` | player pause |
| `U+E94F` | player previous |
| `U+E94C` | player next |
| `U+E993` | hd |
| `U+E943` | closed captions |
| `U+E934` | like |
| `U+E916` | dislike |
| `U+E936` | subscribe |
| `U+E91F` | flag |
| `U+E970` | settings feedback |
| `U+E93C` | multiaudio |
| `U+E904` | bug_report |
| `U+E969` | clear search history |
| `U+E972` | link with TV code |
| `U+E971` | help |
| `U+E977` | privacy & terms |
| `U+E96D` | settings check |
| `U+E978` | settings uncheck |
| `U+E98D` | logo (optional; used instead of `logo.png`) |
