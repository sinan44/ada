import SwiftUI
import AppKit
import EventKit
import Darwin

// MARK: - Görev 9: Modüller (müzik, takvim, pomodoro, dosya rafı, indirilenler, en çok kaynak kullananlar, kaynak uyarısı)

extension Notification.Name {
    static let adaStartPomodoro = Notification.Name("ada.startPomodoro")
}

// MARK: Müzik

/// Apple Music / Spotify: durum, sistemin dağıtık bildirimlerinden gelir (yoklama yok, izin gerekmez);
/// düğmeler AppleScript ile çalışır (ilk kullanımda macOS Otomasyon izni sorar).
@MainActor
final class MusicStore: ObservableObject {
    enum Src: String {
        case music = "Music", spotify = "Spotify"
        var bundle: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
        var title: String { self == .music ? L("Müzik", "Music") : "Spotify" }
    }
    @Published var title = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var source = Src.music
    var onVisible: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?
    private var hideTask: Task<Void, Never>?
    private var started = false
    private let q = DispatchQueue(label: "ada.music", qos: .userInitiated)

    func start() {
        guard !started else { return }
        started = true
        let c = DistributedNotificationCenter.default()
        for (name, src) in [("com.apple.Music.playerInfo", Src.music), ("com.spotify.client.PlaybackStateChanged", Src.spotify)] {
            c.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] n in
                let u = n.userInfo ?? [:]
                let st = u["Player State"] as? String ?? "", t = u["Name"] as? String ?? "", a = u["Artist"] as? String ?? ""
                MainActor.assumeIsolated { self?.update(src, st, t, a) }
            }
        }
    }

    func update(_ src: Src, _ state: String, _ t: String, _ a: String) {
        if !t.isEmpty { title = t; artist = a }
        if state == "Playing" {
            playing = true; source = src
            Module.musicBundle = src.bundle; Module.iconCache[.music] = nil
            hideTask?.cancel(); onVisible?(true)
        } else {
            guard source == src else { return }
            playing = false
            hideTask?.cancel()   // duraklatınca 30 sn görünür kalır (devam etmek için), sonra gider
            hideTask = Task { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled { self.onVisible?(false) } }
        }
    }

    func send(_ cmd: String) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundle).isEmpty else {
            onToast?(L("\(source.title) açık değil", "\(source.title) is not running")); return
        }
        let src = "tell application \"\(source.rawValue)\" to \(cmd)"
        q.async {
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
            if let err {
                let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
                let msg = code == -1743 ? L("Müzik denetimi için izin ver: Sistem Ayarları ▸ Gizlilik ▸ Otomasyon ▸ Ada", "Allow music control: System Settings ▸ Privacy ▸ Automation ▸ Ada")
                                         : L("Müzik komutu başarısız (\(code))", "Music command failed (\(code))")
                Log.w("müzik hata: \(err)")
                DispatchQueue.main.async { MainActor.assumeIsolated { self.onToast?(msg) } }
            }
        }
    }
}

