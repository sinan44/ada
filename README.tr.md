<p align="right">🇹🇷 Türkçe · <a href="README.md">🇬🇧 English</a></p>

<p align="center"><img src="assets/icon.png" width="128" alt="Ada logosu"></p>

<h1 align="center">Ada</h1>

<p align="center"><b>Mac çentiğinin altında yaşayan küçük ada.</b><br>
Pano geçmişi · yapay zekâya tek tıkla soru · ekran görüntüsü · klasör kısayolları · araç bildirimleri.<br>
Native Swift/SwiftUI · boşta ~20–40 MB RAM · <b>her şey bu Mac'te kalır</b>.</p>

<p align="center"><a href="https://github.com/sinan44/ada/releases/latest"><b>⬇ İndir (DMG)</b></a> · <a href="https://sinan44.github.io/ada/tr/">Tanıtım sayfası</a> · <a href="README.md">🇬🇧 English</a></p>

<p align="center"><img src="docs/img/hero.gif" width="720" alt="Ada çentiğin altında: üzerine gelince genişler"></p>

## Neler yapar?

| | |
|---|---|
| 📋 **Pano geçmişi** | Metin, görsel, link. "Kalıcı" ve "Bu oturum" sekmeleri, arama, görsellerdeki yazıda arama (Apple Vision, cihaz üstünde), şablonlar. Şifre yöneticisi öğeleri kaydedilmez. |
| ✨ **Sor** | Soruyu yaz ya da dikte et, Claude · ChatGPT · Gemini seç; soru oraya yapıştırılır. Gönderim her zaman senin tıklamanla. |
| 📸 **Ekran görüntüsü** | Çift Ctrl → alan seç → yapay zekâya gönder ya da yazıya çevir. Sonrasında mini ada. |
| ✂️ **Seçili metin menüsü** | Çift sağ Cmd → Claude'a sor · Çevir · Düzelt · Özetle. |
| 🔔 **Yapay zekâ bildirimleri** | Claude Code, OpenCode, Codex, Gemini CLI için tek `ada notify` komutu: bitti / bekliyor / izin istiyor. Claude Code'da İzin ver / Reddet adadan. |
| 📁 **Kısayollar** | Klasör ya da dosya ekle; Ada kaynağı (Mac, iCloud, Google Drive, OneDrive, Dropbox, Box) kendisi bulur ve gerçek logosuyla gruplar. |
| 🧰 **Hızlandırıcılar** | Düz yapıştır, hızlı not, dönüştür (harf, JSON, URL), metin kısaltmaları (`;mail`). |
| 🪄 **Sihirli araç** | Görsel küçült/boyutlandır/biçim değiştir; PDF ve ofis belgelerini sıkıştır, sayfa seç. Orijinal dosya değişmez. |
| 📊 **Modüller** | CPU/RAM, müzik, sıradaki toplantı, pomodoro, dosya rafı, kaynak uyarıları. |

Hiçbiri zorunlu değil: her özellik Ayarlar'dan açılıp kapatılır. Beş tema (Aurora, Gün batımı, Okyanus, Orman, Klasik), Türkçe/İngilizce arayüz.

| Pano | Sor | Araçlar |
|:-:|:-:|:-:|
| <img src="docs/img/pano.png" width="250" alt="Pano"> | <img src="docs/img/sor.png" width="250" alt="Sor"> | <img src="docs/img/araclar.png" width="250" alt="Araçlar"> |
| **Bildirimler** | **Sihirli araç** | |
| <img src="docs/img/bildirim.gif" width="250" alt="Bildirimler"> | <img src="docs/img/sihirli.png" width="250" alt="Sihirli araç"> | |

## Kurulum
1. [Releases](https://github.com/sinan44/ada/releases/latest) sayfasından `Ada-1.0.1.dmg` dosyasını indir, aç, **Ada**'yı **Uygulamalar**'a sürükle.
2. İlk açılışta macOS şu uyarıyı verebilir: *"Apple, Ada'nın kötü amaçlı yazılım içermediğini doğrulayamadı."* Ada Apple Developer ID ile imzalanıp noter onayından geçmediği için bu normaldir. Açmak için:
   - **Ada'ya sağ tık → Aç → Aç**, ya da
   - **Sistem Ayarları › Gizlilik ve Güvenlik** altında "Yine de aç" düğmesine bas.
   Kaynak kod bu depoda açıktır; istersen kendin derleyebilirsin.
3. Kurulum sihirbazı izinleri sırayla ister (Erişilebilirlik, Ekran Kaydı, Mikrofon, Konuşma tanıma). Hiçbiri zorunlu değil; verilmeyen izin yalnızca ilgili özelliği kapalı tutar. Sihirbaz Ayarlar › Genel'den yeniden açılır.

Gereksinim: macOS 14 veya üstü (macOS 26'da test edildi).

## Kendin derle
Xcode gerekmez; Command Line Tools yeterli: `./build.sh` (Ada.app), `./release.sh` (DMG). Logo: `tools/make-icon.sh assets/icon.png`.

## Gizlilik
Veri yerel kalır; OCR ve dikte cihaz üstündedir. İnternete yalnızca senin seçtiğin yapay zekâya, senin tıklamanla gönderim yapılır. Şifre yöneticisi işaretli pano öğeleri kaydedilmez. Otomatik güncelleme yok.

## Yapay zekâ araçlarını bağlama
Bildirimler yerel bir Unix soketinden gelir (`~/Library/Application Support/Ada/ada.sock`, dışarıya port açılmaz).

- **Claude Code**: dişli menüsü → "Claude Code bağlantısını kur" (veya `Ada.app/Contents/MacOS/Ada --install-hooks`). `~/.claude/settings.json` önce yedeklenir, hook'lar birleştirilir. İzin istekleri adada İzin ver / Reddet olarak görünür; kaldırmak için "bağlantısını kaldır".
- **Diğer araçlar** (OpenCode, Codex, Gemini CLI…): iş bitince şu komutu çalıştırmaları yeterli:
  `Ada.app/Contents/MacOS/Ada notify --tool OpenCode --event done --message "bitti"`
  (olaylar: `start`, `done`, `waiting`, `info`). Örn. Codex: `config.toml` içindeki `notify` komutuna eklenir; OpenCode: eklenti/hook içinden çağrılır; Gemini CLI: hook ayarlarından.
- **Sohbet uygulamaları** (ChatGPT, Gemini, DeepSeek, Grok, Claude): macOS mesaj içeriğini okumaya izin vermez; Ada yalnızca açık olanın logosunu gösterir, tıklayınca öne getirir.

Geliştiren: Mehmet Sinan Şenlik · Lisans: MIT

Claude Code yardımıyla geliştirildi.
