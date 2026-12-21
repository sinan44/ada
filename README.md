<p align="center"><img src="assets/icon.png" width="128" alt="Ada logosu"></p>

<h1 align="center">Ada</h1>

<p align="center"><b>Mac çentiğinin altında yaşayan küçük ada.</b><br>
Pano geçmişi · yapay zekâya tek tıkla soru · ekran görüntüsü · klasör kısayolları · araç bildirimleri.<br>
Native Swift/SwiftUI · boşta ~20–40 MB RAM · <b>her şey bu Mac'te kalır</b>.</p>

<p align="center"><a href="https://github.com/sinan44/ada/releases/latest"><b>⬇ İndir (DMG)</b></a> · <a href="https://sinan44.github.io/ada/">Tanıtım sayfası</a> · <a href="#english">English</a></p>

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

| Pano | Sor | Ekran görüntüsü |
|:-:|:-:|:-:|
| <img src="docs/img/pano.png" width="250" alt="Pano"> | <img src="docs/img/sor.png" width="250" alt="Sor"> | <img src="docs/img/ekran.gif" width="250" alt="Ekran görüntüsü"> |
| **Kısayollar** | **Bildirimler** | **Sihirli araç** |
| <img src="docs/img/kisayol.png" width="250" alt="Kısayollar"> | <img src="docs/img/bildirim.gif" width="250" alt="Bildirimler"> | <img src="docs/img/sihirli.png" width="250" alt="Sihirli araç"> |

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

---

## English

<p align="center"><b>A small island that lives under your Mac's notch.</b><br>
Clipboard history · one-click AI questions · screenshots · folder shortcuts · tool notifications.<br>
Native Swift/SwiftUI · ~20–40 MB RAM idle · <b>everything stays on this Mac</b>.</p>

### What it does
- 📋 **Clipboard history** — text, images, links; Permanent and Session tabs, search, search inside images (Apple Vision, on-device), templates. Password-manager items are never stored.
- ✨ **Ask** — type or dictate a question, pick Claude · ChatGPT · Gemini, and it is pasted there. Sending always needs your click.
- 📸 **Screenshots** — double Ctrl → select area → send to an AI or turn into text. A mini island follows.
- ✂️ **Selected-text menu** — double right Cmd → Ask Claude · Translate · Fix · Summarize.
- 🔔 **AI notifications** — one `ada notify` command for Claude Code, OpenCode, Codex, Gemini CLI: done / waiting / needs permission. Allow / Deny from the island for Claude Code.
- 📁 **Shortcuts** — add any folder or file; Ada detects the source (Mac, iCloud, Google Drive, OneDrive, Dropbox, Box) and groups it with its real logo.
- 🧰 **Accelerators** — paste plain, quick note, convert (case, JSON, URL), text snippets (`;mail`).
- 🪄 **Magic tool** — shrink/resize/convert images; compress PDFs and Office documents, pick pages. Originals are never modified.
- 📊 **Modules** — CPU/RAM, music, next meeting, pomodoro, file shelf, resource alerts.

Every feature is optional and can be switched off in Settings. Five themes, Turkish/English UI.

### Install
1. Download `Ada-1.0.1.dmg` from [Releases](https://github.com/sinan44/ada/releases/latest), open it, drag **Ada** to **Applications**.
2. macOS may warn that it "cannot verify Ada is free of malware". Ada is not signed with an Apple Developer ID or notarized, so this is expected. To open it: **right-click Ada → Open → Open**, or go to **System Settings › Privacy & Security** and click "Open Anyway". The source is open in this repo; you can build it yourself.
3. The setup wizard asks for permissions one by one (Accessibility, Screen Recording, Microphone, Speech Recognition). None is mandatory; a skipped permission only keeps its feature off. Reopen the wizard from Settings › General.

Requires macOS 14+ (tested on macOS 26).

### Connect AI tools
Notifications arrive over a local Unix socket (`~/Library/Application Support/Ada/ada.sock`); no port is opened.
- **Claude Code**: gear menu → "Set up Claude Code connection" (or `Ada.app/Contents/MacOS/Ada --install-hooks`). `~/.claude/settings.json` is backed up first and hooks are merged.
- **Other tools** (OpenCode, Codex, Gemini CLI…): run `Ada.app/Contents/MacOS/Ada notify --tool OpenCode --event done --message "finished"` from their hook/notify setting (events: `start`, `done`, `waiting`, `info`).
- **Chat apps** (ChatGPT, Gemini, DeepSeek, Grok, Claude): macOS does not allow reading message content; Ada only shows the logo of the open app and brings it forward on click.

### Build
No Xcode needed, Command Line Tools are enough: `./build.sh` (Ada.app), `./release.sh` (DMG). Icon: `tools/make-icon.sh assets/icon.png`.

### Privacy
Data stays local; OCR and dictation run on-device. Data goes to the internet only to the AI you pick, and only when you click. Items flagged by password managers are never stored. No auto-update, no analytics.

Developed by Mehmet Sinan Şenlik · License: MIT

Built with the help of Claude Code.