struct MusicPanel: View {
    @ObservedObject var store: MusicStore
    var body: some View {
        VStack(spacing: 14) {
            HStack { Text(store.source.title).font(.system(size: 13, weight: .semibold)); Spacer() }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text(store.title.isEmpty ? L("Çalan parça yok", "Nothing playing") : store.title).font(.system(size: 17, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                if !store.artist.isEmpty { Text(store.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1) }
            }
            HStack(spacing: 14) {
                bigBtn("backward.fill", "previous track")
                bigBtn(store.playing ? "pause.fill" : "play.fill", "playpause", wide: true)
                bigBtn("forward.fill", "next track")
            }
            Spacer(minLength: 0)
        }
        .padding(10).foregroundStyle(.white)
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
    func bigBtn(_ icon: String, _ cmd: String, wide: Bool = false) -> some View {
        Button { store.send(cmd) } label: {
            Image(systemName: icon).font(.system(size: 22)).frame(width: wide ? 110 : 80, height: 64)
                .background(.white.opacity(wide ? 0.18 : 0.1), in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: Takvim (EventKit; izin yalnızca kullanıcı ayarlardan açınca istenir)

struct Meeting: Identifiable {
    let id: String, title: String, start: Date, end: Date, place: String, link: URL?
}

@MainActor
final class CalendarStore: ObservableObject {
    @Published var meetings: [Meeting] = []
    @Published var denied = false
    var onActive: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?
    private var store: EKEventStore?
    private var task: Task<Void, Never>?
    private var obs: NSObjectProtocol?
    var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// prompt=false: yalnızca izin zaten varsa başlar (açılışta izin penceresi çıkmaz).
    func enable(prompt: Bool) {
        if authorized { begin(); return }
        guard prompt else { return }
        let s = EKEventStore(); store = s
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                if try await s.requestFullAccessToEvents() { denied = false; begin() }
                else { denied = true; onToast?(L("Takvim izni verilmedi: Sistem Ayarları ▸ Gizlilik ▸ Takvimler ▸ Ada", "Calendar access was not granted: System Settings ▸ Privacy ▸ Calendars ▸ Ada")) }
            } catch { denied = true; onToast?(L("Takvim izni alınamadı", "Calendar access failed")); Log.w("takvim izin hata: \(error)") }
        }
    }

    private func begin() {
        if store == nil { store = EKEventStore() }
        if obs == nil {
            obs = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
        task?.cancel()
        task = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { self.refresh() } } }
    }

    func disable() {
        task?.cancel(); task = nil
        if let o = obs { NotificationCenter.default.removeObserver(o); obs = nil }
        store = nil; meetings = []; onActive?(false)
    }

    func refresh() {
        guard let store, authorized else { return }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-600), end: now.addingTimeInterval(86400), calendars: nil)
        let evs = store.events(matching: pred).filter {
            !$0.isAllDay && $0.endDate > now && $0.status != .canceled
                && $0.attendees?.first(where: { $0.isCurrentUser })?.participantStatus != .declined
        }.sorted { $0.startDate < $1.startDate }.prefix(5)
        meetings = evs.map { e in
            Meeting(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? L("(Başlıksız)", "(Untitled)"), start: e.startDate, end: e.endDate,
                    place: e.location ?? "", link: Self.link(e))
        }
        // Yakın toplantı (1 saat içinde başlıyor ya da sürüyor) varsa ada ikonu görünür.
        onActive?(meetings.first.map { $0.start.timeIntervalSince(now) <= 3600 } ?? false)
    }

    static func link(_ e: EKEvent) -> URL? {
        let text = [e.location, e.notes, e.url?.absoluteString].compactMap { $0 }.joined(separator: " ")
        if let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com"]
            for m in d.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let u = m.url, u.scheme?.hasPrefix("http") == true, let h = u.host, hosts.contains(where: { h.hasSuffix($0) }) { return u }
            }
        }
        if let u = e.url, u.scheme?.hasPrefix("http") == true { return u }
        return nil
    }
}

