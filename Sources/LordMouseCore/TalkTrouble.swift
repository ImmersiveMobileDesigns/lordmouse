import CoreAudio
import Foundation

/// Why what was said can't be acted on: a microphone that gives nothing, one that is too far away, or no words at all.
extension Talk {
    /// The loudest moment of a phrase below which it is no voice at all, and below which a voice is faint. Loudness goes from 0 to 1.
    /// Of what a headset picked up at under 1.5% only words the recogniser was sure
    /// of were right. Input levels differ from Mac to Mac.
    static let dead: Float = 0.0006, faint: Float = 0.015
    /// How sure it must be of faint words before they count, and of ones that open an app or a website there is: a noise hardly ever comes
    /// out as "open" and a real name.
    static let sureOfFaint: Float = 0.7, sureOfAPlace: Float = 0.5

    /// Whether words are too faint and too unsure to act on. Words that only hold LordMouse back always count. `sure`: 0 when the recogniser
    /// doesn't tell, and then nothing is held against them.
    public static func tooFaint(_ said: String, peak: Float, sure: Float, opens: (String) -> Bool = Talk.opens) -> Bool {
        sure > 0 && peak < faint && sure < sureOfFaint && !holdsBack(said) && !(sure >= sureOfAPlace && opens(said))
    }
    public static func opens(_ said: String) -> Bool {
        if case .open(let what)? = Language.instant(said) { Finder_.resolve(what, apps: Apps.now().names) != nil } else { false }
    }

    public enum Trouble: Equatable, Sendable {
        /// The microphone gave almost nothing, the voice was too far away, there were no words in what it heard, or it isn't sure of them.
        case dead, quiet, noWords, unsure(String)
        /// Whether Sound settings are where to look.
        public var isTheMicrophone: Bool { self == .dead || self == .quiet }
        public var said: Said {
            switch self {
            case .dead: Said("The microphone gave almost no sound. Check that it isn’t muted, in System Settings > Sound > Input.")
            case .quiet: Said("That was too quiet to make out. Move closer to the microphone and say it again.")
            case .noWords: Said("I didn’t catch any words. Hold the shortcut while you speak, and let go when you’re done.")
            case .unsure(let t): Said("Too quiet to be sure: “\(t)”? Move closer to the microphone and say it again.")
            }
        }
    }
    /// What was wrong with words said while the shortcut was held. Nil when they can be acted on.
    public static func trouble(_ said: String, peak: Float, sure: Float, muted: Bool = false, opens: (String) -> Bool = Talk.opens) -> Trouble? {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return muted || peak < dead ? .dead : peak < faint ? .quiet : .noWords }
        return tooFaint(t, peak: peak, sure: sure, opens: opens) ? .unsure(t) : nil
    }
    /// For the meter, while they speak: words come, but only just.
    public static func speaksQuietly(_ said: String, peak: Float) -> Bool { !said.isEmpty && peak > 0 && peak < faint }
}

extension Voice {
    /// Whether the Mac's microphone is muted or its input is turned all the way down. False when it doesn't tell.
    public static var isMuted: Bool {
        func ask<T>(_ of: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ start: T) -> T? {
            var x = start, size = UInt32(MemoryLayout<T>.size), a = AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(of, &a), AudioObjectGetPropertyData(of, &a, 0, nil, &size, &x) == noErr else { return nil }
            return x
        }
        guard let id = ask(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioObjectID(kAudioObjectUnknown)), id != kAudioObjectUnknown else { return false }
        return ask(id, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, UInt32(0)) == 1 || ask(id, kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, Float32(1)) == 0
    }
}
