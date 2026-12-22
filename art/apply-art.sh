#!/bin/sh
# Puts the app icon and the home screen tile in place: an installed asset package's when there is one, else the app's.
# Run as root by this package's postinst, and by an asset package after it is installed or removed.
A=/Applications/FrontTube.app
C="/Library/Application Support/FrontTube/Assets"
T=/Applications/AppleTV.app/NewUI/com_atv_frontrow_appliance_fronttube
[ -d $A ] || exit 0
put() {
  for f in "$C/$1" "$A/Assets/$1" "$A/$1"; do
    [ -f "$f" ] && { rm -f "$2"; cp "$f" "$2"; chmod 644 "$2"; return; }
  done
}
put icon.png $A/AppIcon.png
put tile@1080.png $T@1080.png
put tile@720.png $T@720.png
exit 0
