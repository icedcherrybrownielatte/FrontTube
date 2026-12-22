#!/bin/bash
# Makes the public repo in out/repo/: a flat Cydia/apt repo with only FrontTube, plus the signed files the app reads.
# Upload what is in that folder to the address in repo.conf.
#   FRONTTUBE_KEY=<key.pem> ./publish.sh [--no-build]
# config.json here (optional) becomes config.signed: values from app/Config.m to change without a new package.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
KEY="${FRONTTUBE_KEY:-$HERE/../fronttube_private/signing/key.pem}"
[ -f "$KEY" ] || { echo "no signing key at $KEY (FRONTTUBE_KEY; tools/sign.py newkey makes one)"; exit 1; }
[ "$1" = --no-build ] || bash "$HERE/build.sh"
DEB=$(ls "$HERE"/out/atv-fronttube_*_iphoneos-arm.deb)
python3 -I "$HERE/tools/check_package.py" "$DEB"   # again, and without --custom-assets: nothing else gets out
R="$HERE/out/repo"
rm -rf "$R" && mkdir -p "$R"
cp "$DEB" "$R/"
bash "$HERE/tools/make_index.sh" "$R" "FrontTube" "FrontTube for the jailbroken Apple TV 3"
python3 -I "$HERE/tools/sign.py" update "$KEY" "$DEB" "$R/update.signed"
[ -f "$HERE/config.json" ] && python3 -I "$HERE/tools/sign.py" config "$KEY" "$HERE/config.json" "$R/config.signed"
for f in "$R"/*.signed; do python3 -I "$HERE/tools/sign.py" check "$HERE/signing/cert.der" "$f" > /dev/null || { echo "$f does not match signing/cert.der"; exit 1; }; done
ls -l "$R"