struct CalendarPanel: View {
    @ObservedObject var store: CalendarStore
    var body: some View {
        VStack(spacing: 8) {
            HStack { Text(L("Sıradaki toplantı", "Next meeting")).font(.system(size: 13, weight: .semibold)); Spacer() }
            if !store.authorized {
                Spacer()
                Text(store.denied ? L("Takvim izni verilmedi. Sistem Ayarları ▸ Gizlilik ▸ Takvimler ▸ Ada.", "Calendar access was not granted. System Settings ▸ Privacy ▸ Calendars ▸ Ada.")
                                  : L("Toplantıları göstermek için takvim izni gerekir.", "Calendar access is needed to show meetings."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(L("İzin ver", "Allow")) { store.enable(prompt: true) }.buttonStyle(.borderedProminent).tint(.gray.opacity(0.5))
                Spacer()
            } else if store.meetings.isEmpty {
                Spacer(); Text(L("Yaklaşan toplantı yok.", "No upcoming meetings.")).font(.system(size: 12)).foregroundStyle(.secondary); Spacer()
            } else {
                ScrollView { LazyVStack(spacing: 6) { ForEach(store.meetings) { MeetingRow(m: $0) } } }.scrollIndicators(.never)
            }
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.refresh() }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}

struct MeetingRow: View {
    let m: Meeting
    var body: some View {
        let mins = Int(m.start.timeIntervalSinceNow / 60)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(m.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                Text("\(m.start.formatted(date: .omitted, time: .shortened)) – \(m.end.formatted(date: .omitted, time: .shortened))"
                     + (mins > 0 ? " · " + L("\(mins >= 60 ? "\(mins / 60) sa \(mins % 60) dk" : "\(mins) dk") sonra", "in \(mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(mins) min")") : L(" · şimdi", " · now")))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if !m.place.isEmpty { Text(m.place).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if let l = m.link {
                Button { NSWorkspace.shared.open(l) } label: { Label(L("Katıl", "Join"), systemImage: "video.fill").font(.system(size: 11, weight: .medium)) }
                    .buttonStyle(.borderedProminent).controlSize(.small).tint(.blue)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}

// MARK: Pomodoro

@MainActor
final class PomodoroStore: ObservableObject {
    enum Phase { case idle, work, rest }
    @Published var phase: Phase = .idle
    @Published var running = false
    @Published var remaining = 0
    @Published var workMin: Int { didSet { UserDefaults.standard.set(workMin, forKey: "pomo.work") } }
    let restMin = 5
    private var total = 1
    private var endDate = Date()
    private var task: Task<Void, Never>?
    var watched: () -> Bool = { false }
    var onFinish: ((Phase) -> Void)?
    var onActive: ((Bool) -> Void)?
    var progress: Double { total > 0 ? 1 - Double(remaining) / Double(total) : 0 }

    init() { let w = UserDefaults.standard.integer(forKey: "pomo.work"); workMin = w > 0 ? w : 25 }

    func startWork() { begin(.work, workMin * 60) }
    func startRest() { begin(.rest, restMin * 60) }
    private func begin(_ p: Phase, _ sec: Int) {
        phase = p; total = sec; remaining = sec; endDate = Date().addingTimeInterval(Double(sec)); running = true
        onActive?(true); loop()
    }
    func pause() {
        guard running else { return }
        remaining = max(0, Int(endDate.timeIntervalSinceNow.rounded(.up))); running = false; task?.cancel()
    }
    func resume() {
        guard phase != .idle, !running else { return }
        endDate = Date().addingTimeInterval(Double(remaining)); running = true; loop()
    }
    func stop() { task?.cancel(); phase = .idle; running = false; remaining = 0; onActive?(false) }

    /// Panel/ada açıkken her saniye, değilken 15 sn'de bir güncellenir (bitişe kadar kesin uyur).
    private func loop() {
        task?.cancel()
        task = Task {
            while !Task.isCancelled {
                let left = endDate.timeIntervalSinceNow
                if left <= 0 { finish(); return }
                remaining = Int(left.rounded(.up))
                try? await Task.sleep(for: .seconds(min(watched() ? 1 : 15, max(left, 0.3))))
            }
        }
    }
    private func finish() {
        if phase == .work { onFinish?(.work); begin(.rest, restMin * 60) }
        else { stop(); onFinish?(.rest) }
    }
}

struct TimerRing: View {
    @ObservedObject var p: PomodoroStore
    let size: CGFloat, color: Color
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 2)
            Circle().trim(from: 0, to: p.progress).stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(max(1, (p.remaining + 59) / 60))").font(.system(size: size * 0.4, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .foregroundStyle(.white).frame(width: size * 0.85, height: size * 0.85).frame(width: size, height: size).contentShape(Rectangle())
    }
}

struct TimerPanel: View {
    @ObservedObject var p: PomodoroStore
    var body: some View {
        VStack(spacing: 12) {
            HStack { Text(L("Pomodoro", "Pomodoro")).font(.system(size: 13, weight: .semibold)); Spacer() }
            Spacer(minLength: 0)
            Text(p.phase == .idle ? L("Hazır", "Ready") : p.phase == .work ? L("Odaklanma", "Focus") : L("Mola", "Break"))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Text(p.phase == .idle ? String(format: "%02d:00", p.workMin) : String(format: "%02d:%02d", p.remaining / 60, p.remaining % 60))
                .font(.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit())
            if p.phase == .idle {
                Picker("", selection: $p.workMin) { ForEach([15, 25, 45, 50], id: \.self) { Text("\($0) " + L("dk", "min")).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                HStack(spacing: 10) {
                    big("play.fill", L("Başlat", "Start")) { p.startWork() }
                    big("cup.and.saucer.fill", L("Mola", "Break")) { p.startRest() }
                }
            } else {
                HStack(spacing: 10) {
                    big(p.running ? "pause.fill" : "play.fill", p.running ? "Duraklat" : "Devam") { p.running ? p.pause() : p.resume() }
                    big("stop.fill", L("Durdur", "Stop")) { p.stop() }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10).foregroundStyle(.white)
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
    func big(_ icon: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(title, systemImage: icon).font(.system(size: 13, weight: .medium)).frame(width: 120, height: 40)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: Dosya rafı (geçici referans; Ada dosyaları kopyalamaz, taşımaz, değiştirmez)

struct ShelfItem: Identifiable, Equatable { let id = UUID(); let url: URL }

@MainActor
final class ShelfStore: ObservableObject {
    @Published var items: [ShelfItem] = []
    var onChange: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?

    func add(_ urls: [URL]) {
        var n = 0
        for u in urls where FileManager.default.fileExists(atPath: u.path) && !items.contains(where: { $0.url == u }) {
            items.append(ShelfItem(url: u)); n += 1
        }
        if n > 0 { onToast?(n == 1 ? "Rafa eklendi" : L("Rafa \(n) öğe eklendi", "\(n) items added to the shelf")) }
        onChange?(!items.isEmpty)
    }
    func remove(_ i: ShelfItem) { items.removeAll { $0 == i }; onChange?(!items.isEmpty) }
    func clear() { items = []; onChange?(false) }
    /// Rafta duran ama diskten silinmiş dosyaları listeden düşer.
    func prune() {
        let before = items.count
        items.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
        if items.count != before { onChange?(!items.isEmpty) }
    }
    func drop(_ providers: [NSItemProvider]) -> Bool {
        let ps = providers.filter { $0.hasItemConformingToTypeIdentifier("public.file-url") }
        guard !ps.isEmpty else { return false }
        for p in ps {
            _ = p.loadObject(ofClass: URL.self) { url, err in
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    if let url { self.add([url]) } else { self.onToast?(L("Bırakılan öğe okunamadı", "Could not read the dropped item")); Log.w("raf drop hata: \(String(describing: err))") }
                } }
            }
        }
        return true
    }
    func airdrop() {
        let urls = items.map(\.url)
        guard let svc = NSSharingService(named: .sendViaAirDrop), svc.canPerform(withItems: urls) else {
            onToast?(L("AirDrop kullanılamıyor (Wi‑Fi ve Bluetooth açık mı?)", "AirDrop is unavailable (are Wi‑Fi and Bluetooth on?)")); return
        }
        NotificationCenter.default.post(name: .adaCloseClip, object: nil)   // açık panel AirDrop penceresini örtmesin
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { svc.perform(withItems: urls) }
    }
}

struct ShelfPanel: View {
    @ObservedObject var store: ShelfStore
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Dosya rafı", "File shelf")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(L("Temizle", "Clear")) { store.clear() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                    .disabled(store.items.isEmpty)
            }
            if store.items.isEmpty {
                Spacer()
                Text(L("Dosyaları adanın üstüne bırak; burada geçici dururlar.\nBuradan başka yere sürükleyebilirsin.", "Drop files on the island; they stay here temporarily.\nYou can drag them out from here."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
            } else {
                ScrollView { LazyVStack(spacing: 4) { ForEach(store.items) { ShelfRow(item: $0, store: store) } } }.scrollIndicators(.never)
                Button { store.airdrop() } label: {
                    Label(L("AirDrop ile gönder", "Send with AirDrop"), systemImage: "airplayaudio").font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity).frame(height: 30)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Text(L("Raf yalnızca dosyaya işaret eder; Ada dosyayı kopyalamaz, taşımaz, değiştirmez.", "The shelf only points to files; Ada never copies, moves or changes them."))
                    .font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.prune() }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}

struct ShelfRow: View {
    let item: ShelfItem; let store: ShelfStore
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: ModIcons.file(item.url.path)).resizable().frame(width: 26, height: 26)
            Text(item.url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            if hover {
                Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }.help(L("Finder'da göster", "Show in Finder"))
                Button { store.remove(item) } label: { Image(systemName: "xmark") }.help(L("Raftan çıkar (dosya silinmez)", "Remove from shelf (file is not deleted)"))
            }
        }
        .buttonStyle(.plain).font(.system(size: 11))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
    }
}

enum ModIcons {
    @MainActor static var cache: [String: NSImage] = [:]
    @MainActor static func file(_ p: String) -> NSImage {
        if let i = cache[p] { return i }
        let i = NSWorkspace.shared.icon(forFile: p); i.size = NSSize(width: 28, height: 28)
        if cache.count > 60 { cache.removeAll() }
        cache[p] = i; return i
    }
}

// MARK: Son 1 saatte inenler

struct DLItem: Identifiable { var id: URL { url }; let url: URL; let date: Date }

@MainActor
final class DownloadsStore: ObservableObject {
    @Published var items: [DLItem] = []
    var onActive: ((Bool) -> Void)?
    private var src: DispatchSourceFileSystemObject?
    private var debounce: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    let dir = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")

    func start() {
        guard src == nil else { return }
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { Log.w("indirilenler izleme açılamadı"); return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        s.setCancelHandler { close(fd) }
        s.resume(); src = s
        refresh()
    }
    func stop() {
        src?.cancel(); src = nil; expiry?.cancel(); debounce?.cancel(); items = []; onActive?(false)
    }
    private func changed() {   // indirme sürerken çok olay gelir: 1 sn'de bir topla
        debounce?.cancel()
        debounce = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { self.refresh() } }
    }
    func refresh() {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let cutoff = Date().addingTimeInterval(-3600)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        items = files.compactMap { u in
            let ext = u.pathExtension.lowercased()
            guard !["crdownload", "download", "part", "partial"].contains(ext) else { return nil }   // yarım indirmeler
            let v = try? u.resourceValues(forKeys: Set(keys))
            guard let d = v?.addedToDirectoryDate ?? v?.contentModificationDate, d >= cutoff else { return nil }
            return DLItem(url: u, date: d)
        }.sorted { $0.date > $1.date }
        onActive?(!items.isEmpty)
        expiry?.cancel()
        if let last = items.last {   // en eski öğe 1 saati doldurunca listeyi yenile
            let wait = max(1, last.date.addingTimeInterval(3601).timeIntervalSinceNow)
            expiry = Task { try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { self.refresh() } }
        }
    }
}

struct DownloadsPanel: View {
    @ObservedObject var store: DownloadsStore
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Son 1 saatte inenler", "Downloaded in the last hour")).font(.system(size: 13, weight: .semibold)); Spacer()
                Button { NSWorkspace.shared.open(store.dir) } label: { Image(systemName: "folder") }.buttonStyle(.plain).help(L("İndirilenler klasörünü aç", "Open the Downloads folder"))
            }
            if store.items.isEmpty {
                Spacer(); Text(L("Son 1 saatte inen dosya yok.", "No files downloaded in the last hour.")).font(.system(size: 12)).foregroundStyle(.secondary); Spacer()
            } else {
                ScrollView { LazyVStack(spacing: 4) { ForEach(store.items) { DLRow(item: $0) } } }.scrollIndicators(.never)
            }
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.refresh() }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}

struct DLRow: View {
    let item: DLItem
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: ModIcons.file(item.url.path)).resizable().frame(width: 26, height: 26)
            Text(item.url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Text(item.date, style: .relative).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .help(L("Tıkla: Finder'da göster · sürükle: dosyayı bırak", "Click: show in Finder · drag: drop the file"))
    }
}

// MARK: Süreç ölçümü (en çok RAM/CPU kullanan uygulamalar + kaynak uyarısı için ortak)

struct ProcRow: Identifiable { var id: String { key }; let key: String, name: String; let path: String?; var cpu: Double; var mem: UInt64 }

enum ProcSampler {
    struct Raw: Sendable { let key: String, name: String; let path: String?; let mem: UInt64; let cpuNs: UInt64 }
    static let tb: mach_timebase_info_data_t = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return t }()

    static func scan() -> [pid_t: Raw] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var out: [pid_t: Raw] = [:]
        var buf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(got) where pid > 0 {
            var ri = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &ri) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            guard ok == 0, proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { continue }
            let path = String(cString: buf)
            var key = "p:" + (path as NSString).lastPathComponent, name = (path as NSString).lastPathComponent, app: String?
            if let r = path.range(of: ".app/") {
                app = String(path[..<r.lowerBound]) + ".app"
                key = app!; name = ((app! as NSString).lastPathComponent as NSString).deletingPathExtension
            }
            let cpu = (ri.ri_user_time &+ ri.ri_system_time) &* UInt64(tb.numer) / UInt64(max(tb.denom, 1))
            out[pid] = Raw(key: key, name: name, path: app, mem: ri.ri_phys_footprint, cpuNs: cpu)
        }
        return out
    }

    /// Uygulama bazında topla. cpu: bir çekirdeğin yüzdesi (Etkinlik Monitörü gibi; 100 = 1 çekirdek).
    static func aggregate(_ now: [pid_t: Raw], prev: [pid_t: Raw]?, dt: Double) -> [ProcRow] {
        var by: [String: ProcRow] = [:]
        for (pid, r) in now {
            var cpu = 0.0
            if let p = prev?[pid], dt > 0, r.cpuNs >= p.cpuNs { cpu = Double(r.cpuNs - p.cpuNs) / (dt * 1e9) * 100 }
            if var e = by[r.key] { e.cpu += cpu; e.mem += r.mem; by[r.key] = e }
            else { by[r.key] = ProcRow(key: r.key, name: r.name, path: r.path, cpu: cpu, mem: r.mem) }
        }
        return Array(by.values)
    }
}

/// Panel açıkken 2 sn'de bir ölçer; panel kapanınca durur (boşta hiç ölçüm yok).
@MainActor
final class ProcStore: ObservableObject {
    @Published var rows: [ProcRow] = []
    @Published var byCPU = false { didSet { resort() } }
    private var all: [ProcRow] = []
    private var task: Task<Void, Never>?
    private var prev: [pid_t: ProcSampler.Raw]?
    private var prevAt = Date()

    func start() {
        guard task == nil else { return }
        task = Task {
            var first = true
            while !Task.isCancelled {
                let raw = await Task.detached(priority: .utility) { ProcSampler.scan() }.value
                let now = Date()
                all = ProcSampler.aggregate(raw, prev: prev, dt: now.timeIntervalSince(prevAt))
                prev = raw; prevAt = now
                resort()
                try? await Task.sleep(for: .seconds(first ? 0.8 : 2)); first = false
            }
        }
    }
    func stop() { task?.cancel(); task = nil; prev = nil; all = []; rows = [] }
    private func resort() {
        rows = Array(all.sorted { byCPU ? $0.cpu > $1.cpu : $0.mem > $1.mem }.prefix(5))
    }
}

struct ProcsPanel: View {
    @ObservedObject var store: ProcStore
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L("En çok kullananlar", "Top consumers")).font(.system(size: 13, weight: .semibold)); Spacer()
                Picker("", selection: $store.byCPU) { Text("RAM").tag(false); Text("CPU").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 120)
            }
            if store.rows.isEmpty {
                Spacer(); Text(L("Ölçülüyor…", "Measuring…")).font(.system(size: 12)).foregroundStyle(.secondary); Spacer()
            } else {
                let top = store.rows.first.map { store.byCPU ? max($0.cpu, 1) : Double($0.mem) } ?? 1
                VStack(spacing: 6) {
                    ForEach(store.rows) { r in
                        let v = store.byCPU ? r.cpu : Double(r.mem)
                        HStack(spacing: 8) {
                            Image(nsImage: r.path.map { ModIcons.file($0) } ?? NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil) ?? NSImage())
                                .resizable().frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                GeometryReader { g in
                                    Capsule().fill(.white.opacity(0.12)).overlay(alignment: .leading) {
                                        Capsule().fill(.white.opacity(0.55)).frame(width: max(3, g.size.width * min(1, v / top)))
                                    }
                                }.frame(height: 4)
                            }
                            Text(store.byCPU ? "\(Int(r.cpu.rounded()))%" : ByteCountFormatter.string(fromByteCount: Int64(r.mem), countStyle: .memory))
                                .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit()).lineLimit(1)
                                .frame(width: 70, alignment: .trailing)
                        }
                    }
                }
                Spacer(minLength: 0)
                Text(L("CPU: bir çekirdek = %100. Yalnızca bu panel açıkken ölçülür.", "CPU: one core = 100%. Measured only while this panel is open.")).font(.system(size: 9)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.start() }
        .onDisappear { store.stop() }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}

