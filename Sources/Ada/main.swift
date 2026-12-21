import AppKit

// Hata ayıklama: `Ada --send active claude,music` | `Ada --send notify` | `Ada --send clear`
let args = CommandLine.arguments
if args.count >= 3, args[1] == "--send" {
    DistributedNotificationCenter.default().postNotificationName(
        .init("ada.debug.\(args[2])"), object: args.count > 3 ? args[3] : nil, userInfo: nil,
        deliverImmediately: true)
    exit(0)
}

if args.count >= 3, args[1] == "--magic" { MagicWorker.main(Array(args.dropFirst(2))) }

if args.count == 3, args[1] == "--ocr" {
    FileHandle.standardOutput.write(ClipStore.recognizeInProc(path: args[2]).data(using: .utf8)!)
    exit(0)
}

// Araçtan bağımsız bildirim: `Ada notify --tool X --event done|waiting|info|start --message "…"`
if args.count >= 2, args[1] == "notify" { BridgeClient.notify(Array(args.dropFirst(2))); exit(0) }
if args.count >= 3, args[1] == "hook", args[2] == "claude" { BridgeClient.hookClaude(); exit(0) }
if args.count >= 2, args[1] == "--install-hooks" {
    let i = args.firstIndex(of: "--settings").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    print(HookInstaller.install(path: i, remove: args.contains("--remove"))); exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
