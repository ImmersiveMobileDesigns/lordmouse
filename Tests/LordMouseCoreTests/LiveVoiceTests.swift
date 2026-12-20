import Foundation
import Testing
@testable import LordMouseCore

private let openAI = Live.OpenAIVoice()
private let setup = Live.Setup(model: "gpt-realtime-2.1-mini", voice: "marin", language: "de", rules: "Be kind.", tools: [Cloud.Tool("look", "Look.")])
private func read(_ v: [String: Any]) -> [Live.Event] { openAI.read(String(decoding: try! JSONSerialization.data(withJSONObject: v), as: UTF8.self), setup) }
private func written(_ a: Live.Ask) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(openAI.write(a, setup).utf8)) as! [String: Any] }

@Test func soundSurvivesTheTripToTheVoiceAI() {
    let pcm: [Int16] = [0, 1, -1, 300, -300, .max, .min]
    #expect(Live.samples(Live.bytes(pcm)) == pcm)
    #expect(Array(Live.bytes([1, -2])) == [1, 0, 254, 255])
    // A slice of a longer message, and half a sample at its end.
    #expect(Live.samples((Data([9, 9]) + Live.bytes(pcm) + Data([7])).dropFirst(2)) == pcm)
}

@Test func theFirstLiveMessageSaysHowToTalk() throws {
    let v = written(.setup), s = try #require(v["session"] as? [String: Any]), tools = try #require(s["tools"] as? [[String: Any]])
    let audio = try #require(s["audio"] as? [String: [String: Any]]), into = try #require(audio["input"]), out = try #require(audio["output"])
    #expect(v["type"] as? String == "session.update" && s["type"] as? String == "realtime" && s["instructions"] as? String == "Be kind.")
    #expect(s["parallel_tool_calls"] as? Bool == false && tools[0]["name"] as? String == "look" && (tools[0]["parameters"] as? [String: Any])?["type"] as? String == "object")
    #expect(out["voice"] as? String == "marin" && (into["format"] as? [String: Any])?["rate"] as? Int == 24_000)
    #expect((into["transcription"] as? [String: Any])?["languages"] as? [String] == ["de"])
    #expect(openAI.address("m").absoluteString == "wss://api.openai.com/v1/realtime?model=m")
}

@Test func onlyTheSetupNamesTheLanguageWhenOneIsPicked() throws {
    var s = setup; s.language = ""
    #expect(!openAI.write(.setup, s).contains("languages"))
}

@Test func liveMessagesAreWhatTheServiceExpects() {
    #expect((written(.reply(talk: true))["response"] as? [String: Any])?["tool_choice"] as? String == "none")
    #expect(written(.reply(talk: false))["response"] == nil)
    let cut = written(.heard(item: "i", ms: 480))
    #expect(cut["type"] as? String == "conversation.item.truncate" && cut["audio_end_ms"] as? Int == 480)
    let look = written(.screen(item: "look_1", text: "x", pictures: [Data([1, 2])]))["item"] as? [String: Any]
    #expect(look?["id"] as? String == "look_1" && look?["role"] as? String == "user" && (look?["content"] as? [[String: Any]])?.last?["image_url"] as? String == "data:image/jpeg;base64,AQI=")
}