// MARK: Kaynak uyarısı

struct HogAlert: Identifiable, Equatable {
    let id = UUID()
    let key: String, text: String, detail: String
}

/// Sistem geneli 10 sn'de bir bakılır (SysStats'ın son değeri, ek ölçüm yok); yalnızca eşik aşılınca
/// süreç bazlı ölçüm yapılır. Bir uygulama uzun süre (varsayılan 2 dk) eşiğin üstünde kalırsa uyarı çıkar.
@MainActor
final class ResourceWatch {
    unowned let stats: SysStats
    var enabled: () -> Bool = { true }
    var cpuTh: () -> Int = { 30 }      // tek uygulamanın toplam işlemci kapasitesindeki payı (%)
    var ramTh: () -> Int = { 25 }      // tek uygulamanın fiziksel RAM'deki payı (%)
    var showing: () -> Bool = { false }
    var onShow: ((HogAlert) -> Void)?
    private var silenced = Set<String>()
    private var since: [String: Date] = [:]
    private var lastHidden: [String: Date] = [:]
    private var prev: [pid_t: ProcSampler.Raw]?
    private var prevAt = Date()
    private var task: Task<Void, Never>?
    private let phys = Double(ProcessInfo.processInfo.physicalMemory)
    var minSec: Double { let v = UserDefaults.standard.double(forKey: "alert.minSec"); return v > 0 ? v : 120 }

