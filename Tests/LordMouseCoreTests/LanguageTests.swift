import Testing
import Foundation
@testable import LordMouseCore

func c(_ label: String, _ role: String = "Button", value: String = "") -> Control { Control(role: role, label: label, value: value) }

@Test func splitsSteps() {
    #expect(Language.steps("open Notes then press New Note, then type milk and eggs") == ["open Notes", "press New Note", "type milk and eggs"])
    #expect(Language.steps("open Calculator and press 5") == ["open Calculator", "press 5"])
    #expect(Language.steps("search for salt and press") == ["search for salt and press"])
    #expect(Language.steps("Please scroll down.") == ["scroll down"])
    #expect(Language.steps("salt and pepper") == ["salt and pepper"])
}
@Test func instantCommands() {
    #expect(Language.instant("Scroll down.") == .scroll(.down))
    #expect(Language.instant("press command shift T") == .key("cmd+shift+t"))
    #expect(Language.instant("press escape") == .key("esc"))
    #expect(Language.instant("press 5") == nil)
    #expect(Language.instant("press enter") == .key("return"))
    #expect(Language.instant("type hello there") == .type(text: "hello there", field: nil))
    #expect(Language.instant("type 12 Main St into the address field") == .type(text: "12 Main St", field: "address"))
    #expect(Language.instant("set the subject to Trip plans") == .set(field: "subject", text: "Trip plans"))
    #expect(Language.instant("search for red shoes") == .search("red shoes"))
    #expect(Language.instant("open the Notes app") == .open("Notes"))
    #expect(Language.instant("make it bold") == nil)
}
@Test func exactNames() {
    let s = [c("Wi-Fi"), c("7"), c("Add"), c("Save", "Button"), c("File > Export as PDF…", "MenuItem")]
    #expect(Language.exact("open wifi", in: s)?.label == "Wi-Fi")
    #expect(Language.exact("press seven", in: s)?.label == "7")
    #expect(Language.exact("export as pdf", in: s)?.label == "File > Export as PDF…")
    #expect(Language.exact("click the save button", in: s)?.label == "Save")
    #expect(Language.exact("do something else", in: s) == nil)
    let m = [c("Format > Font > Bold", "MenuItem"), c("Edit > Undo", "MenuItem"), c("File > Open…", "MenuItem"), c("Pink")]
    #expect(Language.exact("make it bold", in: m)?.leaf == "Bold")
    #expect(Language.exact("undo that", in: m)?.leaf == "Undo")
    #expect(Language.exact("pick the pink one", in: m)?.leaf == "Pink")
    #expect(Language.exact("export this as a pdf", in: s)?.leaf == "Export as PDF…")
    #expect(Language.exact("open the email about the contract", in: m) == nil)
}
@Test func onlyTypesWhatWasSaid() {
    #expect(Language.wasSaid("instant film", in: "look for instant film"))
    #expect(!Language.wasSaid("my password is", in: "look for instant film"))
    #expect(!Language.wasSaid("", in: "anything"))
}
@Test func asksBeforeRiskyThings() {
    for l in ["Send", "Delete", "Move to Trash", "Pay now", "Buy Now", "File > Quit Mail", "Don’t Save", "Merge pull request", "Empty Trash…", "Place order"] { #expect(Risk.reason(c(l), request: "x") != nil, "\(l)") }
    for l in ["Bold", "Next week", "Wi-Fi", "Sender details", "Payments help"] { #expect(Risk.reason(c(l), request: "x") == nil, "\(l)") }
    #expect(Risk.reason(c("Bluetooth", "Switch", value: "1"), request: "turn it off") == "turn off")
    #expect(Risk.reason(c("Bluetooth", "Switch", value: "0"), request: "turn it on") == nil)
}
@Test func namesAreUnique() {
    #expect(Screen.unique([c("Delete"), c("Delete"), c("Edit")]).map(\.label) == ["Delete", "Delete #2", "Edit"])
}
@Test func findsAppsTheWayPeopleSayThem() {
    let a = ["google chrome": URL(fileURLWithPath: "/A/Google Chrome.app"), "whatsapp": URL(fileURLWithPath: "/A/WhatsApp.app"), "system settings": URL(fileURLWithPath: "/A/S.app")]
    #expect(Finder_.resolve("Chrome", apps: a) == .app(a["google chrome"]!))
    #expect(Finder_.resolve("whats app", apps: a) == .app(a["whatsapp"]!))
    #expect(Finder_.resolve("settings", apps: a) == .app(a["system settings"]!))
    #expect(Finder_.resolve("github.com", apps: a) == .web(URL(string: "https://github.com")!))
    #expect(Finder_.resolve("the wifi settings", apps: a) == nil)
}
@Test func shortlistKeepsTheRelevantOnes() {
    let many = (0..<300).map { c("Item \($0)") } + [c("Export invoice")]
    let s = Language.shortlist(many, for: "export the invoice", limit: 50)
    #expect(s.count == 50 && s.contains { $0.label == "Export invoice" })
}
