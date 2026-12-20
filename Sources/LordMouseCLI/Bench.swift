import Foundation
import LordMouseCore

struct BenchFile: Decodable { struct Item: Decodable { let screen, say: String; let want: [String] }; let screens: [String: [[String]]]; var menus: [String: [String]]?; let sets: [String: [Item]] }

/// Every attempt counts. An empty "want" means the right answer is to refuse.
func bench(_ path: String, sets: [String]) async {
    let file = try! JSONDecoder().decode(BenchFile.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    let engine = Engine()
    _ = try? await engine.pick("warm up please", from: [Control(role: "Button", label: "OK")])
    for name in sets.isEmpty ? file.sets.keys.sorted() : sets {
        var right = 0, can = 0, refused = 0, cannot = 0, wrong = 0, times: [Double] = []
        for t in file.sets[name]! {
            // A third part, "x y width height", is where it stands. Few need one.
            let controls = file.screens[t.screen]!.map { c in
                let n = c.count > 2 ? c[2].split(separator: " ").compactMap { Double($0) } : []
                return Control(role: c[0], label: c[1], frame: n.count == 4 ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : .zero)
            }
            let menus = (file.menus?[t.screen] ?? []).map { Control(role: "MenuItem", label: $0) }
            let start = Date()
            let got = try? await engine.pick(t.say, from: controls, menus: menus)
            times.append(Date().timeIntervalSince(start) * 1000)
            let asks = got.map { Language.asksFirst($0, for: t.say, in: controls, menus: menus) } ?? false
            let good = t.want.isEmpty ? got == nil : t.want.contains(got?.label ?? "")
            if t.want.isEmpty { cannot += 1; refused += good ? 1 : 0 } else { can += 1; right += good ? 1 : 0 }
            if good, asks { print("  asks  \(t.say)  ->  \(got?.label ?? "")") }
            if !good { if got != nil { wrong += 1 }; print("  miss  \(t.say)  ->  \(got?.label ?? "nothing here fits")\(asks ? " (asks first)" : "")") }
        }
        times.sort()
        print("\(name): \(right + refused)/\(can + cannot)  right control \(right)/\(can), correctly refused \(refused)/\(cannot), wrong control \(wrong), median \(Int(times[times.count / 2])) ms, p90 \(Int(times[times.count * 9 / 10])) ms")
    }
}
