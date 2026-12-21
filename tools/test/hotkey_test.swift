import Foundation
var d = DoubleOption(); var fails = 0
func chk(_ n: String, _ got: Bool, _ want: Bool) { if got != want { fails += 1; print("FAIL", n, got) } else { print("ok", n) } }
func tap(_ t: Double, hold: Double = 0.08) -> Bool { _ = d.feed(.flags(option: true, other: false), at: t); return d.feed(.flags(option: false, other: false), at: t + hold) }
d.reset(); _ = tap(0); chk("çift", tap(0.2), true)
d.reset(); _ = tap(0); chk("yavaş çift (0.5)", tap(0.7), false)
d.reset(); _ = tap(0); _ = d.feed(.key, at: 0.15); chk("arada tuş", tap(0.2), false)
d.reset(); _ = d.feed(.flags(option: true, other: false), at: 0); chk("uzun basış", d.feed(.flags(option: false, other: false), at: 0.6), false)
d.reset(); _ = tap(0); chk("üçlü sonra ikinci çift", tap(0.2), true); chk("3. tek", tap(0.4), false)
d.reset(); _ = tap(0); _ = d.feed(.flags(option: true, other: false), at: 0.2); _ = d.feed(.flags(option: true, other: true), at: 0.22); chk("option+cmd", d.feed(.flags(option: false, other: false), at: 0.25), false)
d.reset(); _ = tap(0); _ = d.feed(.flags(option: true, other: false), at: 0.2); _ = d.feed(.click, at: 0.22); chk("option+tık", d.feed(.flags(option: false, other: false), at: 0.26), false)
d.reset(); chk("tek", tap(0), false)
d.reset(); _ = d.feed(.flags(option: false, other: true), at: 0); _ = tap(0.1); chk("cmd sonra opt çift", tap(0.3), true)
exit(fails == 0 ? 0 : 1)
