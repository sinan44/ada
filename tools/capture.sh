#!/bin/zsh
# Tanıtım görselleri için yardımcı. Kullanım:
#   tools/capture.sh shot <ad>     # çentik şeridini PNG olarak docs/img/<ad>.png'ye alır (2 sn bekler)
#   tools/capture.sh gif <ad> [sn] # ekranın üst bölümünü kaydeder → docs/img/<ad>.gif (varsayılan 8 sn)
# İlk kullanımda Terminal'e Sistem Ayarları › Gizlilik › Ekran Kaydı izni gerekir.
set -e
cd "$(dirname "$0")/.."; mkdir -p docs/img
REGION="${ADA_REGION:-0,0,1280,420}"   # x,y,genişlik,yükseklik (noktalar); gerekirse ADA_REGION ile değiştir
case "$1" in
  shot) sleep 2; screencapture -x -R"$REGION" "docs/img/$2.png"; echo "docs/img/$2.png" ;;
  gif)  S="${3:-8}"; T=$(mktemp -d); echo "Kayıt $S sn başlıyor…"
        screencapture -x -V "$S" -R"$REGION" "$T/k.mov"
        ffmpeg -loglevel error -y -i "$T/k.mov" -vf "fps=15,scale=900:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse" "docs/img/$2.gif"
        echo "docs/img/$2.gif"; du -h "docs/img/$2.gif" ;;
  *) echo "kullanım: tools/capture.sh shot|gif <ad> [sn]"; exit 1 ;;
esac
