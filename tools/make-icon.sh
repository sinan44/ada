#!/bin/zsh
# Kullanım: tools/make-icon.sh [kaynak.png]   (1024×1024 PNG; varsayılan assets/icon.png, yoksa assets/icon-placeholder.png)
# Çıktı: assets/AppIcon.icns
set -e
cd "$(dirname "$0")/.."
SRC="${1:-assets/icon.png}"; [ -f "$SRC" ] || SRC=assets/icon-placeholder.png
W=$(sips -g pixelWidth "$SRC" | awk '/pixelWidth/{print $2}'); H=$(sips -g pixelHeight "$SRC" | awk '/pixelHeight/{print $2}')
[ "$W" -ge 1024 ] && [ "$W" = "$H" ] || { echo "Hata: $SRC en az 1024×1024 ve kare olmalı ($W×$H)"; exit 1; }
SET=$(mktemp -d)/AppIcon.iconset; mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$SRC" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o assets/AppIcon.icns
echo "Hazır: assets/AppIcon.icns ($SRC)"
