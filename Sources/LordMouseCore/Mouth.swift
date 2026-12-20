import AVFoundation

/// Says replies out loud with the voice chosen in System Settings > Accessibility > Spoken Content. On this Mac only.
@MainActor public final class Mouth: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var done: CheckedContinuation<Void, Never>?
    public var speaking: Bool { synth.isSpeaking }
    /// Told when it starts and stops talking, so listening for the wake phrase can pause.
    public var onSpeaking: (Bool) -> Void = { _ in }
    public var volume: Float = 1

    public override init() { super.init(); synth.delegate = self }

    /// Returns when it has finished talking or was stopped.
    public func say(_ text: String) async {
        stop()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let u = AVSpeechUtterance(string: t)
        if let v = AVSpeechSynthesisVoice(identifier: Preferences.voice) {
            u.voice = v
            u.rate = AVSpeechUtteranceMinimumSpeechRate + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * Preferences.voiceSpeed
        } else {
            u.prefersAssistiveTechnologySettings = true      // the voice and speed in System Settings
        }
        u.volume = volume
        onSpeaking(true)
        await withCheckedContinuation { c in done = c; synth.speak(u) }
        onSpeaking(false)
    }

    /// Voices for a language, best first: premium, then enhanced, then the rest.
    public static func voices(for language: String) -> [(String, String)] {
        let code = Locale(identifier: language).language.languageCode?.identifier ?? "en"
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { Locale(identifier: $0.language).language.languageCode?.identifier == code }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
            .map { v in
                let q = v.quality == .premium ? " (Premium)" : v.quality == .enhanced ? " (Enhanced)" : ""
                let region = Locale.current.localizedString(forRegionCode: Locale(identifier: v.language).region?.identifier ?? "") ?? ""
                return (v.identifier, v.name + q + (region.isEmpty ? "" : " – " + region))
            }
    }

    public func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        done?.resume(); done = nil
    }

    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.done?.resume(); self.done = nil } }
    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.done?.resume(); self.done = nil } }
}
