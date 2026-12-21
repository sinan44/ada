# Ada

**TR** · [EN](#english)

Mac çentiğinin altında duran küçük bir ada: pano geçmişi, yapay zekâya hızlı soru, ekran görüntüsü, seçili metin menüsü, klasör kısayolları, hızlandırıcılar, dosya araçları ve araç bildirimleri. Native Swift/SwiftUI; boşta çok az bellek/işlemci. **Tüm veri bu Mac'te kalır.**

## Kurulum
1. [Releases](../../releases) sayfasından `Ada-1.0.dmg` dosyasını indir, aç, **Ada**'yı **Uygulamalar**'a sürükle.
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

A small island under your Mac's notch: clipboard history, quick AI questions, screenshots, selected-text menu, folder shortcuts, accelerators, file tools and tool notifications. Native Swift/SwiftUI, tiny idle footprint. **All data stays on this Mac.**

### Install
1. Download `Ada-1.0.dmg` from [Releases](../../releases), open it, drag **Ada** to **Applications**.
2. macOS may warn that it "cannot verify Ada is free of malware". Ada is not signed with an Apple Developer ID or notarized, so this is expected. To open it: **right-click Ada → Open → Open**, or go to **System Settings › Privacy & Security** and click "Open Anyway". The source is open in this repo; you can build it yourself.
3. The setup wizard asks for permissions one by one (Accessibility, Screen Recording, Microphone, Speech Recognition). None is mandatory; a skipped permission only keeps its feature off. Reopen the wizard from Settings › General.

Requires macOS 14+ (tested on macOS 26).

### Build
No Xcode needed, Command Line Tools are enough: `./build.sh` (Ada.app), `./release.sh` (DMG). Icon: `tools/make-icon.sh assets/icon.png`.

### Privacy
Data stays local; OCR and dictation run on-device. Data goes to the internet only to the AI you pick, and only when you click. Items flagged by password managers are never stored. No auto-update.

Developed by Mehmet Sinan Şenlik · License: MIT

Built with the help of Claude Code.
