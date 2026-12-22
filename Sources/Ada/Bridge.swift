import Foundation
import Darwin

// MARK: - Yerel Unix soket köprüsü (araçtan bağımsız): `Ada notify`, `Ada hook claude`
// Dışarıya port açılmaz; soket yalnızca bu kullanıcıya (0600) açıktır.

enum BridgePath {
    static var dir: String { NSHomeDirectory() + "/Library/Application Support/Ada" }
    static var sock: String { dir + "/ada.sock" }
}

struct BridgeMsg {
    var tool = "", event = "", title = "", message = "", session = "", name = ""
    init(_ d: [String: Any]) {
        tool = d["tool"] as? String ?? "Yapay zekâ"
        event = d["event"] as? String ?? "info"
        title = d["title"] as? String ?? ""
        message = d["message"] as? String ?? ""
        session = d["session"] as? String ?? ""
        name = d["name"] as? String ?? ""
    }
}

private func sockAddr(_ path: String) -> sockaddr_un {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    let b = Array(path.utf8.prefix(103))
    withUnsafeMutableBytes(of: &a.sun_path) { p in for (i, c) in b.enumerated() { p[i] = c } }
    return a
}

/// Karar kutusu: soket iş parçacığı ile ana iş parçacığı arasında.
final class DecisionBox: @unchecked Sendable {
    private let l = NSLock(); private var v: String?
    func set(_ s: String) { l.lock(); if v == nil { v = s }; l.unlock() }
    var value: String? { l.lock(); defer { l.unlock() }; return v }
}

final class BridgeServer: @unchecked Sendable {
    /// Ana iş parçacığında çağrılır.
    var onEvent: ((BridgeMsg) -> Void)?
    var onPermission: ((BridgeMsg, DecisionBox) -> Void)?
    var onPermissionGone: ((DecisionBox) -> Void)?
    private var fd: Int32 = -1

    func stop() { if fd >= 0 { shutdown(fd, SHUT_RDWR); close(fd); fd = -1; unlink(BridgePath.sock) } }
    var running: Bool { fd >= 0 }

    func start() {
        guard fd < 0 else { return }
        try? FileManager.default.createDirectory(atPath: BridgePath.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(BridgePath.sock)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { Log.w("soket açılamadı"); return }
        var a = sockAddr(BridgePath.sock)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0 else { Log.w("soket bind hatası \(errno)"); return }
        chmod(BridgePath.sock, 0o600)
        listen(fd, 8)
        let lfd = fd
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(lfd, nil, nil)
                if c < 0 { if errno == EINTR { continue }; return }
                Thread.detachNewThread { self.handle(c) }
            }
        }
        Log.w("köprü dinliyor: \(BridgePath.sock)")
    }

    private func handle(_ c: Int32) {
        defer { close(c) }
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { return }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var data = Data(), buf = [UInt8](repeating: 0, count: 4096)
        while data.count < 65536, !data.contains(10) {
            let n = read(c, &buf, buf.count); if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
        }
        guard let line = data.split(separator: 10).first,
              let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { return }
        let m = BridgeMsg(obj)
        guard m.event == "permission" else {
            DispatchQueue.main.async { self.onEvent?(m) }
            _ = write(c, "ok\n", 3); return
        }
        let box = DecisionBox()
        DispatchQueue.main.async { self.onPermission?(m, box) }
        let deadline = Date().addingTimeInterval(590)
        while Date() < deadline {
            if let d = box.value { let s = "{\"decision\":\"\(d)\"}\n"; _ = write(c, s, s.utf8.count); return }
            var p = pollfd(fd: c, events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, 300) > 0 {   // istemci kapandı (kullanıcı terminalde yanıtladı / iptal)
                var b: UInt8 = 0
                if read(c, &b, 1) <= 0 { box.set("gone"); DispatchQueue.main.async { self.onPermissionGone?(box) }; return }
            }
        }
        box.set("gone"); DispatchQueue.main.async { self.onPermissionGone?(box) }
    }
}

// MARK: - İstemci (CLI)

enum BridgeClient {
    /// Ada çalışmıyorsa nil. `wait`: yanıt beklenecek saniye.
    static func send(_ obj: [String: Any], wait: Int32 = 3) -> String? {
        guard FileManager.default.fileExists(atPath: BridgePath.sock),
              let d = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { return nil }
        defer { close(fd) }
        var a = sockAddr(BridgePath.sock)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0 else { return nil }
        var line = d; line.append(10)
        guard line.withUnsafeBytes({ write(fd, $0.baseAddress, line.count) }) == line.count else { return nil }
        var out = Data(), buf = [UInt8](repeating: 0, count: 512)
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while !out.contains(10) {
            if poll(&p, 1, wait * 1000) <= 0 { break }
            let n = read(fd, &buf, buf.count); if n <= 0 { break }
            out.append(contentsOf: buf[0..<n])
        }
        return String(data: out, encoding: .utf8)
    }

