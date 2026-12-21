# Ada

Mac çentiğinde duran yapay zekâ adası. Derleme: `./build.sh`, çalıştırma: `open Ada.app`.

## Yapay zekâ araçlarını bağlama
Bildirimler yerel bir Unix soketinden gelir (`~/Library/Application Support/Ada/ada.sock`, dışarıya port açılmaz).

- **Claude Code**: dişli menüsü → "Claude Code bağlantısını kur" (veya `Ada.app/Contents/MacOS/Ada --install-hooks`). `~/.claude/settings.json` önce yedeklenir, hook'lar birleştirilir. İzin istekleri adada İzin ver / Reddet olarak görünür; kaldırmak için "bağlantısını kaldır".
- **Diğer araçlar** (OpenCode, Codex, Gemini CLI…): iş bitince şu komutu çalıştırmaları yeterli:
  `Ada.app/Contents/MacOS/Ada notify --tool OpenCode --event done --message "bitti"`
  (olaylar: `start`, `done`, `waiting`, `info`). Örn. Codex: `config.toml` içindeki `notify` komutuna eklenir; OpenCode: eklenti/hook içinden çağrılır; Gemini CLI: hook ayarlarından.
- **Sohbet uygulamaları** (ChatGPT, Gemini, DeepSeek, Grok, Claude): macOS mesaj içeriğini okumaya izin vermez; Ada yalnızca açık olanın logosunu gösterir, tıklayınca öne getirir.
