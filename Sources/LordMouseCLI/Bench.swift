import Foundation
import LordMouseCore

struct BenchFile: Decodable { struct Item: Decodable { let screen, say: String; let want: [String] }; let screens: [String: [[String]]]; let sets: [String: [Item]] }

/// Every attempt counts. An empty "want" means the right answer is to refuse.
func bench(_ path: String, sets: [String]) async {
    let file = try! JSONDecoder().decode(BenchFile.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    let engine = Engine()
    _ = try? await engine.pick("warm up please", from: [Control(role: "Button", label: "OK")])
    for name in sets.isEmpty ? file.sets.keys.sorted() : sets {
        var right = 0, can = 0, refused = 0, cannot = 0, wrong = 0, times: [Double] = []
        for t in file.sets[name]! {
            let controls = file.screens[t.screen]!.map { Control(role: $0[0], label: $0[1]) }
            let start = Date()
            let got = try? await engine.pick(t.say, from: controls)
            times.append(Date().timeIntervalSince(start) * 1000)
            let good = t.want.isEmpty ? got == nil : t.want.contains(got?.label ?? "")
            if t.want.isEmpty { cannot += 1; refused += good ? 1 : 0 } else { can += 1; right += good ? 1 : 0 }
            if !good { if got != nil { wrong += 1 }; print("  miss  \(t.say)  ->  \(got?.label ?? "nothing here fits")") }
        }
        times.sort()
        print("\(name): \(right + refused)/\(can + cannot)  right control \(right)/\(can), correctly refused \(refused)/\(cannot), wrong control \(wrong), median \(Int(times[times.count / 2])) ms, p90 \(Int(times[times.count * 9 / 10])) ms")
    }
}
