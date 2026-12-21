import Foundation
import Darwin

/// Sistem geneli işlemci ve bellek yüzdesi (host_statistics; çok hafif).
@MainActor
final class SysStats: ObservableObject {
    @Published var cpu = 0
    @Published var mem = 0
    @Published var usedGB = 0.0
    var totalGB: Double { Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 }
    private var prev: (UInt32, UInt32, UInt32, UInt32)?

    func sample() {
        var info = host_cpu_load_info()
        var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) }
        }
        if r == KERN_SUCCESS {
            let c = info.cpu_ticks
            let cur = (c.0, c.1, c.2, c.3)   // user, system, idle, nice
            if let p = prev {
                let u = Double(cur.0 &- p.0) + Double(cur.1 &- p.1) + Double(cur.3 &- p.3)
                let t = u + Double(cur.2 &- p.2)
                if t > 0 { cpu = Int((u / t * 100).rounded()) }
            }
            prev = cur
        }
        var vm = vm_statistics64()
        var m = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r2 = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(m)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &m) }
        }
        if r2 == KERN_SUCCESS {
            let used = (UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * UInt64(vm_kernel_page_size)
            usedGB = Double(used) / 1_073_741_824
            mem = Int((Double(used) / Double(ProcessInfo.processInfo.physicalMemory) * 100).rounded())
        }
    }
}
