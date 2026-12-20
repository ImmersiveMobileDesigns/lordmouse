import Carbon.HIToolbox
import Foundation
import Testing
@testable import LordMouseCore

/// One of the keyboards that come with macOS. Reading it changes nothing.
@MainActor private func source(_ id: String) -> TISInputSource? {
    (TISCreateInputSourceList([kTISPropertyInputSourceID: "com.apple.keylayout." + id] as [CFString: Any] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first
}

@MainActor struct KeyLayoutTests {
    @Test func shortcutsAreFoundWhereThePersonHasThem() throws {
        // Where a, q, z, y, w and m are.
        for (id, places) in [("US", [0, 12, 6, 16, 13, 46]), ("German", [0, 12, 16, 6, 13, 46]), ("French", [12, 0, 13, 16, 6, 41]), ("Russian", [0, 12, 6, 16, 13, 46]), ("Greek", [0, 12, 6, 16, 13, 46]), ("DVORAK-QWERTYCMD", [0, 12, 6, 16, 13, 46]),
                             ("Dvorak", [0, 7, 44, 17, 43, 46])] {
            let l = KeyLayout(try #require(source(id)))
            for (c, k) in zip(["a", "q", "z", "y", "w", "m"], places) { let got = l.key(c, command: true); #expect(got?.code == CGKeyCode(k) && got?.shift == false, "\(id) \(c): \(String(describing: got))") }
            // Every letter and number has a key of its own, and keys with a name stay where they are.
            let all = Set("abcdefghijklmnopqrstuvwxyz0123456789".compactMap { Hands.code(String($0), command: true, on: l)?.code })
            #expect(all.count == 36, "\(id)")
            #expect(Hands.code("return", command: true, on: l)?.code == 36 && Hands.code("f5", command: false, on: l)?.code == 96)
        }
    }
    @Test func withoutCommandDvorakTypesItsOwn() throws {
        let l = KeyLayout(try #require(source("DVORAK-QWERTYCMD")))
        #expect(l.key("s", command: false)?.code == 41 && l.key("s", command: true)?.code == 1)
    }
    @Test func numbersAndSignsAreFoundToo() throws {
        let french = KeyLayout(try #require(source("French"))), german = KeyLayout(try #require(source("German"))), us = KeyLayout(try #require(source("US")))
        // A French keyboard types 1 with ⇧, but its shortcut is the key alone. A full stop does need it.
        #expect(french.key("1", command: true).map { $0.code == 18 && !$0.shift } == true && french.key(".", command: true).map { $0.code == 43 && $0.shift } == true)
        #expect(german.key("=", command: true)?.code == 30 && german.key("-", command: true)?.code == 44 && german.key("/", command: true).map { $0.code == 26 && $0.shift } == true)
        #expect(us.key("=", command: true)?.code == 24 && us.key("]", command: true)?.code == 30 && us.key("`", command: true)?.code == 50 && german.key("`", command: true)?.code == 50)
        // There, the American ] is +, which would zoom in.
        #expect(Hands.code("]", command: true, on: german) == nil)
    }
    @Test func onlyKeysWithRulesArePressed() throws {
        // й is on the key that quits, so it mustn't come through under another name.
        let l = KeyLayout(try #require(source("Russian")))
        #expect(Hands.code("й", command: true, on: l) == nil && Hands.code("ü", command: true, on: l) == nil)
        for (k, code) in Hands.codes { #expect(Hands.code(k, command: true, on: nil)?.code == code) }
    }
    @Test func thePersonsOwnKeyboardIsKnown() async {
        #expect(KeyLayout.current?.key("a", command: true) != nil)
        let there = await Task.detached { KeyLayout.current != nil }.value
        #expect(there && Hands.has("cmd+a") && !Hands.has("cmd+banana") && !Hands.has("fn+a"))
    }

    // MARK: choosing LordMouse's own keys

    @Test func aShortcutNeverTakesKeysPeopleWorkWith() throws {
        typealias C = KeyClash
        let busy: [(Int, Int)] = [(C.command, kVK_ANSI_C), (C.command, kVK_ANSI_V), (C.command | C.shift, kVK_ANSI_Z), (C.control, kVK_ANSI_A), (C.option, kVK_ANSI_E), (C.command, kVK_Return), (C.option, kVK_LeftArrow)]
        for (m, k) in busy { #expect(C.isBusy(.init(key: k, mods: m), function: false), "\(m) \(k)") }
        let free: [(Int, Int)] = [(C.control, kVK_Space), (C.option, kVK_Space), (C.control | C.option, kVK_Space), (C.control | C.shift, kVK_ANSI_K), (C.command | C.option, kVK_ANSI_J), (C.control | C.option | C.shift, kVK_ANSI_Q)]
        for (m, k) in free { #expect(!C.isBusy(.init(key: k, mods: m), function: false) && !C.isTaken(.init(key: k, mods: m)), "\(m) \(k)") }
        #expect(!C.isBusy(.init(key: kVK_F9, mods: 0), function: true) && !C.isBusy(.init(key: kVK_F5, mods: C.command), function: true))
        for k in [kVK_Tab, kVK_Delete, kVK_Escape] { #expect(C.isTaken(.init(key: k, mods: C.control | C.option))) }
        let german = try #require(source("German"))
        #expect(KeyLayout.option(kVK_ANSI_E, shift: false, on: german) == "€" && KeyLayout.option(kVK_ANSI_L, shift: false, on: german) == "@" && KeyLayout.option(kVK_Space, shift: false, on: german) == nil)
        #expect(KeyLayout.option(kVK_F9, shift: false, on: german) == nil && KeyLayout.option(kVK_LeftArrow, shift: true, on: german) == nil)
    }
}
