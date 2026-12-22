#!/bin/bash
# Builds FrontTube on Linux or WSL: the app, its home screen tile, the update helper, and the package
# out/atv-fronttube_<version>_iphoneos-arm.deb (version from debian/control). Needs Theos (THEOS, default ~/theos) with
# an iPhoneOS 10.3 SDK, dpkg-deb, fakeroot and python3.
#   ./build.sh [--assets <zip, folder or address>]     --assets: other pictures and icons, see docs/ASSETS.md
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ASSETS=""
while [ $# -gt 0 ]; do
	case "$1" in
		--assets) ASSETS="$2"; shift 2 ;;
		*) echo "usage: build.sh [--assets <zip, folder or address>]"; exit 1 ;;
	esac
done
export THEOS="${THEOS:-$HOME/theos}"
LDID="$THEOS/toolchain/linux/iphone/bin/ldid"
. <(tr -d '\r' < "$HERE/repo.conf")
export REPO_URL
[ -n "$REPO_URL" ] || echo "note: REPO_URL in repo.conf is empty: this build does not update itself"
V=$(sed -n 's/^Version: *//p' "$HERE/debian/control" | tr -d '\r')
W="${FRONTTUBE_BUILD:-$HOME/fronttube-build}"
rm -rf "$W" && mkdir -p "$W/app" "$W/tile" "$W/helper" "$HERE/out"

# Sources without CRLF, in a folder of their own.
for d in app tile helper; do
	for f in "$HERE/$d"/*; do tr -d '\r' < "$f" > "$W/$d/$(basename "$f")"; done
done
python3 -I "$HERE/tools/cert_header.py" "$HERE/signing/cert.der" "$W/app/SigningCert.h"
cp "$W/app/SigningCert.h" "$W/app/Signed.h" "$W/app/Signed.m" "$W/helper/"

built() {   # <folder> <file>: make, and the file's path
	(cd "$W/$1" && make -s FINALPACKAGE=1 > "$W/$1.log" 2>&1) || { grep -v "^ld: warning" "$W/$1.log" >&2; echo "$1: build failed" >&2; exit 1; }
	grep -E "warning:|error:" "$W/$1.log" | grep -v "^ld: warning" >&2 || true
	find "$W/$1/.theos" -name "$2" -type f | grep -v dSYM | grep -v /armv7/ | head -1
}
APP=$(built app FrontTube); TILE=$(built tile FrontTubeTile.dylib); HELPER=$(built helper fronttube-update)
for f in "$APP" "$TILE" "$HELPER"; do [ -f "$f" ] || { echo "a part is missing"; exit 1; }; done

P="$W/package"; A="$P/Applications/FrontTube.app"
mkdir -p "$P/DEBIAN" "$A" "$P/Applications/AppleTV.app/NewUI" "$P/Library/MobileSubstrate/DynamicLibraries" "$P/Library/LaunchDaemons" "$P/usr/libexec"
cp "$APP" "$A/FrontTube"
cp "$TILE" "$P/Library/MobileSubstrate/DynamicLibraries/"
cp "$HELPER" "$P/usr/libexec/fronttube-update"
for f in "$A/FrontTube" "$P/Library/MobileSubstrate/DynamicLibraries/FrontTubeTile.dylib" "$P/usr/libexec/fronttube-update"; do "$LDID" -S "$f"; done
sed "s/@VERSION@/$V/" "$W/app/Info.plist" > "$A/Info.plist"
cp "$W/app/botguard.html" "$W/app/botguard_frame.html" "$A/"
cp "$HERE"/fonts/*.ttf "$HERE"/fonts/LICENSE-*.txt "$HERE"/art/*.png "$A/"
tr -d '\r' < "$HERE/art/apply-art.sh" > "$A/apply-art.sh"
if [ -n "$ASSETS" ]; then python3 -I "$HERE/tools/take_assets.py" "$ASSETS" "$A/Assets"; fi
cp "$W/tile/FrontTubeTile.plist" "$P/Library/MobileSubstrate/DynamicLibraries/"
cp "$W/tile/FrontTube.appliance" "$P/Applications/AppleTV.app/"
cp "$W/helper/com.atv.fronttube.update.plist" "$P/Library/LaunchDaemons/"
for f in "$HERE"/debian/*; do tr -d '\r' < "$f" > "$P/DEBIAN/$(basename "$f")"; done
sed -i "/^Version:/a Installed-Size: $(du -sk --exclude=DEBIAN "$P" | cut -f1)" "$P/DEBIAN/control"

find "$P" -type d -exec chmod 755 {} +
find "$P" -type f -exec chmod 644 {} +
chmod 755 "$P"/DEBIAN/p* "$A/FrontTube" "$A/apply-art.sh" "$P/Library/MobileSubstrate/DynamicLibraries/FrontTubeTile.dylib" "$P/usr/libexec/fronttube-update"
DEB="$HERE/out/atv-fronttube_${V}_iphoneos-arm.deb"
rm -f "$HERE"/out/atv-fronttube_*.deb
# gzip: the TV's dpkg knows neither zstd nor, on some jailbreaks, xz. /Applications is root:admin on the TV.
fakeroot -- bash -c "cd '$P' && chown -R 0:0 . && chown 0:80 Applications Applications/AppleTV.app Applications/AppleTV.app/NewUI Applications/FrontTube.app && dpkg-deb -Zgzip -b . '$DEB' >/dev/null"
python3 -I "$HERE/tools/check_package.py" "$DEB" ${ASSETS:+--custom-assets}
ls -l "$DEB"
