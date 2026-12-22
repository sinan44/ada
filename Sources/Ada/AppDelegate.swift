import AppKit
import SwiftUI
import ServiceManagement
import Combine

final class AdaPanel: NSPanel { override var canBecomeKey: Bool { true } }
/// Panel aktif değilken ilk tıklama da düğmeye ulaşsın (aksi halde Sor/dişli ilk tıkta yutulur).
final class FirstMouseHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Ada şeridindeki tıklamalar SwiftUI hareketine bırakılmaz: çerçeve haritasından doğrudan dağıtılır (animasyon/yeniden çizim yarışı yok).
    var onStripDown: ((NSPoint) -> Bool)?
    private var swallowed = false
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if onStripDown?(p) == true { swallowed = true; return }
        swallowed = false; super.mouseDown(with: e)
    }
    override func mouseUp(with e: NSEvent) { if swallowed { swallowed = false; return }; super.mouseUp(with: e) }
    override func mouseDragged(with e: NSEvent) { if swallowed { return }; super.mouseDragged(with: e) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    var panel: NSPanel!
    var hostSize = CGSize(width: 420, height: 90)
    var notch = CGSize(width: 190, height: 32)
    var statusItem: NSStatusItem!

    var cancellables = Set<AnyCancellable>()
    lazy var shot = ShotController(clip: state.clip)
    lazy var ask = AskController(clip: state.clip)
    let bridge = BridgeServer()
    let hotkey = HotKeyMonitor(key: DKey.load(DKey.shotKey, .ctrl))
    let selHotkey = HotKeyMonitor(key: DKey.load(DKey.selKey, .cmdR))
    let settingsHost = WindowHost(), helpHost = WindowHost(), setupHost = WindowHost()
    var tipPanel: TipPanel?
    lazy var sel = SelectionController(clip: state.clip)
    lazy var accelCtl = AccelController(store: state.accel)

    func applicationDidFinishLaunching(_ n: Notification) {
        setupPanel()
        shot.theme = { [weak self] in self?.state.theme ?? .aurora }
        shot.onDone = { [weak self] in self?.state.toast($0) }
        ask.onDone = { [weak self] in self?.state.toast($0) }
        state.clip.onToast = { [weak self] in self?.state.toast($0) }
        state.shortcuts.onToast = { [weak self] in self?.state.toast($0) }
        state.onAsk = { [weak self] in self?.ask.showOrFocus() }   // tekrar basınca kapanmaz
        state.askCtl = ask
        ask.present = { [weak self] on in
            guard let s = self else { return }
            if on {
                s.state.panelKind = .ask; s.state.clipOpen = true; s.panel.makeKey()
                // Yazı alanına klavye odağı (SwiftUI odağı nonactivating panelde gecikebiliyor): metin görünümünü bulup odakla.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    func find(_ v: NSView) -> NSTextView? { if let t = v as? NSTextView, t.isEditable { return t }; for c in v.subviews { if let t = find(c) { return t } }; return nil }
                    if let cv = s.panel.contentView, let t = find(cv) { s.panel.makeKey(); s.panel.makeFirstResponder(t) }
                    Log.w("Sor odak: key=\(s.panel.isKeyWindow) first=\(s.panel.firstResponder?.className ?? "-")")
                }
            }
            else if s.state.panelKind == .ask { s.state.clipOpen = false }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            MainActor.assumeIsolated {
                if e.keyCode == 53, self?.state.clipOpen == true, e.window === self?.panel { self?.state.clipOpen = false; return nil }
                return e
            }
        }
        hotkey.onTrigger = { [weak self] in self?.shot.begin() }
        sel.onDone = { [weak self] in self?.state.toast($0) }
        selHotkey.onTrigger = { [weak self] in self?.sel.begin() }
        // İzinler artık kurulum sihirbazında sırayla istenir (ilk açılış); sonradan Ayarlar › Genel'den açılır.
        if !PrefStore.shared.bool("setup.done", false) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showSetup() } }
        state.accel.onToast = { [weak self] in self?.state.toast($0) }
        accelCtl.onDone = { [weak self] in self?.state.toast($0) }
        accelCtl.start()
        state.clip.onNew = { [weak self] in self?.state.clipFlash() }
        state.startStats()
        state.startModules()
        state.refreshAI()
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { if name == NSWorkspace.didActivateApplicationNotification, let a { self?.state.aiActivated(a) } else if let a, AIApps.matches(a) || name == NSWorkspace.didTerminateApplicationNotification { self?.state.refreshAI() } }
            }
        }
        bridge.onEvent = { [weak self] in self?.state.handle($0) }
        bridge.onPermission = { [weak self] m, box in self?.state.addRequest(m, box) }
        bridge.onPermissionGone = { [weak self] box in self?.state.dropRequest(box) }
        applyPrefs()
        NotificationCenter.default.addObserver(forName: .adaApplyPrefs, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPrefs() }
        }
        NotificationCenter.default.addObserver(forName: .adaOpenSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showSettings() }
        }
        NotificationCenter.default.addObserver(forName: .adaOpenSetup, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showSetup() }
        }
        NotificationCenter.default.addObserver(forName: .adaOpenHelp, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showHelp() }
        }
        state.$infoHover.removeDuplicates().sink { [weak self] on in self?.infoTip(on) }.store(in: &cancellables)
        state.$clipOpen.dropFirst().sink { [weak self] open in
            guard let self else { return }
            if open { self.reposition(open: true); self.panel.makeKey() }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if !self.state.clipOpen { self.reposition() } } }
        }.store(in: &cancellables)
        Publishers.Merge(state.$shown.map { _ in () }, state.$active.map { _ in () }).sink { [weak self] _ in
            DispatchQueue.main.async { if self?.state.clipOpen == true { self?.reposition() } }
        }.store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: .adaCloseClip, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.clipOpen = false }
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Global izleyiciye gelen tıklama Ada'ya ulaşmamıştır: adanın üstündeyse bu bir kaçak tıklamadır, kanıt için log'la.
                let sc = self.screen(), m = NSEvent.mouseLocation, dx = abs(m.x - sc.frame.midX), dy = sc.frame.maxY - m.y
                if dy <= self.notch.height + 46, dx <= Geo.size(.expanded, notch: self.notch, count: self.state.iconCount, stats: self.state.statsCount).width / 2 {
                    Log.w("KAÇAK tıklama (Ada'ya ulaşmadı) dx=\(Int(dx)) dy=\(Int(dy)) mode=\(self.state.mode) hov=\(self.state.hovering) ign=\(self.panel.ignoresMouseEvents) inside=\(self.mouseInside())")
                }
                if self.state.clipOpen, !self.mouseInside() { self.state.clipOpen = false }
            }
        }
        state.$requests.sink { [weak self] _ in DispatchQueue.main.async { self?.panel.ignoresMouseEvents = !(self?.mouseInside() ?? false) } }.store(in: &cancellables)
        state.$hogAlert.sink { [weak self] _ in DispatchQueue.main.async { self?.panel.ignoresMouseEvents = !(self?.mouseInside() ?? false) } }.store(in: &cancellables)
        registerLogin()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(forName: .init("ada.debug.active"), object: nil, queue: .main) { [weak self] n in
            let names = (n.object as? String)?.split(separator: ",").map(String.init) ?? []
            MainActor.assumeIsolated { self?.state.active = Set(names.compactMap(Module.init(rawValue:))) }
        }
        dn.addObserver(forName: .init("ada.debug.notify"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.notify() }
        }
        dn.addObserver(forName: .init("ada.debug.clip"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.state.clipOpen = (n.object as? String) != "close" }
        }
        dn.addObserver(forName: .init("ada.debug.dump"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let c = self?.state.clip else { return }
                let q = (n.object as? String) ?? ""
                c.query = q
                var out = "q=\(q) session=\(c.session.count) filtered=\(c.filteredSession().count) persistent=\(c.persistent.count)\n"
                for i in c.filteredSession().prefix(10) { out += "S \(i.kind) \(i.persistent) [\(i.text.prefix(30))] ocr=[\(i.ocr.replacingOccurrences(of: "\n", with: " "))]\n" }
                for i in c.persistent.prefix(10) { out += "P \(i.kind) [\(i.text.prefix(30))] ocr=[\(i.ocr.prefix(30))] img=\(i.imagePath ?? "-")\n" }
                try? out.write(toFile: NSHomeDirectory() + "/Library/Caches/Ada/dump.txt", atomically: true, encoding: .utf8)
            }
        }
        dn.addObserver(forName: .init("ada.debug.persist"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if let c = self?.state.clip, let i = Int((n.object as? String) ?? "0"), i < c.session.count { c.persist(c.session[i]) } }
        }
        dn.addObserver(forName: .init("ada.debug.shot"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if let p = n.object as? String { self?.shot.present(p) } else { self?.shot.begin() } }
        }
        dn.addObserver(forName: .init("ada.debug.asksend"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if let a = AI(rawValue: (n.object as? String) ?? "claude") { self?.ask.debugSend(a, "test sorusu") } }
        }
        dn.addObserver(forName: .init("ada.debug.sel"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sel.begin() }
        }
        dn.addObserver(forName: .init("ada.debug.frames"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let s = self else { return }
                Log.w("panelKind=\(s.state.panelKind) key=\(s.panel.isKeyWindow) first=\(s.panel.firstResponder?.className ?? "-")")
                Log.w("hitMap: \(s.state.hitMap.sorted { $0.value.minX < $1.value.minX }.map { "\($0.key):\(Int($0.value.minX))-\(Int($0.value.maxX))" }.joined(separator: " "))")
                Log.w("strip=\(s.state.stripFrame) gear=\(s.state.gearFrame) info=\(s.state.infoFrame) panelX=\(s.panel.frame.minX)")
                Log.w("info icon x=\(s.infoRect()?.minX ?? -1)...\(s.infoRect()?.maxX ?? -1) hotkeys shot=\(s.hotkey.key) sel=\(s.selHotkey.key) clipRunning=\(s.state.clip.running) bridge=\(s.bridge.running) lang=\(Lang.isTR ? "tr" : "en")")
                Log.w("frames iconsW=\(Geo.iconsW(s.notch, s.state.iconCount, stats: s.state.statsCount, big: true)) clipW=\(Geo.clipW) icons=\(s.state.iconCount) stats=\(s.state.statsCount) padL=padR=16 mode=\(s.state.mode) hov=\(s.state.hovering) pinned=\(s.state.pinned) panel=\(s.panel.frame) inside=\(s.mouseInside())")
            }
        }
        dn.addObserver(forName: .init("ada.debug.settings"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                if (n.object as? String) == "close" { self?.settingsHost.close(); return }
                SettingsNav.initial = Int((n.object as? String) ?? "0") ?? 0; self?.settingsHost.close(); self?.showSettings() }
        }
        dn.addObserver(forName: .init("ada.debug.snap"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                let w = ((n.object as? String) == "setup" ? self?.setupHost.window : (n.object as? String) == "help" ? self?.helpHost.window : (n.object as? String) == "island" ? self?.panel : self?.settingsHost.window), v = w?.contentView
                if (n.object as? String) == "island", let r = self?.infoRect(), let f = self?.panel.frame { Log.w("info frame (SwiftUI)=\(self?.state.infoFrame ?? .zero) rect panel-içi x=\(r.minX - f.minX)..\(r.maxX - f.minX) panelW=\(f.width)") }
                v?.needsLayout = true; v?.layoutSubtreeIfNeeded(); v?.displayIfNeeded()
                guard let v, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { Log.w("snap: pencere yok"); return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/Ada/snap.png"))
                Log.w("snap yazıldı \(v.bounds)")
            }
        }
        dn.addObserver(forName: .init("ada.debug.setup"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if (n.object as? String) == "reset" { PrefStore.shared.set("setup.done", false) } else { self?.showSetup() } }
        }
        dn.addObserver(forName: .init("ada.debug.help"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if (n.object as? String) == "close" { self?.helpHost.close() } else { self?.showHelp() } }
        }
        dn.addObserver(forName: .init("ada.debug.pref"), object: nil, queue: .main) { n in
            let p = ((n.object as? String) ?? "").components(separatedBy: "=")
            MainActor.assumeIsolated { if p.count == 2 { if p[1] == "true" || p[1] == "false" { PrefStore.shared.set(p[0], p[1] == "true") } else { PrefStore.shared.set(p[0], p[1]) } } }
        }
        dn.addObserver(forName: .init("ada.debug.info"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.state.infoHover = (n.object as? String) != "off" }
        }
        dn.addObserver(forName: .init("ada.debug.ask"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ask.show() }
        }
        dn.addObserver(forName: .init("ada.debug.shortcut"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let s = self else { return }
                if let p = n.object as? String, !p.isEmpty { s.state.shortcuts.add([URL(fileURLWithPath: p)]) }
                s.state.panelKind = .shortcuts; s.state.clipOpen = true
                for (g, l) in s.state.shortcuts.groups() { Log.w("grup \(g.title) logo=\(g.logo != nil): \(l.map { $0.name })") }
            }
        }
        dn.addObserver(forName: .init("ada.debug.tools"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.state.panelKind = .tools; self?.state.clipOpen = (n.object as? String) != "close" }
        }
        dn.addObserver(forName: .init("ada.debug.hog"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.showHog(HogAlert(key: "cpu:test", text: "Test uzun süredir işlemciyi yoruyor", detail: "deneme")) }
        }
        dn.addObserver(forName: .init("ada.debug.music"), object: nil, queue: .main) { [weak self] n in
            let p = ((n.object as? String) ?? "Playing|Deneme Şarkı|Sanatçı").components(separatedBy: "|")
            MainActor.assumeIsolated { self?.state.music.update(.music, p[0], p.count > 1 ? p[1] : "", p.count > 2 ? p[2] : "") }
        }
        dn.addObserver(forName: .init("ada.debug.pomo"), object: nil, queue: .main) { _ in
            NotificationCenter.default.post(name: .adaStartPomodoro, object: nil)
        }
        dn.addObserver(forName: .init("ada.debug.panel"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let s = self else { return }
                let m = (n.object as? String) ?? ""
                let k: [String: AppState.PanelKind] = ["music": .music, "calendar": .calendar, "timer": .timer, "shelf": .shelf, "magic": .magic, "downloads": .downloads, "procs": .procs]
                if let k = k[m] { s.state.panelKind = k; s.state.clipOpen = true } else { s.state.clipOpen = false }
            }
        }
        dn.addObserver(forName: .init("ada.debug.magic"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let m = self?.state.magic else { return }
                let p = ((n.object as? String) ?? "").components(separatedBy: "|")
                guard p.count >= 1 else { return }
                if p[0] == "dir", p.count > 1 { m.outDir = URL(fileURLWithPath: p[1]); return }
                if p[0] == "show" { self?.state.panelKind = .magic; self?.state.clipOpen = true; return }
                guard p.count > 1 else { return }
                m.choose(URL(fileURLWithPath: p[1]))
                switch p[0] {
                case "conv": m.fmtID = p.count > 2 ? p[2] : "public.png"; m.fmtQuality = Double(p.count > 3 ? p[3] : "0.85") ?? 0.85; m.runImageConvert()
                case "img": m.imgMode = 0; m.quality = Double(p.count > 2 ? p[2] : "0.6") ?? 0.6; m.runImageCompress()
                case "imgt": m.imgMode = 1; m.targetMB = Double(p.count > 2 ? p[2] : "1") ?? 1; m.runImageCompress()
                case "resize": m.wText = p.count > 2 ? p[2] : ""; m.hText = p.count > 3 ? p[3] : ""; m.runImageResize()
                case "pdf": m.runDocCompress(strong: p.count > 2 && p[2] == "strong")
                case "ooxml": m.runDocCompress()
                case "sel":
                    m.openSelection()
                    Task { @MainActor in
                        for _ in 0..<300 where m.page == .working { try? await Task.sleep(for: .milliseconds(200)) }
                        guard m.page == .docSelect else { return }
                        m.picked = Set((p.count > 2 ? p[2] : "0").split(separator: ",").compactMap { Int($0) })
                        m.exportSelection()
                    }
                default: break
                }
            }
        }
        dn.addObserver(forName: .init("ada.debug.shelf"), object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if let p = n.object as? String { self?.state.shelf.add([URL(fileURLWithPath: p)]) } }
        }
        dn.addObserver(forName: .init("ada.debug.clear"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.active = [] }
        }
    }

    func screen() -> NSScreen { NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0] }

    func measureNotch(_ s: NSScreen) {
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            notch = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        } else {
            notch = CGSize(width: 190, height: 0) // çentiksiz ekran: menü çubuğu altına değil üst kenara
        }
    }

    func setupPanel() {
        let s = screen(); measureNotch(s)
        panel = AdaPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true   // yalnızca görünen alanın üstündeyken tıklama alır
        let host = FirstMouseHost(rootView: AdaView(state: state, notch: notch))
        host.onStripDown = { [weak self] p in self?.stripDown(p, flipped: host.isFlipped) ?? false }
        panel.contentView = host
        panel.acceptsMouseMovedEvents = true   // fare panelin üstündeyken de hareketler yerel izleyiciye gelsin (hover/tıklama maskesi güncel kalsın)
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in   // sürükle-bırak için ada alanı tıklama alsın
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] e in
            MainActor.assumeIsolated { self?.mouseMoved() }; return e
        }
        reposition()
        panel.orderFrontRegardless()
        setupFullScreenWatch()
        setupMenuWatch()
        _ = keyWatch
    }

    // MARK: Öndeki uygulamanın menüsü adaya değiyorsa kapalı halde ikonlar sondan kırpılır (Erişilebilirlik ile ölçülür; yalnızca uygulama değişince).
    func setupMenuWatch() {
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { for d in [0.15, 0.8] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { self?.measureMenu() } } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.measureMenu() }
        }
        state.$active.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.measureMenu() } }.store(in: &cancellables)
        measureMenu()
    }
    var lastMenuEnd: CGFloat?
    func measureMenu() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let pid = app.processIdentifier
        Task.detached(priority: .utility) { [weak self] in
            var end: CGFloat?, desc = [String]()
            let hasNotch = await MainActor.run { (self?.notch.height ?? 0) > 0 }
            let notchLeft = await MainActor.run { self?.screen().frame.midX ?? 0 } - (await MainActor.run { self?.notch.width ?? 0 }) / 2
            if AXIsProcessTrusted() {
                let el = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(el, 0.4)
                var bar: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXMenuBarAttribute as CFString, &bar) == .success, let bar {
                    var kids: CFTypeRef?
                    if AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &kids) == .success, let arr = kids as? [AXUIElement] {
                        for k in arr {
                            var pv: CFTypeRef?, sv: CFTypeRef?
                            guard AXUIElementCopyAttributeValue(k, kAXPositionAttribute as CFString, &pv) == .success,
                                  AXUIElementCopyAttributeValue(k, kAXSizeAttribute as CFString, &sv) == .success else { continue }
                            var pt = CGPoint.zero, sz = CGSize.zero
                            AXValueGetValue(pv as! AXValue, .cgPoint, &pt); AXValueGetValue(sv as! AXValue, .cgSize, &sz)
                            desc.append("\(Int(pt.x))-\(Int(pt.x + sz.width))")
                            if sz.width > 0, (pt.x < notchLeft - 4 || !hasNotch) { end = max(end ?? 0, pt.x + sz.width) }   // çentiğin altına taşan (gizli) öğeler sayılmaz
                        }
                    }
                }
            }
            let dd = desc.joined(separator: " "), nm = app.localizedName ?? "?"
            await MainActor.run { Log.w("menü öğeleri [\(nm)]: \(dd)"); self?.applyMenuEnd(end) }
        }
    }
    var axWarned = false
    /// Sağdaki durum simgelerinin en sol kenarı (CGWindowList, katman 25; Ada'nın kendisi hariç). Ölçülemezse nil.
    func statusItemsLeft() -> CGFloat? {
        let s = screen(), me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        var minX: CGFloat?
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 25, (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let x = b["X"] ?? 0, y = b["Y"] ?? 0, wd = b["Width"] ?? 0, h = b["Height"] ?? 0
            guard y < 8, h > 8, h < 60, wd > 0, wd < 400, x > s.frame.midX, x < s.frame.maxX else { continue }
            minX = min(minX ?? .infinity, x)
        }
        return minX
    }
    func applyMenuEnd(_ end: CGFloat?) {
        lastMenuEnd = end
        let trusted = AXIsProcessTrusted()
        let s = screen(), right = statusItemsLeft()
        let w = Geo.iconsW(notch, state.closedKeys.count, stats: 0)
        var thin = false
        if notch.height == 0 {
            // Çentiksiz ekran: ada menü çubuğunun ortasında. Menüye ya da sağdaki simgelere değecekse ya da ölçülemiyorsa ince çizgi.
            if let end, let right { thin = s.frame.midX - w / 2 < end + 8 || s.frame.midX + w / 2 > right - 8 } else { thin = true }
        }
        Log.w("menü ölçümü: izin=\(trusted) menüSonu=\(end.map { Int($0) } ?? -1) simgeSol=\(right.map { Int($0) } ?? -1) adaSol=\(Int(s.frame.midX - w / 2)) adaSağ=\(Int(s.frame.midX + w / 2)) → \(thin ? "ince çizgi" : "ikonlu")")
        if !trusted, !axWarned { axWarned = true; state.toast(L("Menü çakışması için Erişilebilirlik izni gerekli (Ayarlar → Gizlilik)", "Accessibility permission needed to avoid the app menu (System Settings → Privacy)")) }
        if thin != state.closedThin { state.closedThin = thin }
    }

    // MARK: Tam ekran: başka bir uygulama ekranı tamamen kaplıyorsa ada gizlenir, çıkınca geri gelir.
    var fullScreenHidden = false
    func setupFullScreenWatch() {
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateFullScreen()
                    // Tam ekran geçiş animasyonu bitince tekrar kontrol et
                    for d in [0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { self?.updateFullScreen() } }
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateFullScreen() }
        }
        updateFullScreen()
    }
    func screenHasFullScreenWindow() -> Bool {
        let s = screen(), primaryH = NSScreen.screens.first?.frame.height ?? s.frame.height
        let want = CGRect(x: s.frame.minX, y: primaryH - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        let me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            if abs(r.minX - want.minX) < 2, abs(r.minY - want.minY) < 2, abs(r.width - want.width) < 2, abs(r.height - want.height) < 2 { return true }
        }
        return false
    }
    func updateFullScreen() {
        let fs = screenHasFullScreenWindow()
        guard fs != fullScreenHidden else { return }
        fullScreenHidden = fs
        Log.w("tam ekran=\(fs)")
        if fs { state.hovering = false; state.clipOpen = false; panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    func reposition(open forced: Bool? = nil) {
        let s = screen(); measureNotch(s)
        let open = forced ?? state.clipOpen
        Geo.clipW = Geo.clipWidth(notch, state.iconCount, stats: state.statsCount)
        // Kapalı panel de genişlemiş adayı (dişli + bilgi dahil) sığdıracak genişlikte: aksi halde sağ uçtaki ikonlar pencere dışında kalır
        // ve panel açılırken pencere genişliği değişip ada yana kayar. Açık/kapalı genişlik aynı → merkez sabit.
        let w = max(Geo.clipW + 40, notch.width + 240)
        let h = open ? notch.height + 46 + Geo.clipH + 20 : notch.height + 160
        panel.setFrame(NSRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h), display: true)
        Log.w("reposition open=\(open) panel.midX=\(panel.frame.midX) screen.midX=\(s.frame.midX) w=\(w) info=\(infoRect().map { "\($0.minX)..\($0.maxX)" } ?? "-")")
        (panel.contentView as? NSHostingView<AdaView>)?.rootView = AdaView(state: state, notch: notch)
    }

    var leaveTask: Task<Void, Never>?
    var enterTask: Task<Void, Never>?

    /// Fare gerçekten görünen adanın (çentik + gövde) içinde mi?
    func mouseInside() -> Bool {
        if islandInside() { return true }
        let size: CGSize
        if !state.requests.isEmpty { size = RequestPill.size } else if state.hogAlert != nil { size = HogPill.size } else { return false }
        let s = screen(), p = NSEvent.mouseLocation
        let dx = abs(p.x - s.frame.midX), dy = s.frame.maxY - p.y, top = notch.height + 46 + 6
        return dx <= size.width / 2 && dy >= top && dy <= top + size.height
    }
    func islandInside() -> Bool {
        let s = screen(), p = NSEvent.mouseLocation
        let dx = abs(p.x - s.frame.midX), dy = s.frame.maxY - p.y
        guard dy >= 0 else { return false }
        if state.clipOpen {
            if dy <= notch.height { return dx <= Geo.clipW / 2 }
            return dx <= Geo.clipW / 2 && dy <= notch.height + 46 + Geo.clipH
        }
        let hit = state.geoSize(state.mode, notch: notch)
        let bodyW = hit.width, bodyH = hit.height
        if dy <= notch.height { return dx <= notch.width / 2 }
        let thin = state.closedThin && state.mode != .expanded   // ince çizgi: yalnızca çizginin kendisi (+1 pt) hover/tıklama alır, alttaki menüler tıklanabilir
        return dx <= bodyW / 2 && dy <= notch.height + (thin ? bodyH + 1 : max(bodyH, 6))
    }

    /// Bilgi ikonunun ekran dikdörtgeni (ada genişlemişken; içerik ortalı, sağ uçta: ... dişli, bilgi).
    func infoRect() -> NSRect? {
        guard state.mode == .expanded || state.clipOpen else { return nil }
        let s = screen()
        let contentW = Geo.iconsW(notch, state.iconCount, stats: state.statsCount, big: true) - 32
        let right = s.frame.midX + contentW / 2
        let f = state.infoFrame, pf = panel.frame
        if f.width > 0 && state.mode == .expanded {   // gerçek ölçüm
            return NSRect(x: pf.minX + f.minX - 4, y: pf.maxY - f.maxY - 6, width: f.width + 8, height: f.height + 12)
        }
        return NSRect(x: right - 22, y: s.frame.maxY - notch.height - 46, width: 22, height: 46)
    }

    /// Şerit bölgesindeki (çentik altı, 46 pt) tıklamayı en yakın öğeye dağıtır. true = tüketildi.
    func stripDown(_ raw: NSPoint, flipped: Bool) -> Bool {
        let h = panel.frame.height
        let p = flipped ? raw : NSPoint(x: raw.x, y: h - raw.y)   // sol üst başlangıçlı
        let top = notch.height, bottom = notch.height + (state.mode == .line ? 8 : 46)
        guard p.y >= top - 2, p.y <= bottom else {
            Log.w("tıklama şerit dışı p=\(Int(p.x)),\(Int(p.y)) mode=\(state.mode) clip=\(state.clipOpen)"); return false
        }
        // Çerçeveleri yatayda yarım boşluk (6 pt) genişlet: ikonlar arası ölü bölge kalmasın; x'e göre en yakını seç.
        let cands = state.hitMap.filter { p.x >= $0.value.minX - 6 && p.x <= $0.value.maxX + 6 }
        let id = cands.min { abs($0.value.midX - p.x) < abs($1.value.midX - p.x) }?.key
        Log.w("tıklama p=\(Int(p.x)),\(Int(p.y)) mode=\(state.mode) hov=\(state.hovering) ign=\(panel.ignoresMouseEvents) → \(id ?? "boşluk") [\(state.hitMap.sorted { $0.value.minX < $1.value.minX }.map { "\($0.key):\(Int($0.value.minX))-\(Int($0.value.maxX))" }.joined(separator: " "))]")
        if let id { state.tap(id) }
        return true
    }

    func applyPrefs() {
        let p = PrefStore.shared
        hotkey.key = DKey.load(DKey.shotKey, .ctrl); selHotkey.key = DKey.load(DKey.selKey, .cmdR)
        if p.bool("feat.shot", true) { hotkey.start() } else { hotkey.stop() }
        if p.bool("feat.sel", true) { selHotkey.start() } else { selHotkey.stop() }
        if p.bool("feat.clip", true) { state.clip.start() } else { state.clip.stop() }
        if p.bool("feat.bridge", true) { bridge.start() } else { bridge.stop() }
        accelCtl.applyKeys()
        registerLogin()
    }

    func showSettings() {
        state.clipOpen = false   // açık panel pencerenin üstünde kalmasın
        settingsHost.show(title: L("Ada Ayarları", "Ada Settings"), size: NSSize(width: 820, height: 600), min: NSSize(width: 760, height: 500)) { SettingsView(state: state) }
    }
    func showSetup() {
        state.clipOpen = false
        setupHost.show(title: L("Ada Kurulum", "Ada Setup"), size: NSSize(width: 600, height: 480), min: NSSize(width: 560, height: 440)) {
            SetupView(state: state) { [weak self] in PrefStore.shared.set("setup.done", true); self?.setupHost.close() }
        }
    }
    func showHelp() {
        state.clipOpen = false
        helpHost.show(title: L("Ada Yardım", "Ada Help"), size: NSSize(width: 640, height: 640), min: NSSize(width: 560, height: 480)) { HelpView() }
    }

    func infoTip(_ on: Bool) {
        if !on { tipPanel?.orderOut(nil); tipPanel?.contentView = nil; tipPanel = nil; return }
        guard tipPanel == nil else { return }
        let host = NSHostingView(rootView: InfoTip(state: state)); host.layoutSubtreeIfNeeded()
        let size = host.fittingSize, s = screen()
        let open = state.clipOpen
        let x = open ? s.frame.midX + Geo.clipW / 2 + 8 : s.frame.midX - size.width / 2
        let y = s.frame.maxY - notch.height - 46 - 8 - size.height
        let p = TipPanel(contentRect: NSRect(x: min(x, s.frame.maxX - size.width - 8), y: y, width: size.width, height: size.height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .statusBar; p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = host; p.orderFrontRegardless(); tipPanel = p
        Log.w("bilgi ipucu: \(p.frame)")
    }

    var autoCloseTask: Task<Void, Never>?
    var lastKeyAt = Date.distantPast
    lazy var keyWatch: Any? = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in self?.lastKeyAt = Date(); return e }
    /// Panel açıkken fare ada/panel üstünde değilse ~1,2 sn sonra kapanır. Yazı yazarken, dikte, sürükleme ve dosya seçici açıkken kapanmaz.
    func userBusy() -> Bool {
        if NSEvent.pressedMouseButtons != 0 || Dictation.anyListening { return true }
        if NSApp.windows.contains(where: { $0 is NSSavePanel && $0.isVisible }) { return true }
        if panel.isKeyWindow, let t = panel.firstResponder as? NSTextView, t.isEditable {
            if Date().timeIntervalSince(lastKeyAt) < 3 { return true }   // son birkaç sn'de yazıldı
            // Yazılmış içerik kaybolacaksa açık kal (pano araması hariç: arama metni kaybolsa da sorun değil); boş alan tek başına engellemez.
            if !t.string.isEmpty, state.panelKind != .clip { return true }
        }
        return false
    }
    func armAutoClose() {
        guard state.clipOpen, autoCloseTask == nil else { return }
        autoCloseTask = Task { @MainActor in
            defer { self.autoCloseTask = nil }
            try? await Task.sleep(for: .milliseconds(1200))
            while !Task.isCancelled, self.state.clipOpen {
                if self.islandInside() || self.mouseInside() { return }   // fare geri geldi: süre sıfırlanır
                if self.userBusy() { try? await Task.sleep(for: .milliseconds(500)); continue }
                self.state.clipOpen = false   // "Sabit açık"ta ada geniş kalır (mode: pinned)
                if !self.state.pinned { self.state.hovering = false }
                self.panel.ignoresMouseEvents = !self.mouseInside()
                return
            }
        }
    }

    func mouseMoved() {
        if fullScreenHidden { return }
        if state.clipOpen {
            if islandInside() { autoCloseTask?.cancel(); autoCloseTask = nil } else { armAutoClose() }
        }
        let inside = islandInside()
        let onInfo = inside && (infoRect()?.contains(NSEvent.mouseLocation) ?? false)
        if onInfo != state.infoHover { state.infoHover = onInfo }
        panel.ignoresMouseEvents = !mouseInside()
        if inside {
            leaveTask?.cancel(); leaveTask = nil
            if !state.hovering, enterTask == nil {
                enterTask = Task { @MainActor in   // kısa bekleme: yanlışlıkla açılmasın
                    try? await Task.sleep(for: .milliseconds(150))
                    if !Task.isCancelled, self.islandInside() { self.state.hovering = true }
                    self.enterTask = nil
                }
            }
        } else {
            enterTask?.cancel(); enterTask = nil
            if state.hovering, leaveTask == nil {
                leaveTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    if !Task.isCancelled, !self.islandInside() { self.state.hovering = false; self.panel.ignoresMouseEvents = !self.mouseInside() }
                    self.leaveTask = nil
                }
            }
        }
    }

    @objc func togglePin(_ s: NSMenuItem) {
        state.pinned.toggle(); s.state = state.pinned ? .on : .off
    }

    @objc func pickTheme(_ s: NSMenuItem) {
        if let t = Theme(rawValue: s.representedObject as? String ?? "") { state.theme = t }
    }

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "circle.dotted", accessibilityDescription: "Ada")
        let menu = NSMenu()
        let pin = NSMenuItem(title: L("Sabit açık", "Always expanded"), action: #selector(togglePin(_:)), keyEquivalent: "")
        pin.target = self; pin.state = state.pinned ? .on : .off; menu.addItem(pin)
        let themeItem = NSMenuItem(title: L("Tema", "Theme"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for t in Theme.allCases {
            let i = NSMenuItem(title: t.name, action: #selector(pickTheme(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = t.rawValue; sub.addItem(i)
        }
        themeItem.submenu = sub; menu.addItem(themeItem); menu.addItem(.separator())
        menu.addItem(withTitle: L("Ada'dan çık", "Quit Ada"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    func registerLogin() {
        // Yalnızca .app paketi olarak çalışırken geçerli.
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        if PrefStore.shared.bool("launch.login", true) {
            if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
        } else if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        }
    }
}