    /// `Ada notify --tool X --event done|waiting|info|start --message "…"`
    static func notify(_ a: [String]) {
        func opt(_ k: String) -> String? { a.firstIndex(of: k).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        _ = send(["tool": opt("--tool") ?? "Yapay zekâ", "event": opt("--event") ?? "info",
                  "message": opt("--message") ?? "", "session": opt("--session") ?? "",
                  "name": opt("--name") ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent])
    }

    /// Oturum adı: kayıt dosyasındaki (transcript) son oturum başlığı; yoksa çalışma klasörünün adı.
    static func claudeSessionName(_ j: [String: Any]) -> String {
        if let tp = j["transcript_path"] as? String, let h = FileHandle(forReadingAtPath: tp) {
            defer { try? h.close() }
            let size = (try? h.seekToEnd()) ?? 0
            try? h.seek(toOffset: size > 400_000 ? size - 400_000 : 0)
            if let d = try? h.readToEnd(), let t = String(data: d, encoding: .utf8) {
                for key in ["\"customTitle\":\"", "\"agentName\":\""] {
                    if let r = t.range(of: key, options: .backwards) {
                        let rest = t[r.upperBound...]
                        if let e = rest.firstIndex(of: "\""), e > rest.startIndex { return String(rest[..<e]) }
                    }
                }
            }
        }
        if let cwd = j["cwd"] as? String, !cwd.isEmpty { return URL(fileURLWithPath: cwd).lastPathComponent }
        return ""
    }

    /// `Ada hook claude`: Claude Code hook girdisi stdin'den gelir. Hata olursa sessizce çıkar (Claude Code'u asla engellemez).
    static func hookClaude() {
        let inp = FileHandle.standardInput.readDataToEndOfFile()
        guard let j = try? JSONSerialization.jsonObject(with: inp) as? [String: Any] else { return }
        let ev = j["hook_event_name"] as? String ?? ""
        let sid = j["session_id"] as? String ?? ""
        let tool = "Claude Code"
        let name = claudeSessionName(j)
        switch ev {
        case "UserPromptSubmit": _ = send(["tool": tool, "event": "start", "session": sid, "name": name])
        case "Stop": _ = send(["tool": tool, "event": "done", "session": sid, "name": name])
        case "Notification":
            if (j["notification_type"] as? String) == "idle_prompt" {
                _ = send(["tool": tool, "event": "waiting", "message": j["message"] as? String ?? "", "session": sid, "name": name])
            }
        case "PermissionRequest":
            let tn = j["tool_name"] as? String ?? "?"
            let ti = j["tool_input"] as? [String: Any] ?? [:]
            var detail = (ti["command"] ?? ti["file_path"] ?? ti["url"] ?? ti["pattern"] ?? ti["description"]) as? String ?? ""
            if detail.isEmpty, let d = try? JSONSerialization.data(withJSONObject: ti), let s = String(data: d, encoding: .utf8) { detail = s }
            detail = String(detail.replacingOccurrences(of: "\n", with: " ").prefix(160))
            guard let r = send(["tool": tool, "event": "permission", "title": tn, "message": detail, "session": sid, "name": name], wait: 600),
                  let d = r.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let dec = o["decision"] as? String else { return }   // Ada yok / iptal → normal izin penceresi
            var decision: [String: Any] = ["behavior": dec == "allow" ? "allow" : "deny"]
            if dec != "allow" { decision["message"] = "Ada'dan reddedildi." }
            let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            if let od = try? JSONSerialization.data(withJSONObject: out) { FileHandle.standardOutput.write(od) }
        default: break
        }
    }
}

// MARK: - Claude Code hook kurulumu (yedekle + birleştir; mevcutlara dokunmaz)

enum HookInstaller {
    static let events = ["UserPromptSubmit", "Stop", "Notification", "PermissionRequest"]
    static var settingsPath: String { NSHomeDirectory() + "/.claude/settings.json" }

    static func command() -> String { "\"\(Bundle.main.executablePath ?? CommandLine.arguments[0])\" hook claude" }

    /// Dönüş: kullanıcıya gösterilecek sonuç (hata ise başında "!").
    static func install(path: String? = nil, remove: Bool = false) -> String {
        let p = path ?? settingsPath, fm = FileManager.default
        var root: [String: Any] = [:]
        if fm.fileExists(atPath: p) {
            guard let d = fm.contents(atPath: p), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
                return L("!settings.json okunamadı; dokunulmadı.", "!Could not read settings.json; left untouched.")
            }
            root = o
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss-SSS"
            let bak = p + ".ada-yedek-" + f.string(from: Date())
            do { try fm.copyItem(atPath: p, toPath: bak) } catch { return L("!Yedek alınamadı; dokunulmadı.", "!Could not make a backup; left untouched.") }
        } else {
            try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let cmd = command()
        for e in events {
            var groups = hooks[e] as? [[String: Any]] ?? []
            // Önce eski Ada girdilerini ayıkla (yol değişmiş olabilir), sonra gerekiyorsa ekle.
            groups = groups.compactMap { g in
                var g = g
                let hs = (g["hooks"] as? [[String: Any]] ?? []).filter { !(($0["command"] as? String ?? "").hasSuffix(" hook claude") && ($0["command"] as? String ?? "").contains("/Ada")) }
                if hs.isEmpty && (g["hooks"] as? [[String: Any]] ?? []).count > 0 { return nil }
                g["hooks"] = hs; return g
            }
            if !remove { groups.append(["hooks": [["type": "command", "command": cmd, "timeout": e == "PermissionRequest" ? 600 : 10]]]) }
            if groups.isEmpty { hooks.removeValue(forKey: e) } else { hooks[e] = groups }
        }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              (try? out.write(to: URL(fileURLWithPath: p), options: .atomic)) != nil else { return L("!settings.json yazılamadı.", "!Could not write settings.json.") }
        return remove ? L("Claude Code bağlantısı kaldırıldı.", "Claude Code connection removed.") : L("Claude Code bağlandı. Yeni oturumlarda geçerli.", "Claude Code connected. Applies to new sessions.")
    }
}
