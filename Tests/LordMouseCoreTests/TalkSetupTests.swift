import Foundation
import Testing
@testable import LordMouseCore

private func state(microphone: Bool = true, _ hearing: Voice.Access = .allowed, _ speech: Voice.Access = .allowed, _ files: Voice.Files = .here) -> VoiceState {
    .now(microphone: microphone, hearing: hearing, speech: speech, files: files)
}

@Test func voiceIsOnOnlyWhenNothingIsMissing() {
    #expect(state() == .on)
    #expect(state(.notAsked) == .off)
    #expect(state(.allowed, .notAsked) == .off)                         // macOS 14 and 15, before their own speech question
    #expect(state(.allowed, .allowed, .canGet) == .off)
    #expect(state(microphone: false) == .noMicrophone)
    #expect(state(.allowed, .allowed, .noLanguage) == .noLanguage)
}

@Test func whatWasRefusedIsForSystemSettings() {
    // One button can't fix these: macOS never asks a second time.
    #expect(state(.refused, .notAsked, .canGet) == .microphoneRefused)
    #expect(state(.allowed, .refused, .withDictation) == .speechRefused)
    #expect(state(.allowed, .allowed, .withDictation) == .needsDictation)
    #expect(state(.notAsked, .notAsked, .withDictation) == .off)        // the questions come first
    for s in [VoiceState.noMicrophone, .microphoneRefused, .speechRefused, .needsDictation] { #expect(s.settings != nil, "\(s)") }
    for s in [VoiceState.on, .off, .noLanguage] { #expect(s.settings == nil, "\(s)") }
}

@Test func theShortcutClashesOnlyWithWhatIsReallyOn() {
    typealias K = KeyClash.Keys
    let ours = K(key: 49, mods: KeyClash.control | KeyClash.option), spotlight = K(key: 49, mods: KeyClash.command)
    let next = KeyClash.switching([:])
    #expect(next == [K(key: 49, mods: KeyClash.control), ours])
    #expect(KeyClash.find(ours, used: [ours, spotlight], switching: next, languages: 2) == .languages)
    #expect(KeyClash.find(ours, used: [ours, spotlight], switching: next, languages: 1) == nil)      // nothing to switch to
    #expect(KeyClash.find(ours, used: [spotlight], switching: next, languages: 2) == nil)            // turned off
    #expect(KeyClash.find(spotlight, used: [spotlight], switching: next, languages: 1) == .macOS)
}

@Test func theKeysForSwitchingLanguagesAreReadFromMacOS() {
    // "Next source" moved to ⌃⇧Space; "previous" was never touched.
    let saved: [String: Any] = ["61": ["enabled": 1, "value": ["type": "standard", "parameters": [32, 49, 1 << 18 | 1 << 17]]]]
    #expect(KeyClash.switching(saved) == [.init(key: 49, mods: KeyClash.control), .init(key: 49, mods: KeyClash.control | KeyClash.shift)])
    #expect(KeyClash.switching(["61": ["enabled": 0], "60": "?"]) == KeyClash.switching([:]))        // unreadable: as macOS sets it
    #expect(KeyClash.carbon(1 << 20 | 1 << 19) == KeyClash.command | KeyClash.option)
}

/// For a region macOS has no speech for, the same one has to come out every time: each has files of its own.
@Test func theNearestKindOfTheMacsLanguageIsAlwaysTheSame() {
    let all = ["ar-SA", "de-AT", "de-CH", "de-DE", "en-GB", "en-IN", "en-US", "es-CL", "es-ES", "es-MX", "fr-CA", "fr-FR", "hi-IN", "nb-NO", "pt-BR", "pt-PT", "zh-CN", "zh-TW"].map(Locale.init(identifier:))
    func near(_ id: String, _ from: [Locale]) -> String? { Voice.nearest(to: Locale(identifier: id), in: from)?.identifier(.bcp47) }
    for (mac, one) in [("de_CH", "de-CH"), ("en_IN", "en-IN"), ("fr-CA", "fr-CA"), ("de_IN", "de-DE"), ("fr_LU", "fr-FR"), ("es_AR", "es-MX"), ("pt_AO", "pt-PT"), ("zh-Hant_US", "zh-TW"), ("zh-Hans_SG", "zh-CN"), ("ar_EG", "ar-SA")] {
        for from in [all, all.reversed()] + (0..<5).map({ _ in all.shuffled() }) { #expect(near(mac, from) == one, "\(mac)") }
    }
    // Never another language.
    #expect(near("sr_RS", all) == nil && near("hi_IN", all.filter { $0.identifier != "hi-IN" }) == nil)
}
