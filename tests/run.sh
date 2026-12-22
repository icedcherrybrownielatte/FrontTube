#!/bin/bash
# The tests that run on a PC: the zip reader, asset taking, signing and the package check. Needs gcc, zlib and python3.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"; R="$HERE/.."; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fails=$((fails + 1)); }
yes() { local n="$1"; shift; if "$@" >"$T/log" 2>&1; then ok "$n"; else bad "$n"; cat "$T/log"; fi; }
no() { local n="$1"; shift; if "$@" >"$T/log" 2>&1; then bad "$n"; else ok "$n"; fi; }

python3 -I - "$R/art" "$T" <<'EOF'
import sys, zipfile, struct
art, t = sys.argv[1:]
logo = open(art + "/logo.png", "rb").read()
def z(name, items, method=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(t + "/" + name, "w", method) as f:
        for n, d in items: f.writestr(n, d)
z("good.zip", [("logo.png", logo), ("notes.txt", "x")])
z("stored.zip", [("logo.png", logo)], zipfile.ZIP_STORED)
z("folder.zip", [("__MACOSX/pack/logo.png", b"junk"), ("pack/mylogo.png", b"junk"), ("pack/logo.png", logo)])
z("slip.zip", [("../../../logo.png", logo)])
z("none.zip", [("other.png", logo)])
z("big.zip", [("logo.png", b"\0" * (5 << 20))])
z("text.zip", [("logo.png", b"not a picture")])
huge = bytearray(logo); huge[16:24] = struct.pack(">II", 30000, 30000)
z("huge.zip", [("logo.png", bytes(huge))])
z("tile.zip", [("tile@720.png", logo)])
d = bytearray(open(t + "/good.zip", "rb").read()); d[200] ^= 255
open(t + "/damaged.zip", "wb").write(d)
open(t + "/cut.zip", "wb").write(open(t + "/good.zip", "rb").read()[:-30])
open(t + "/empty.zip", "wb").close()
EOF
gcc -g -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=all -o "$T/zip" "$HERE/test_zip.c" "$R/app/AssetZip.c" -lz
same() { "$T/zip" "$T/$1" logo.png | cmp - "$R/art/logo.png"; }
refused() { "$T/zip" "$T/$1" logo.png; [ $? = 1 ]; }   # 1 exactly: a crash or a leak is another code
for z in good stored folder slip; do yes "zip reader: $z" same $z.zip; done
for z in none big damaged cut empty; do yes "zip reader refuses: $z" refused $z.zip; done
yes "zip reader: 100000 damaged zips" "$T/zip" --fuzz "$T/good.zip"

gcc -g -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=all -o "$T/clean" "$HERE/test_clean.c" "$R/app/LogClean.c"
yes "exported logs: nothing private" "$T/clean"

yes "take_assets: good" python3 -I "$R/tools/take_assets.py" "$T/good.zip" "$T/a"
yes "take_assets: folder" python3 -I "$R/tools/take_assets.py" "$R/art" "$T/b"
yes "take_assets: slip stays inside" bash -c "python3 -I '$R/tools/take_assets.py' '$T/slip.zip' '$T/c/d/e' && test -f '$T/c/d/e/logo.png' && ! test -f '$T/logo.png'"
for z in none big text huge tile empty; do no "take_assets refuses: $z" python3 -I "$R/tools/take_assets.py" "$T/$z.zip" "$T/x"; done

S="$R/tools/sign.py"
yes "sign: new key" python3 -I "$S" newkey "$T/k1"
python3 -I "$S" newkey "$T/k2"
no "sign: a key is never replaced" python3 -I "$S" newkey "$T/k1"
echo '{"serial": 3, "values": {"route_sabr": false}}' > "$T/c.json"
yes "sign: config" python3 -I "$S" config "$T/k1/key.pem" "$T/c.json" "$T/c.signed"
yes "check: right key" python3 -I "$S" check "$T/k1/cert.der" "$T/c.signed"
no "check: another key" python3 -I "$S" check "$T/k2/cert.der" "$T/c.signed"
echo '{"serial": 0, "values": {}}' > "$T/c0.json"
no "sign: serial 0" python3 -I "$S" config "$T/k1/key.pem" "$T/c0.json" "$T/c0.signed"

DEB=$(ls "$R"/out/atv-fronttube_*.deb 2>/dev/null | head -1)
if [ -n "$DEB" ]; then
	yes "package check: this build" python3 -I "$R/tools/check_package.py" "$DEB"
	dpkg-deb -R "$DEB" "$T/p"; echo x > "$T/p/Applications/FrontTube.app/youtube-icons.ttf"; dpkg-deb -b "$T/p" "$T/p.deb" >/dev/null
	no "package check: an extra file" python3 -I "$R/tools/check_package.py" "$T/p.deb"
fi
[ $fails = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
