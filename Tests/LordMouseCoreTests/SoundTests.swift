import CoreAudio
import AppKit
import ApplicationServices
import Testing
@testable import LordMouseCore

/// A Mac's volume that only exists in a test.
final class PretendMac: @unchecked Sendable {
    private let lock = NSLock()
    private var l: Int, o: Bool
    init(level: Int, off: Bool = false) { l = level; o = off }
    var level: Int { lock.withLock { l } }
    var off: Bool { lock.withLock { o } }
    var output: MacSound.Output { .init(level: { self.level }, set: { n in self.lock.withLock { self.l = n }; return true }, isOff: { self.off }, turn: { off in self.lock.withLock { self.o = off }; return true }) }
}
/// Media keys that go nowhere.
private final class Keys: @unchecked Sendable {
    private let lock = NSLock()
    private var k: [Int] = []
    var pressed: [Int] { lock.withLock { k } }
    func press(_ n: Int) -> Bool { lock.withLock { k.append(n) }; return true }
}
private let spotify = Media.Sound(pid: 99_991, app: "com.spotify.client", listens: false, id: 7)
private let call = Media.Sound(pid: 99_992, app: "us.zoom.xos", listens: true, id: 8)

@Suite(.serialized) struct SoundTests {
    @Test func theVolumeStaysBetweenNothingAndFull() async {
        for (from, change, to) in [(95, MacSound.Change.by(10), 100), (4, .by(-10), 0), (50, .to(30), 30), (50, .to(250), 100)] {
            let m = PretendMac(level: from)
            await MacSound.$pretend.withValue(m.output) { #expect(await MacSound.change(change, pid: -1, ok: { _ in true }).ok) }
            #expect(m.level == to)
        }
    }
    @Test func aNoChangesNothingAndLouderIsHeard() async {
        let m = PretendMac(level: 40, off: true)
        await MacSound.$pretend.withValue(m.output) {
            #expect(await !MacSound.change(.to(80), pid: -1, ok: { _ in false }).ok)
            #expect(m.level == 40 && m.off)
            _ = await MacSound.change(.by(-10), pid: -1, ok: { _ in true })
            #expect(m.level == 30 && m.off)
            _ = await MacSound.change(.by(10), pid: -1, ok: { _ in true })
            #expect(m.level == 40 && !m.off)
            _ = await MacSound.change(.on(nil), pid: -1, ok: { _ in true })
            #expect(m.off && MacSound.isOff)
        }
    }

    // MARK: words

    @Test func playTheSongIsTheOneThatIsPaused() {
        for s in ["Play the song", "play the song.", "please play the music", "Play the video now", "Played the song", "गाना चलाओ", "गाना बजाओ", "ગીત વગાડો", "Song को प्ले करो"] { #expect(Media.asked(s) == .play && Media.starts(s), "\(s)") }
        for s in ["play the next song", "play next song", "अगला गाना चलाओ", "આગલું ગીત", "ਅਗਲਾ ਗਾਣਾ"] { #expect(Media.asked(s) == .next, "\(s)") }
        for s in ["Song को बन करो", "સોંગ બંધ કરો", "ગીત બંધ કરો", "ਗਾਣਾ ਬੰਦ ਕਰੋ", "please pause the song now"] { #expect(Media.asked(s) == .pause, "\(s)") }
        for s in ["play", "play it", "play a song", "play song", "play this song", "play that video", "play songs", "play my music", "play the second song", "play the last song", "play the song Monsoon", "play the mute song", "play and pause the song", "ये गाना चलाओ", "तू मिल जाए"] { #expect(Media.asked(s) == nil, "\(s)") }
        for s in ["play", "play it", "back", "go back", "mute"] { #expect(Media.asked(s, alone: true) == nil, "\(s)") }
        for s in ["resume the song", "गाना चालू करो", "pause the song", "play the next song", "play a song"] { #expect(!Media.starts(s), "\(s)") }
        for s in ["ગીત ચાલુ કરો", "ਗਾਣਾ ਚਾਲੂ ਕਰੋ"] { #expect(Media.asked(s) == .play, "\(s)") }
    }
    @Test func mutingIsAboutTheSongOnlyWhenItSaysSo() {
        for s in ["mute the song", "Mute this video", "mute the music please", "गाना म्यूट करो", "ગીત મ્યૂટ કરો"] { #expect(Media.asked(s) == .mute, "\(s)") }
        #expect(Media.asked("unmute the song") == .unmute && Media.asked("गाना अनम्यूट करो") == .unmute)
        for s in ["mute", "mute me", "mute myself", "mute this chat", "mute Rowan", "mute the microphone", "mute all", "mute all participants"] { #expect(Media.asked(s) == nil, "\(s)") }
        for a in [Media.Ask.mute, .unmute] { #expect(Media.asked(a.words) == a) }
    }
    @Test func mutingInACallMayBeAboutTheMicrophone() {
        for s in ["mute the sound", "Mute my computer.", "turn the volume off", "mute everything"] { #expect(Media.namesTheSound(s), "\(s)") }
        for s in ["mute", "Unmute.", "toggle mute"] { #expect(!Media.namesTheSound(s), "\(s)") }
    }
    @Test func aCallIsAnotherAppThatListens() {
        #expect(Media.hears(call) && !Media.hears(spotify))
        #expect(!Media.hears(.init(pid: getpid(), app: "app.lordmouse.mac", listens: true)) && !Media.hears(.init(pid: 9999, app: "com.apple.CoreSpeech", listens: true)))
        Media.$pretendSounds.withValue([spotify]) { #expect(Media.othersListen == false) }
        Media.$pretendSounds.withValue([spotify, call]) { #expect(Media.othersListen == true && !Media.can(.mute)) }
    }

    // MARK: playing

    @Test func aPlayerThatIsPausedGoesOn() async {
        await Media.$pretend.withValue(false) {
            Player.$pretend.withValue([:]) { #expect(!Media.can(.play)) }
            Player.$pretend.withValue([.spotify: .stopped]) { #expect(!Media.can(.play)) }
            Player.$pretend.withValue([.spotify: .paused]) { #expect(Media.can(.play)) }
        }
        // The same words would start a second one.
        Media.$pretend.withValue(true) { Player.$pretend.withValue([.spotify: .paused]) { #expect(!Media.can(.play)) } }
    }
    @Test func playingIsOnlySaidWhenSomethingPlays() async {
        let k = Keys()
        await Media.$keys.withValue({ k.press($0) }) { await Media.$patience.withValue(0.1) {
            await Media.$pretend.withValue(false) { await Player.$pretend.withValue([.music: .paused]) {
                guard case .nothingChanged = await Media.act(.play) else { Issue.record("it said it plays"); return }
            } }
            await Media.$pretend.withValue(false) { await Player.$pretend.withValue([:]) { #expect(await !Media.act(.play).ok) } }
        } }
        // The player was told itself: the media key might be about another app.
        #expect(k.pressed.isEmpty)
    }

    // MARK: the AI

    @Test func aClaimThatItPlaysIsChecked() async {
        #expect(Media.wanted("play my workout playlist song") == .play && Media.wanted("pause the video in Chrome") == .pause)
        for s in ["play chess", "continue the form", "don't play the song", "play and pause the song"] { #expect(Media.wanted(s) == nil, "\(s)") }
        await Media.$patience.withValue(0.1) {
            await Media.$pretend.withValue(false) { #expect(await Media.against("play the song Monsoon", acted: true) != nil) }
            await Media.$pretend.withValue(true) {
                #expect(await Media.against("play the song Monsoon", acted: false) == nil)
                #expect(await Media.against("pause the song", acted: false) != nil)
                #expect(await Media.against("pause the song", acted: true) == nil)
            }
        }
    }
    @Test func itIsToldWhatPlaysOnlyWhenThatMatters() {
        #expect(Media.concerns("pause the song") && Media.concerns("make it louder") && Media.concerns("गाना रोको") && !Media.concerns("reply to Sam") && !Media.concerns(""))
        Media.$pretendSounds.withValue([]) { #expect(Media.told()?.contains("No app is making sound") == true) }
    }
    @Test func whatTheToolMeans() {
        #expect(Agent.sounding("mute", level: nil, app: "everything") == .mac(.on(false)) && Agent.sounding("mute", level: nil, app: " ") == .player(.mute))
        #expect(Agent.sounding("unmute", level: nil, app: "Spotify") == .app(mute: false, "Spotify") && Agent.sounding("volume", level: nil, app: nil) == nil)
        #expect(Agent.sounding("volume", level: 30, app: nil) == .mac(.to(30)) && Agent.sounding("previous", level: nil, app: nil) == .player(.previous) && Agent.sounding("rewind", level: nil, app: nil) == nil)
    }
    @Test func theToolChangesTheVolumeAndInGuideModeNothing() async {
        let a = Agent(Cloud(.init(provider: .onDevice, model: ""))), m = PretendMac(level: 40)
        await MacSound.$pretend.withValue(m.output) {
            #expect(await a.perform(.init(id: "1", name: "media", input: ["do": "louder"]), pid: -1).outcome?.ok == true)
            #expect(m.level == 50)
            #expect(await a.perform(.init(id: "1", name: "media", input: ["do": "volume"]), pid: -1).error)
            a.dryRun = true
            #expect(await a.perform(.init(id: "1", name: "media", input: ["do": "mute", "app": "everything"]), pid: -1).outcome == nil)
            #expect(m.level == 50 && !m.off)
        }
        a.dryRun = false
        await Media.$pretendSounds.withValue([]) { await Player.$pretend.withValue([:]) { #expect(await a.perform(.init(id: "1", name: "media", input: ["do": "next"]), pid: -1).error) } }
    }

    // MARK: one app

    @Test func onlyTheAppThatIsMeantIsSilenced() {
        let apps = ["Google Chrome", "Microsoft Teams", "Spotify"]
        #expect(AppMute.meant(apps, "Chrome") == [0] && AppMute.meant(apps, "Spotify") == [2] && AppMute.meant(apps, "Zoom") == nil && AppMute.meant(apps, nil) == [0, 1, 2])
        #expect(AppMute.meant([], nil) == nil && AppMute.meant(apps, " ") == nil)
    }
    @Test func silenceIsNotSound() {
        for (level, sound) in [(Float32(0), false), (0.2, true), (-0.2, true)] {
            var s = [Float32](repeating: 0, count: 64); s[40] = level
            s.withUnsafeMutableBytes { raw in
                var l = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                #expect(AppMute.isSound(&l) == sound)
            }
        }
    }

    @Test func aMutedAppIsHeardAgain() async {
        guard #available(macOS 14.2, *) else { return }
        final class Seen: @unchecked Sendable { let lock = NSLock(); var ids: [UInt32] = [], back = 0 }
        let seen = Seen(), before = AppMute.really
        AppMute.really = { ids in seen.lock.withLock { seen.ids += ids }; return .init(back: { seen.lock.withLock { seen.back += 1 } }, arrives: true) }
        defer { AppMute.end(); AppMute.really = before }
        // Its own number stands for an app that is open.
        let me = Media.Sound(pid: getppid(), app: "com.example.player", listens: false, id: 42)
        await Media.$pretendSounds.withValue([me, call]) {
            #expect(!Media.can(.mute))
            #expect(await AppMute.mute("Zoom", pid: -1).ok == false)
            #expect(seen.ids.isEmpty)
        }
        await Media.$pretendSounds.withValue([me]) {
            #expect(Media.can(.mute))
            let r = await Media.act(.mute, pid: -1)
            #expect(r.ok && seen.ids == [42] && AppMute.names == ["player"] && Media.can(.unmute), "\(r)")
            #expect(Media.told()?.contains("has muted player") == true)
            #expect(await Media.act(.unmute).ok)
        }
        #expect(seen.back == 1 && AppMute.names.isEmpty && !Media.can(.unmute))
        // Only silence came: it says what to do if the app is still heard.
        AppMute.really = { _ in .init(back: {}, arrives: false) }
        await Media.$pretendSounds.withValue([me]) { let r = await AppMute.mute(pid: -1); #expect(r.ok && r.message.contains("If you still hear it")) }
        AppMute.unmute()
        // macOS said no: it doesn't claim that anything was muted.
        AppMute.really = { _ in nil }
        await Media.$pretendSounds.withValue([me]) { #expect(await !AppMute.mute(pid: -1).ok) }
        #expect(AppMute.names.isEmpty)
    }

    // MARK: tabs

    @Test func aTabIsPickedFromTheStrip() {
        let five = ["Inbox", "Google", "Google Docs", "News", "Sam's notes"]
        #expect(TabStrip.pick(.at(12), names: five, on: 0, was: nil) == TabStrip.Pick.none(of: 5) && TabStrip.pick(.at(5), names: five, on: 0, was: nil) == .tab(4))
        #expect(TabStrip.pick(.last, names: five, on: 0, was: nil) == .tab(4) && TabStrip.pick(.last, names: [], on: nil, was: nil) == nil)
        #expect(TabStrip.pick(.recent, names: five, on: 0, was: "Google Docs - Google Chrome") == .tab(2) && TabStrip.pick(.recent, names: five, on: 0, was: "News - Google Chrome") == .tab(3))
        // Not known, closed since, or two that look alike.
        #expect(TabStrip.pick(.recent, names: five, on: 0, was: nil) == nil && TabStrip.pick(.recent, names: five, on: 0, was: "Weather - Google Chrome") == nil)
        #expect(TabStrip.pick(.recent, names: ["News", "News", "Inbox"], on: 2, was: "News") == nil && TabStrip.pick(.next, names: five, on: 0, was: nil) == nil)
    }
    @Test func eachWindowRemembersItsOwn() {
        let a = AXUIElementCreateApplication(99_991), b = AXUIElementCreateApplication(99_992)
        TabStrip.leaves(a, "One"); TabStrip.leaves(b, "Two"); TabStrip.leaves(a, "Three")
        #expect(TabStrip.was(a) == "Three" && TabStrip.was(b) == "Two" && TabStrip.was(AXUIElementCreateApplication(99_993)) == nil)
    }
}

/// Plain commands inside a longer request.
@Suite(.serialized) struct StepsTests {
    private final class Log: @unchecked Sendable { var did: [(String, pid_t)] = [] }
    private func engine(_ log: Log, _ answer: @escaping (Quick) -> Outcome? = { _ in .worked("Done") }) -> Engine {
        let e = Engine()
        e.confirm = { _ in false }
        e.quick = { q, said, pid in guard let o = answer(q) else { return nil }; log.did.append((said, pid)); return (o, pid) }
        return e
    }
    @Test func everyStepIsDoneWithoutAnAI() async {
        for s in ["Next tab and scroll down", "volume to 40, then minimize", "scroll down a lot and then next tab"] {
            let log = Log(), e = engine(log)
            #expect(await e.handlesAlone(s, pid: -1), "\(s)")
            let r = await e.run(s, pid: -1)
            #expect(r.steps.count == 2 && r.steps.allSatisfy { $0.outcome.ok } && log.did.count == 2, "\(s) \(r.steps.map(\.outcome))")
        }
    }
    @Test func aStepThatFailsEndsIt() async {
        let log = Log(), e = engine(log) { q in if case .level = q.act { .failed("No") } else { .worked("Done") } }
        #expect(await e.run("volume to 40, then next tab", pid: -1).steps.count == 1)
    }
    @Test func guideModeAndTheOrdinaryWayDoNoneOfIt() {
        let log = Log(), e = engine(log)
        #expect(e.quickly("next tab", -1, [], of: 2) != nil)
        // The app has tried the person's own single command already. Another AI's comes here first.
        #expect(e.quickly("next tab", -1, [], of: 1) == nil)
        e.fromPerson = false
        #expect(e.quickly("next tab", -1, [], of: 1) != nil && e.quickly("right click", -1, [], of: 2) == nil)
        e.fromPerson = true
        for s in ["hold shift", "press Send", "write a poem"] { #expect(e.quickly(s, -1, [], of: 2) == nil, "\(s)") }
        // A button called that comes first.
        #expect(!Quick.mayBeAButton("minimize") || e.quickly("minimize", -1, [Control(role: "Button", label: "Minimize", frame: CGRect(x: 1, y: 1, width: 9, height: 9))], of: 2) == nil)
        e.dryRun = true
        #expect(e.quickly("next tab", -1, [], of: 2) == nil)
        #expect(log.did.isEmpty)
    }
}