    init(stats: SysStats) { self.stats = stats }

    func start() {
        guard task == nil else { return }
        task = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await tick() } }
    }
    func silence(_ key: String) { silenced.insert(key) }
    func hidden(_ key: String) { lastHidden[key] = Date() }

    private func reset() { since.removeAll(); prev = nil }

    func tick() async {
        guard enabled() else { reset(); return }
        let needCPU = stats.cpu >= cpuTh(), needRAM = stats.mem >= 70
        guard needCPU || needRAM else { reset(); return }
        let raw = await Task.detached(priority: .utility) { ProcSampler.scan() }.value
        let now = Date()
        let hadPrev = prev != nil
        let rows = ProcSampler.aggregate(raw, prev: prev, dt: now.timeIntervalSince(prevAt))
        prev = raw; prevAt = now
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        var hogs: [String: (name: String, kind: Bool, val: Double)] = [:]   // kind: true = CPU
        for r in rows where r.name != "Ada" && r.name != "kernel_task" {
            if needCPU, hadPrev, r.cpu / cores >= Double(cpuTh()) { hogs["cpu:" + r.key] = (r.name, true, r.cpu / cores) }
            if needRAM, Double(r.mem) / phys * 100 >= Double(ramTh()) { hogs["ram:" + r.key] = (r.name, false, Double(r.mem)) }
        }
        since = since.filter { hogs[$0.key] != nil }
        for k in hogs.keys where since[k] == nil { since[k] = now }
        guard !showing() else { return }
        for (k, h) in hogs.sorted(by: { $0.key < $1.key }) {
            guard let s = since[k], now.timeIntervalSince(s) >= minSec, !silenced.contains(k) else { continue }
            if let l = lastHidden[k], now.timeIntervalSince(l) < 60 { continue }   // gizlendikten 1 dk sonra tekrar
            let mins = max(1, Int(now.timeIntervalSince(s) / 60))
            let a = h.kind
                ? HogAlert(key: k, text: L("\(h.name) uzun süredir işlemciyi yoruyor", "\(h.name) has been straining the CPU for a while"), detail: L("Toplam işlemcinin ~%\(Int(h.val.rounded())) · \(mins) dk", "About \(Int(h.val.rounded()))% of total CPU · \(mins) min"))
                : HogAlert(key: k, text: L("\(h.name) uzun süredir RAM'i yoruyor", "\(h.name) has been straining RAM for a while"), detail: ByteCountFormatter.string(fromByteCount: Int64(h.val), countStyle: .memory) + " · \(mins) dk")
            onShow?(a); return
        }
    }
}

struct HogPill: View {
    let a: HogAlert, theme: Theme
    let onAck: () -> Void
    static let size = CGSize(width: 340, height: 62)
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 16))
            VStack(alignment: .leading, spacing: 2) {
                Text(a.text).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(a.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(L("Bilgim var", "Got it"), action: onAck).buttonStyle(.borderedProminent).controlSize(.small).tint(theme.colors[1])
        }
        .foregroundStyle(.white).padding(.horizontal, 12)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.orange.opacity(0.6), lineWidth: 1))
    }
}
