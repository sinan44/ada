#!/bin/zsh
# Dağıtım derlemesi: Ada.app + Ada-<sürüm>.dmg (Uygulamalar'a sürükleme penceresi).
# İmza: ad-hoc ("-"). Yerel sertifika dağıtıma KONMAZ. Apple Developer ID yoksa noter onayı yok:
# kullanıcılar ilk açılışta Gatekeeper uyarısı görür (README'de çözüm var).
set -e
cd "$(dirname "$0")"
VER=$(grep -o 'version = "[^"]*"' Sources/Ada/About.swift | head -1 | cut -d'"' -f2)
DIST=dist; rm -rf $DIST && mkdir -p $DIST/dmg
# Dağıtım kopyası ayrı yola derlenir: yerel Ada.app (yerel sertifikalı, izinleri geçerli) bozulmaz.
ADA_SIGN_ID=- ADA_APP="$PWD/$DIST/dmg/Ada.app" ./build.sh
ln -s /Applications $DIST/dmg/Applications
DMG="$DIST/Ada-$VER.dmg"
hdiutil create -volname "Ada" -srcfolder $DIST/dmg -ov -format UDZO "$DMG" >/dev/null
rm -rf $DIST/dmg
shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "Hazır: $PWD/$DMG"
