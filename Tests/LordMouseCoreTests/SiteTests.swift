import ApplicationServices
import Foundation
import Testing
@testable import LordMouseCore

/// Which website a window shows, in windows that only exist here: each element is a process that isn't there, which is enough to tell them apart.
struct SiteTests {
    final class Window {
        struct Thing { var role: String, name = "", value = "", url: String? = nil, kids: [Int] = [] }
        var things: [Int: Thing] = [:], asked = 0
        func element(_ i: Int) -> AXUIElement { AXUIElementCreateApplication(pid_t(900_000 + i)) }
        func thing(_ e: AXUIElement) -> Thing { things[Int(Screen.owner(of: e) ?? 0) - 900_000]! }
        func site(blocks: Bool) -> String? {
            asked = 0
            return Screen.site(in: element(0), blocks: blocks, node: { e in
                let t = self.thing(e); self.asked += 1
                var raw = [AnyObject?](repeating: nil, count: Screen.names.count)
                raw[0] = t.role as NSString; raw[2] = t.name as NSString; raw[4] = t.value as NSString; raw[10] = t.kids.map(self.element) as NSArray
                return Screen.Node(raw: raw)
            }, address: { e in self.thing(e).url.flatMap(URL.init) })
        }
    }
    /// The page or the address bar first, then the tabs. The last one is looked at first.
    private func browser(tabs: Int, page: Window.Thing, bar: String? = nil) -> Window {
        let w = Window()
        w.things[1] = page
        w.things[2] = .init(role: "AXTextField", name: "Address and search bar", value: bar ?? "")
        for i in 0..<tabs { w.things[10 + i] = .init(role: "AXRadioButton", name: "Tab \(i)") }
        w.things[0] = .init(role: "AXWindow", kids: [1, 2] + (0..<tabs).map { 10 + $0 })
        return w
    }

    @Test func aBlockedWebsiteIsFoundBehindManyTabs() {
        let page = Window.Thing(role: "AXWebArea", url: "https://online.bank.com/start")
        #expect(browser(tabs: 5, page: page).site(blocks: false) == "online.bank.com")
        let many = browser(tabs: 3000, page: page)
        #expect(many.site(blocks: true) == "online.bank.com")
        // While nothing is blocked it isn't worth the time.
        #expect(many.site(blocks: false) == nil && many.asked == 800)
        // A page that gives no address, but the bar does.
        #expect(browser(tabs: 3000, page: .init(role: "AXWebArea"), bar: "bank.com/login").site(blocks: true) == "bank.com")
        // There is an end to it.
        let endless = browser(tabs: 20_000, page: page)
        #expect(endless.site(blocks: true) == nil && endless.asked == 6000)
    }

    @Test func aPageWithoutAnAddressIsNotReadToItsEnd() {
        let w = browser(tabs: 5, page: .init(role: "AXWebArea", url: "about:blank", kids: Array(100_000..<109_000)))
        for i in 100_000..<109_000 { w.things[i] = .init(role: "AXStaticText", value: "word") }
        #expect(w.site(blocks: true) == nil && w.asked == 800)
        // Another page in it still says something, as before.
        w.things[108_990] = .init(role: "AXWebArea", url: "https://bank.com")
        #expect(w.site(blocks: true) == "bank.com" && w.site(blocks: false) == "bank.com")
        // An empty tab is neither here nor there.
        #expect(browser(tabs: 5, page: .init(role: "AXWebArea", url: "chrome://newtab/")).site(blocks: true) == nil)
    }
}
