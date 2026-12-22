# Running a repo

1. **Key, once:** `python3 tools/sign.py newkey <folder outside this repo>`, then copy its `cert.der` to `signing/cert.der`. Back up `key.pem` and never share it: apps already installed accept updates from that key only, and whoever has it can install software as root on every Apple TV that runs FrontTube.
2. **Address, once:** set `REPO_URL` in `repo.conf`. Plain `http://` without a forced redirect to HTTPS works best on the Apple TV. Without it, the app neither updates itself nor fetches its config.
3. **Each release:** raise `Version` in `debian/control`, add to `CHANGELOG.md`, then run

   ```sh
   FRONTTUBE_KEY=<folder>/key.pem ./publish.sh
   ```

   and upload everything in `out/repo/`. The package first, `update.signed` last. Attach the `.deb` to the GitHub release too.

`publish.sh` stops if the package contains an unexpected file or a known Google picture or font.

## Changing settings without a release

`config.json` overrides the values listed in `app/Config.m`, for example when YouTube refuses an old client version. Raise `serial` each time (a lower one is refused), then run `./publish.sh --no-build` and upload `config.signed`.

```json
{"serial": 2, "values": {"tv_client_version": "7.20270101.00.00", "route_vision": false}}
```

## What is trusted

- The app takes `config.signed` and `update.signed` only with the right signature.
- The root helper (`helper/main.m`) checks again by itself: signature, SHA-256, package name, and that the version is newer. It installs nothing but `atv-fronttube`.