@Test func liveAnswersAreReadAndPriced() throws {
    var e = read(["type": "response.done", "response": ["id": "r1", "status": "completed", "output": [
        ["type": "message", "content": []] as [String: Any], ["type": "function_call", "call_id": "c1", "name": "press", "arguments": "{\"id\": 4}"]],
        "usage": ["total_tokens": 1500, "input_tokens": 1300, "output_tokens": 200,
                  "input_token_details": ["audio_tokens": 300, "text_tokens": 1000, "image_tokens": 0, "cached_tokens": 900, "cached_tokens_details": ["audio_tokens": 100, "text_tokens": 800, "image_tokens": 0]] as [String: Any],
                  "output_token_details": ["audio_tokens": 150, "text_tokens": 50]] as [String: Any]] as [String: Any]])
    guard case .ended("r1", let calls, .whole, let spent) = try #require(e.first) else { Issue.record("\(e)"); return }
    #expect(calls.count == 1 && calls[0].id == "c1" && calls[0].name == "press" && calls[0].input["id"] as? Int == 4)
    // By hand: text 200 new and 800 kept, sound 200 new and 100 kept, 150 of sound out and 50 of text.
    let text = 200 * 0.6 + 800 * 0.06, sound = 200 * 10 + 100 * 0.3, out = 150 * 20 + 50 * 2.4
    #expect(abs(spent.dollars - (text + sound + out) / 1e6) < 1e-12 && spent.tokens == 1500)

    e = read(["type": "response.done", "response": ["id": "r2", "status": "cancelled"]])
    guard case .ended("r2", _, .cut, .init()) = try #require(e.first) else { Issue.record("\(e)"); return }
    e = read(["type": "response.done", "response": ["id": "r3", "status": "failed", "status_details": ["error": ["code": "insufficient_quota"]]] as [String: Any]])
    guard case .ended("r3", _, .failed(.credit), _) = try #require(e.first) else { Issue.record("\(e)"); return }

    // A code it doesn't know may still have a kind it knows.
    e = read(["type": "response.done", "response": ["id": "r4", "status": "failed", "status_details": ["error": ["type": "insufficient_quota", "code": "new_code"]]] as [String: Any]])
    guard case .ended("r4", _, .failed(.credit), _) = try #require(e.first) else { Issue.record("\(e)"); return }
    e = read(["type": "response.done", "response": ["id": "r5", "status": "failed", "status_details": ["error": ["type": "insufficient_quota", "code": "project_spend_limit_exceeded"]]] as [String: Any]])
    guard case .ended("r5", _, .failed(.limit), _) = try #require(e.first) else { Issue.record("\(e)"); return }

    // Writing down what was said costs too, by the second or by the token.
    for usage in [["type": "duration", "seconds": 60], ["type": "tokens", "input_tokens": 600, "total_tokens": 600]] as [[String: Any]] {
        e = read(["type": "conversation.item.input_audio_transcription.completed", "item_id": "i", "transcript": "hello", "usage": usage])
        guard e.count == 2, case .spent(let s) = e[0], case .heard("i", "hello") = e[1] else { Issue.record("\(e)"); return }
        #expect(abs(s.dollars - 0.0045) < 1e-9 && s.tokens == 600)
    }
}

@Test func liveErrorsEndItOnlyWhenTheyMust() {
    func why(_ code: String) -> Live.Why? { if case .over(let w)? = read(["type": "error", "error": ["type": "invalid_request_error", "code": code, "message": "Incorrect API key provided: x"]]).first { return w }; return nil }
    #expect(why("invalid_api_key") == .key && why("insufficient_quota") == .credit && why("credit_balance_exhausted") == .credit && why("session_expired") == .long)
    for limit in ["organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded", "billing_hard_limit_reached"] { #expect(why(limit) == .limit, "\(limit)") }
    #expect(why("rate_limit_exceeded") == .busy && openAI.refused(.status(429)) == .turnedAway && openAI.refused(.status(402)) == .credit)
    #expect(why("unsupported_country_region_territory") == .country && why("response_cancel_not_active") == nil)
    if case .alreadyAnswering? = read(["type": "error", "error": ["code": "conversation_already_has_active_response"]]).first {} else { Issue.record("already answering") }
    #expect(read(["type": "something.new"]).isEmpty && openAI.read("not json", setup).isEmpty)
    #expect(openAI.refused(.status(401)) == .key && openAI.refused(.status(403)) == .barred && openAI.refused(.status(500)) == .company && openAI.refused(.offline) == .offline)
}

@Test func liveVoiceNamesALanguageInTwoLetters() {
    for (picked, sent) in [("", ""), ("de-DE", "de"), ("en-US", "en"), ("pt-BR", "pt"), ("zh-CN", "zh"), ("nb-NO", "no"), ("hi", "hi"), ("yue-CN", "")] { #expect(Live.language(picked) == sent, "\(picked)") }
}
