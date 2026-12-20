import AVFoundation
import Foundation
import Testing
@testable import LordMouseCore

private func tone(_ seconds: Double, rate: Double = 48_000, _ loud: Float = 0.2) -> AVAudioPCMBuffer {
    let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, frameCapacity: AVAudioFrameCount(seconds * rate))!
    b.frameLength = b.frameCapacity
    for i in 0..<Int(b.frameLength) { b.floatChannelData![0][i] = loud * Float(sin(Double(i) / rate * 440 * 2 * .pi)) }
    return b
}
private let said = Voice.Sound([tone(0.1)])!
private let openAI = OwnKey.services[0], groq = OwnKey.services[1]

@Suite(.serialized) struct OwnKeyTests {
    /// What the service answers, asked over a real connection on this Mac.
    private func ask(_ status: String, _ answer: String, _ s: OwnKey.Service = openAI, key: String = UUID().uuidString, left: Double? = nil, more: String = "", _ called: @escaping @Sendable () -> Void = {}) async throws -> (OwnKey.Heard, [Live.Spent]) {
        final class Bill: @unchecked Sendable { var all: [Live.Spent] = [] }
        let bill = Bill()
        let (stop, port) = try Live.pretendAnswer("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\n\(more)Content-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n\(answer)", called)
        defer { stop() }
        let h = await OwnKey.hear(said, s, key: key, left: left, language: "en", url: "http://127.0.0.1:\(port)/v1/audio/transcriptions", count: { bill.all.append($0) }, wanted: { true })
        return (h, bill.all)
    }

