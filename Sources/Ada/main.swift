import AppKit

// Hata ayıklama: `Ada --send active claude,music` | `Ada --send notify` | `Ada --send clear`
let args = CommandLine.arguments
if args.count >= 3, args[1] == "--send" {
    DistributedNotificationCenter.default().postNotificationName(
        .init("ada.debug.\(args[2])"), object: args.count > 3 ? args[3] : nil, userInfo: nil,
        deliverImmediately: true)
    exit(0)
}

if args.count == 3, args[1] == "--ocr" {
    FileHandle.standardOutput.write(ClipStore.recognizeInProc(path: args[2]).data(using: .utf8)!)
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
