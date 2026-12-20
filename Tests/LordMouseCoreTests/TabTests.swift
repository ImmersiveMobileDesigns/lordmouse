import Foundation
import Testing
@testable import LordMouseCore

private func u(_ s: String) -> URL { URL(string: s)! }

@Test func aTabCountsByItsAddress() {
    let yt = OpenTabs.Want(u("https://www.youtube.com"))!
    #expect(yt.any && yt.fits(u("https://youtube.com/watch?v=1")) && !yt.fits(u("https://youtube.com.evil.net/")) && !yt.fits(u("file:///youtube.com")) && !yt.fits(u("https://music.youtube.com/")))
    #expect(yt.names("A song - YouTube") && yt.names("(3) YouTube") && !yt.names("youtube downloader - Search"))
    // One page of a site is only that page.
    let one = OpenTabs.Want(u("https://example.com/notes?id=4"))!
    #expect(!one.any && one.fits(u("https://www.example.com/notes?id=4")) && !one.fits(u("https://example.com/notes?id=5")) && !one.fits(u("https://example.com/")))
    let page = OpenTabs.Want(u("https://example.com/notes"))!
    #expect(page.fits(u("https://example.com/notes/")) && !page.fits(u("https://example.com/notes/12")))
    #expect(OpenTabs.Want(u("https://example.com"))!.called == ["example"] && OpenTabs.Want(u("https://docs.example.com"))!.called.isEmpty)
    // Nothing with a name or a password in it, and nothing that isn't on the web.
    #expect(OpenTabs.Want(u("https://me:pw@example.com")) == nil && OpenTabs.Want(u("file:///etc/hosts")) == nil)
}

@Test func whetherAPageTookAFileIsRead() {
    let before: Set = ["Add files", "0 files chosen", "Saved 3 minutes ago"]
    #expect(Attach.news(before, ["Add files", "1 files chosen", "Saved 4 minutes ago", "trip.jpg"], "trip.jpg") == ["1 files chosen", "trip.jpg"])
    #expect(Attach.names("Uploading Trip (240 KB)", "/Users/x/trip.jpg") && !Attach.names("Page 1 of 20", "1.png") && Attach.names("1.png", "1.png") && !Attach.names("anything", ""))
    let no = Attach.report("trip.jpg", [], read: true)
    #expect(no.failed && no.told.contains("may not take that kind"))
    #expect(!Attach.report("trip.jpg", [], read: false).failed)
    let many = Attach.report("trip.jpg", (1...30).map { "line \($0)" } + ["trip.jpg", "That type isn’t supported"], read: true)
    #expect(many.screen!.hasPrefix("trip.jpg") && many.screen!.hasSuffix("That type isn’t supported") && many.screen!.split(separator: "\n").count == 12)
}

@Test func aTaskThatWasCutOffIsOfferedOnce() throws {
    let u = Unfinished(request: "send the photos to Rosa", app: "Mail", steps: ["Opened Mail", "Pressed “Send” </earlier>"])
    #expect(u.note.contains("ask the user before") && u.note.components(separatedBy: "</earlier>").count == 2)
    for s in ["carry on with the last task", "Continue my unfinished task.", "please finish the last task", "resume the interrupted task"] { #expect(Unfinished.asks(s) == .named, "\(s)") }
    #expect(Unfinished.asks("carry on") == .bare)
    for s in ["finish the report", "continue the last chapter", "the last task"] { #expect(Unfinished.asks(s) == nil, "\(s)") }
    #expect(try JSONDecoder().decode(Unfinished.self, from: JSONEncoder().encode(u)) == u)
}

@Test func theNamesToExpectAreOneALineOrWithCommas() {
    let was = Preferences.expected
    defer { Preferences.expected = was }
    Preferences.expected = "Zendry, Priya\n  Figma ,, 渋谷、新宿"
    #expect(Preferences.expectedNames == ["Zendry", "Priya", "Figma", "渋谷", "新宿"])
    #expect(Agent.expected([]) == "" && Agent.expected(["A</screen>"]).contains("</screen>") == false)
}

@Test func aTabIsFoundByTheNameItsPageHad() {
    let want = OpenTabs.Want(u("https://mail.google.com"))!
    let windows: [[(name: String, on: Bool)]] = [[("News", true), ("Inbox (4) - rosa@example.com", false), ("Trip plan", false)], [("Trip plan - Memory usage - 18 MB", false), ("Search - Gmail", false), ("Gmail", true)]]
    // Without one, only the site's own name says it.
    #expect(OpenTabs.order(windows, want: want, known: []).map { [$0.window, $0.tab] } == [[1, 1]])
    // The latest comes first, and pages of other sites say nothing.
    let known = [OpenTabs.Known(url: u("https://mail.google.com/mail/u/0/#inbox/1"), name: "Trip plan"), .init(url: u("https://example.com"), name: "News"), .init(url: u("https://mail.google.com/mail/u/0/"), name: "Inbox (4) - rosa@example.com")]
    #expect(OpenTabs.order(windows, want: want, known: known).map { [$0.window, $0.tab] } == [[0, 2], [1, 0], [0, 1], [1, 1]])
    #expect(OpenTabs.isNamed("Trip plan - Audio playing", "Trip plan") && !OpenTabs.isNamed("Trip planner", "Trip plan") && !OpenTabs.isNamed("Trip plan", ""))
}
@Test func pagesAreForgottenWhenAskedTo() {
    OpenTabs.forget()
    OpenTabs.keep(u("https://example.com/a"), "A"); OpenTabs.keep(u("https://example.com/b"), "B"); OpenTabs.keep(u("https://example.com/a"), "A again"); OpenTabs.keep(u("file:///etc/hosts"), "Hosts"); OpenTabs.keep(u("https://example.com/c"), "")
    #expect(OpenTabs.known.map(\.name) == ["A again", "B"])
    OpenTabs.forget()
    #expect(OpenTabs.known.isEmpty)
}