    @Test func itIsOffUntilItIsChosenAndOnlyTheTwoServicesCount() {
        #expect(OwnKey.chosen("") == nil && OwnKey.chosen("claude") == nil && OwnKey.chosen("nonsense") == nil)
        #expect(OwnKey.chosen("openAI") == openAI && OwnKey.chosen("groq") == groq)
        #expect(openAI.url == "https://api.openai.com/v1/audio/transcriptions" && groq.url == "https://api.groq.com/openai/v1/audio/transcriptions")
        // An address of their own for that AI keeps its key where it was meant to go.
        for (address, own) in [("https://api.openai.com/v1", false), ("https://api.openai.com/v1/", false), ("", false), (" ", false), ("https://gateway.example/v1", true)] { #expect(OwnKey.ownAddress(openAI, address) == own, "\(address)") }
    }

    @Test func itSendsWhatEachServiceAsksFor() {
        func sent(_ s: OwnKey.Service, _ language: String?) -> (URLRequest, String) { let r = OwnKey.request(s, url: s.url, key: "a-key", sound: said.wav, language: language); return (r, String(decoding: r.httpBody!, as: UTF8.self)) }
        let (r, one) = sent(openAI, "de")
        #expect(r.httpMethod == "POST" && r.value(forHTTPHeaderField: "Authorization") == "Bearer a-key" && r.url!.absoluteString.hasPrefix("https://api.openai.com/"))
        for part in ["name=\"model\"\r\n\r\ngpt-transcribe\r\n", "name=\"languages[]\"\r\n\r\nde\r\n", "name=\"response_format\"\r\n\r\njson\r\n", "filename=\"said.wav\"", "RIFF", "WAVEfmt"] { #expect(one.contains(part), "\(part)") }
        let (_, two) = sent(groq, "de")
        for part in ["whisper-large-v3-turbo", "name=\"language\"\r\n\r\nde\r\n", "verbose_json"] { #expect(two.contains(part), "\(part)") }
        // Never the names it expects, and no language when none is known.
        for t in [one, two] { #expect(!t.contains("prompt") && !t.contains("keywords")) }
        for s in OwnKey.services { #expect(!sent(s, nil).1.contains("name=\"language")) }
        // The edge that parts are divided by is the one in the header.
        #expect(one.hasPrefix("--" + r.value(forHTTPHeaderField: "Content-Type")!.components(separatedBy: "boundary=")[1]))
    }

    @Test func theSoundIsAPlainWavFile() {
        // Two microphones, one after the other.
        let s = Voice.Sound([tone(0.5), tone(0.5, rate: 44_100)])!
        #expect(abs(s.seconds - 1) < 0.02 && s.wav.count == 44 + Int((s.seconds * 32_000).rounded()) && s.wav.prefix(4) == Data("RIFF".utf8))
        #expect(s.wav.dropFirst(44).contains { $0 != 0 } && Voice.Sound([]) == nil)
        var h = Held(most: 1); h.add(tone(0.6)); #expect(!h.lost); h.add(tone(0.6)); #expect(h.lost)
    }

    @Test func itsWordsCountAndAreCharged() async throws {
        OwnKey.forget()
        let (h, bill) = try await ask("200 OK", #"{"text":" Open Notes. ","languages":[{"code":"en"}],"usage":{"type":"tokens","total_tokens":59}}"#)
        #expect(h == .init(words: "Open Notes.") && bill.count == 1 && bill[0].tokens == 59 && abs(bill[0].dollars - 0.1 / 3600 * 0.27) < 1e-6)
        // Groq charges for ten seconds at the least.
        let (g, dear) = try await ask("200 OK", #"{"text":"Öffne die Notizen.","segments":[{"no_speech_prob":0.1},{"no_speech_prob":0.9}]}"#, groq)
        #expect(g.words == "Öffne die Notizen." && abs(dear[0].dollars - 10.0 / 3600 * 0.04) < 1e-9)
        #expect(try await ask("200 OK", #"{"text":"Open Notes.","segments":[{"no_speech_prob":0.9},{"no_speech_prob":0.7}]}"#, groq).0 == .init())
    }

    @Test func aYesAStopAndWhatIsMadeUpAreForThisMac() {
        for t in ["Yes.", "Yes. Yes.", "Yeah", "Okay.", "Go ahead", "LordMouse, yes.", "Yes, the first one.", "Please do", "Absolutely.", "Stop.", "Stock.", "Thank you.", "Thanks for watching!", "you", "Beep.", "[BLANK_AUDIO]", "(keyboard clicking)", "♪ ♪", "", " . ", "aaaaaaa", "the cat the cat the cat the cat"] { #expect(OwnKey.counts(t) == nil, "\(t)") }
        for t in ["Open Notes.", "Press Send", "Which folder is this in?", "Write thank you to Ana", "Öffne die Notizen", "メモを開いて", "Open the stock list."] { #expect(OwnKey.counts(t) == t, "\(t)") }
        #expect(OwnKey.counts("Open  Notes [music]") == "Open Notes")
    }

    @Test(arguments: [("401 Unauthorized", OwnKey.Fail.key), ("403 Forbidden", .key), ("402 Payment Required", .limit), ("429 Too Many Requests", .limit), ("500 Oh", .answer)])
    func whenItDoesntWorkThisMacListensAndSaysWhy(_ status: String, _ why: OwnKey.Fail) async throws {
        OwnKey.forget()
        let (h, bill) = try await ask(status, "{}")
        #expect(h == .init(tell: why.said("OpenAI")) && bill.isEmpty)
    }

    @Test func afterAFailureItRestsUntilTheKeyChanges() async throws {
        final class Count: @unchecked Sendable { var n = 0 }
        OwnKey.forget()
        let calls = Count()
        #expect(try await ask("401 Unauthorized", "{}", key: "old") { calls.n += 1 }.0.tell != nil && calls.n == 1)
        #expect(try await ask("200 OK", #"{"text":"Open Notes"}"#, key: "old") { calls.n += 1 }.0 == .init() && calls.n == 1)
        #expect(try await ask("200 OK", #"{"text":"Open Notes"}"#, key: "new") { calls.n += 1 }.0.words == "Open Notes" && calls.n == 2)
        // Nonsense for an answer is a failure too.
        #expect(try await ask("200 OK", "not json").0.tell == OwnKey.Fail.answer.said("OpenAI"))
        OwnKey.forget()
        let gone = await OwnKey.hear(said, groq, key: "k", left: nil, language: nil, url: "http://127.0.0.1:1/", count: { _ in }, wanted: { true })
        #expect(gone == .init(tell: OwnKey.Fail.unreachable.said("Groq")))
        OwnKey.forget()
    }

    @Test func atTheMonthlyLimitNothingIsSentAndItSaysSoOnce() async throws {
        final class Count: @unchecked Sendable { var n = 0 }
        OwnKey.forget()
        let calls = Count()
        #expect(try await ask("200 OK", #"{"text":"Open Notes"}"#, left: 0) { calls.n += 1 }.0.tell != nil)
        #expect(try await ask("200 OK", #"{"text":"Open Notes"}"#, left: -1) { calls.n += 1 }.0 == .init() && calls.n == 0)
        #expect(try await ask("200 OK", #"{"text":"Open Notes"}"#, left: 1) { calls.n += 1 }.0.words == "Open Notes")
    }

    @Test func theKeyAndTheVoiceAreNeverSentOnToAnotherAddress() async throws {
        final class Count: @unchecked Sendable { var n = 0 }
        OwnKey.forget()
        let there = Count(), (stop, port) = try Live.pretendAnswer("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n") { there.n += 1 }
        let (h, _) = try await ask("302 Found", "{}", more: "Location: http://127.0.0.1:\(port)/\r\n")
        #expect(h.words == nil && h.tell == OwnKey.Fail.answer.said("OpenAI") && there.n == 0)
        stop(); OwnKey.forget()
    }

    @Test func nobodyWaitsForItOnceTheyTalkOn() async throws {
        // A server that never answers.
        OwnKey.forget()
        let (stop, port) = try Live.pretendAnswer("")
        defer { stop() }
        let began = Date()
        let h = await OwnKey.hear(said, openAI, key: "slow", left: nil, language: nil, url: "http://127.0.0.1:\(port)/", count: { _ in }, wanted: { false })
        #expect(h == .init() && Date().timeIntervalSince(began) < 1)
    }

    @Test func theLanguageIsNamedAsTheServicesKnowIt() {
        #expect(OwnKey.code("nb") == "no" && OwnKey.code("de") == "de" && OwnKey.code("en") == "en")
        #expect(OwnKey.code("yue") == nil)      // a code they don't take has the whole request refused
    }
}
