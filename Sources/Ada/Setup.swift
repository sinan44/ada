import SwiftUI
import AVFoundation
import Speech
import EventKit

extension Notification.Name {
    static let adaOpenSetup = Notification.Name("ada.openSetup")
}

/// İzinler: durum sorgusu, izin isteme ve Sistem Ayarları bağlantıları (hiçbir izin kendiliğinden verilmez).
enum Perm: String, CaseIterable {
    case accessibility, screen, mic, speech, calendar

    var granted: Bool {
        switch self {
        case .accessibility: return AXIsProcessTrusted()
        case .screen: return CGPreflightScreenCaptureAccess()
        case .mic: return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .speech: return SFSpeechRecognizer.authorizationStatus() == .authorized
        case .calendar: return EKEventStore.authorizationStatus(for: .event) == .fullAccess
        }
    }
    /// Sistem bir kez sorduktan sonra reddedildiyse tekrar sormaz; kullanıcı Sistem Ayarları'na yönlendirilir.
    var denied: Bool {
        switch self {
        case .mic: return [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio))
        case .speech: return [.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus())
        case .calendar: return [.denied, .restricted].contains(EKEventStore.authorizationStatus(for: .event))
        default: return false
        }
    }
    var pane: String {
        let p: String
        switch self {
        case .accessibility: p = "Privacy_Accessibility"
        case .screen: p = "Privacy_ScreenCapture"
        case .mic: p = "Privacy_Microphone"
        case .speech: p = "Privacy_SpeechRecognition"
        case .calendar: p = "Privacy_Calendars"
        }
        return "x-apple.systempreferences:com.apple.preference.security?" + p
    }
    var icon: String {
        switch self {
        case .accessibility: "hand.tap.fill"; case .screen: "rectangle.dashed.badge.record"; case .mic: "mic.fill"
        case .speech: "waveform"; case .calendar: "calendar"
        }
    }
    var title: String {
        switch self {
        case .accessibility: L("Erişilebilirlik", "Accessibility"); case .screen: L("Ekran Kaydı", "Screen Recording")
        case .mic: L("Mikrofon", "Microphone"); case .speech: L("Konuşma tanıma", "Speech Recognition"); case .calendar: L("Takvim", "Calendar")
        }
    }
    var why: String {
        switch self {
        case .accessibility: L("Ada'nın metni diğer uygulamalara yapıştırabilmesi, seçili metni okuyabilmesi, çift tuş kısayollarını dinleyebilmesi ve metin kısaltmalarını açabilmesi için gerekir.",
                               "Lets Ada paste into other apps, read the selected text, listen for double-key shortcuts and expand text snippets.")
        case .screen: L("Ekran görüntüsü alıp yapay zekâya göndermek için gerekir. Görüntüler yalnızca bu Mac'te işlenir.",
                        "Needed to take screenshots and send them to an AI. Images are processed on this Mac only.")
        case .mic: L("Sesli dikte için: yalnızca sen mikrofon düğmesine bastığında dinler.", "For voice dictation: it listens only when you press the microphone button.")
        case .speech: L("Sesli dikteyi yazıya çevirmek için. Çeviri cihaz üstünde yapılır, internete gitmez.", "Turns dictation into text, on this device. Nothing goes online.")
        case .calendar: L("Sıradaki toplantını adada göstermek için takvimini yalnızca okur.", "Reads your calendar (read-only) to show your next meeting on the island.")
        }
    }
    var offNote: String {
        switch self {
        case .accessibility: L("Verilmezse: yapıştırma, seçili metin menüsü, kısaltmalar ve çift tuş kısayolları çalışmaz.", "If skipped: pasting, the selected-text menu, snippets and double-key shortcuts won't work.")
        case .screen: L("Verilmezse: ekran görüntüsü alınamaz.", "If skipped: screenshots are unavailable.")
        case .mic, .speech: L("Verilmezse: sesli dikte çalışmaz; yazarak kullanmaya devam edersin.", "If skipped: dictation is unavailable; typing still works.")
        case .calendar: L("Verilmezse: takvim modülü boş kalır.", "If skipped: the calendar module stays empty.")
        }
    }
    var hint: String? {
        switch self {
        case .screen: L("İzni verdikten sonra macOS Ada'yı yeniden başlatmanı isteyebilir.", "After granting, macOS may ask you to restart Ada.")
        case .accessibility: L("Açılan listede Ada'nın anahtarını aç.", "In the list that opens, switch Ada on.")
        default: nil
        }
    }
    /// Sistem penceresini tetikler.
    func request(_ done: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        switch self {
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary); done()
        case .screen:
            _ = CGRequestScreenCaptureAccess(); done()
        case .mic:
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { done() } }
        case .speech:
            SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async { done() } }
        case .calendar:
            Task { _ = try? await EKEventStore().requestFullAccessToEvents(); await MainActor.run { done() } }
        }
    }
}

struct SetupView: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    var onFinish: () -> Void
    @State private var step = 0
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Sırayla: karşılama, 4 temel izin, (açık özelliklere göre) isteğe bağlılar, özet.
    private var steps: [Step] {
        var s: [Step] = [.welcome, .perm(.accessibility), .perm(.screen), .perm(.mic), .perm(.speech)]
        if state.shows(.calendar) { s.append(.perm(.calendar)) }
        if state.shows(.music) || state.shows(.downloads) { s.append(.others) }
        s.append(.done); return s
    }
    enum Step: Equatable { case welcome, perm(Perm), others, done }

    var body: some View {
        let all = steps, cur = all[min(step, all.count - 1)]
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<all.count, id: \.self) { i in
                    Capsule().fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.25)).frame(height: 4)
                }
            }.padding(.horizontal, 28).padding(.top, 20)
            Group {
                switch cur {
                case .welcome: welcome
                case .perm(let p): permPage(p)
                case .others: others
                case .done: summary
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 36)
            HStack {
                if step > 0 { Button(L("Geri", "Back")) { step -= 1 } }
                Spacer()
                if cur == .done { Button(L("Bitir", "Finish")) { onFinish() }.keyboardShortcut(.defaultAction) }
                else {
                    if case .perm(let p) = cur, !p.granted { Button(L("Şimdilik atla", "Skip for now")) { step += 1 } }
                    Button(nextTitle(cur)) { step += 1 }.keyboardShortcut(.defaultAction)
                }
            }.padding(20)
        }
        .frame(minWidth: 560, minHeight: 440)
        .onReceive(timer) { _ in tick += 1 }   // canlı durum: izin verilince 1 sn içinde güncellenir
        .id("\(P.str("lang", "auto"))")
    }

    func nextTitle(_ c: Step) -> String {
        if case .perm(let p) = c { return p.granted ? L("Sonraki", "Next") : L("Devam", "Continue") }
        return c == .welcome ? L("Başlayalım", "Let's start") : L("Sonraki", "Next")
    }

    var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text(L("Ada'ya hoş geldin", "Welcome to Ada")).font(.system(size: 26, weight: .semibold))
            Text(L("Ada, çentiğinin altında duran küçük bir ada: pano, yapay zekâya hızlı soru, ekran görüntüsü ve daha fazlası. Birkaç izne ihtiyacı var; hepsini şimdi sırayla kuralım. Hiçbirini vermek zorunda değilsin; verilmeyen izin yalnızca ilgili özelliği kapalı tutar.",
                   "Ada is a small island under your notch: clipboard, quick AI questions, screenshots and more. It needs a few permissions; let's set them up one by one. None is mandatory; a skipped permission only keeps its feature off."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker(L("Dil", "Language"), selection: P.s("lang", "auto")) {
                Text(L("Sistem dili", "System language")).tag("auto"); Text("Türkçe").tag("tr"); Text("English").tag("en")
            }.pickerStyle(.segmented).frame(width: 300)
            Label(L("Tüm veri bu Mac'te kalır.", "All data stays on this Mac."), systemImage: "lock.shield").font(.callout).foregroundStyle(.secondary)
        }
    }

    func permPage(_ p: Perm) -> some View {
        _ = tick
        let ok = p.granted
        return VStack(spacing: 14) {
            Image(systemName: p.icon).font(.system(size: 40)).foregroundStyle(ok ? .green : Color.accentColor)
            Text(p.title).font(.system(size: 24, weight: .semibold))
            Text(p.why).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Label(ok ? L("Verildi", "Granted") : (p.denied ? L("Reddedildi", "Denied") : L("Bekliyor", "Waiting")),
                  systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange).font(.headline)
            if !ok {
                HStack {
                    if !p.denied { Button(L("İzin iste", "Request permission")) { p.request { tick += 1 } }.buttonStyle(.borderedProminent) }
                    Button(L("Sistem Ayarları'nı aç", "Open System Settings")) { NSWorkspace.shared.open(URL(string: p.pane)!) }
                }
                if p.denied { Text(L("Daha önce reddedilmiş: Sistem Ayarları'ndan Ada'yı elle aç.", "Previously denied: switch Ada on manually in System Settings.")).font(.caption).foregroundStyle(.secondary) }
                if let h = p.hint { Text(h).font(.caption).foregroundStyle(.secondary) }
                Text(p.offNote).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    var others: some View {
        VStack(spacing: 14) {
            Image(systemName: "checklist").font(.system(size: 40)).foregroundStyle(Color.accentColor)
            Text(L("Kullanırken sorulacaklar", "Asked when you use them")).font(.system(size: 24, weight: .semibold))
            VStack(alignment: .leading, spacing: 10) {
                if state.shows(.music) { Label(L("Müzik düğmeleri: macOS, ilk kez kullanınca Müzik/Spotify için Otomasyon izni sorar.", "Music buttons: macOS asks for Automation access to Music/Spotify on first use."), systemImage: "music.note") }
                if state.shows(.downloads) { Label(L("İndirilenler: ilk kez bakınca klasör izni sorulur.", "Downloads: a folder permission is asked on first look."), systemImage: "arrow.down.circle") }
            }.fixedSize(horizontal: false, vertical: true)
            Text(L("Şimdi bir şey yapman gerekmiyor. İstemezsen ilgili ikonu Ayarlar'dan kapat.", "Nothing to do now. If you don't want them, switch the icon off in Settings.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    var summary: some View {
        _ = tick
        let list = steps.compactMap { s -> Perm? in if case .perm(let p) = s { return p } else { return nil } }
        return VStack(spacing: 14) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(.green)
            Text(L("Hazır", "All set")).font(.system(size: 24, weight: .semibold))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(list, id: \.self) { p in
                    HStack {
                        Image(systemName: p.granted ? "checkmark.circle.fill" : "minus.circle.fill").foregroundStyle(p.granted ? .green : .orange)
                        Text(p.title); Spacer()
                        if !p.granted { Button(L("Aç", "Open")) { NSWorkspace.shared.open(URL(string: p.pane)!) }.controlSize(.small) }
                    }
                }
            }.frame(maxWidth: 360)
            Text(L("Fareyi çentiğin altındaki adanın üstüne getir. Bu sihirbazı Ayarlar › Genel'den yeniden açabilirsin.",
                   "Hover over the island under your notch. You can reopen this wizard from Settings › General.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(L("Ada'yı kullandığın için teşekkürler. — ", "Thanks for using Ada. — ") + AdaInfo.developer).font(.callout.weight(.medium))
        }
    }
}
