import AudioToolbox
import CoreAudio
import Foundation

/// The volume of the whole Mac, as the keys on its keyboard change it.
public enum MacSound {
    /// The speakers or headphones in use. Numbers go to 100. Nil: this one doesn't say, or can't be changed.
    struct Output: Sendable {
        var level: @Sendable () -> Int?, set: @Sendable (Int) -> Bool, isOff: @Sendable () -> Bool?, turn: @Sendable (_ off: Bool) -> Bool
    }
    /// Tests put their own here, so that none ever changes the real one.
    @TaskLocal static var pretend: Output?
    static var output: Output? { pretend ?? real() }

    public enum Change: Equatable, Sendable {
        case by(Int), to(Int)
        /// Nil: the other of the two.
        case on(Bool?)
    }

    /// Changes it. `ok` hears what is about to happen, and says whether it may.
    public static func change(_ c: Change, pid: pid_t, ok: (Said) async -> Bool) async -> Outcome {
        switch c {
        case .by(let n): return await level(now: n, to: nil, pid, ok)
        case .to(let n): return await level(now: 0, to: n, pid, ok)
        case .on(let on): return await turn(on, pid, ok)
        }
    }
    private static func level(now by: Int, to: Int?, _ pid: pid_t, _ ok: (Said) async -> Bool) async -> Outcome {
        guard let out = output, let now = out.level() else { return .failed("LordMouse can’t change the volume of this sound output.") }
        let goal = min(max(to ?? now + by, 0), 100)
        guard await ok(Said("Set the volume to \(goal)")) else { return .failed("Cancelled. Nothing was done.") }
        let wasOff = out.isOff() == true
        guard out.set(goal) else { return .failed("LordMouse can’t change the volume of this sound output.") }
        // Louder means the person wants to hear it.
        if wasOff, goal > 0, to != nil || by > 0 { _ = out.turn(false) }
        let said = Said("The volume is \(goal) out of 100")
        Journal.small(said, pid: pid) { if wasOff { _ = out.turn(true) }; return out.set(now) }
        return .worked(said)
    }
    private static func turn(_ on: Bool?, _ pid: pid_t, _ ok: (Said) async -> Bool) async -> Outcome {
        guard let out = output, let off = out.isOff() else { return .failed("LordMouse can’t mute this sound output.") }
        let on = on ?? off
        guard await ok(on ? Said("Turn the sound on") : Said("Turn the sound off")) else { return .failed("Cancelled. Nothing was done.") }
        if off == on { guard out.turn(!on) else { return .failed("LordMouse can’t mute this sound output.") } }
        let said = on ? Said("The sound is on") : Said("The sound is off")
        if off == on { Journal.small(said, pid: pid) { out.turn(off) } }
        return .worked(said)
    }
    /// Whether the whole Mac is silent.
    public static var isOff: Bool { output?.isOff() == true }

    // MARK: the real one

    private static func address(_ what: AudioObjectPropertySelector, _ part: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: part, mElement: kAudioObjectPropertyElementMain)
    }
    private static func device(_ which: AudioObjectPropertySelector) -> AudioObjectID? {
        var what = address(which, kAudioObjectPropertyScopeGlobal), id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &what, 0, nil, &size, &id) == noErr && id != 0 ? id : nil
    }
    private static func number(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress) -> UInt32? {
        var what = at, n = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(id, &what), AudioObjectGetPropertyData(id, &what, 0, nil, &size, &n) == noErr else { return nil }
        return n
    }
    private static func real() -> Output? {
        guard let id = device(kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput), mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        return Output(level: {
            var what = volume, v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectHasProperty(id, &what), AudioObjectGetPropertyData(id, &what, 0, nil, &size, &v) == noErr else { return nil }
            return Int((v * 100).rounded())
        }, set: { level in
            var what = volume, v = Float32(level) / 100
            return AudioObjectSetPropertyData(id, &what, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
        }, isOff: { number(id, mute).map { $0 != 0 } }, turn: { off in
            var what = mute, n: UInt32 = off ? 1 : 0
            return AudioObjectSetPropertyData(id, &what, 0, nil, UInt32(MemoryLayout<UInt32>.size), &n) == noErr
        })
    }
    /// Whether anything uses the microphone. Before macOS 14.2 that is all there is to go by: see `Media.othersListen`.
    public static var microphoneInUse: Bool {
        // A headset that is one device for both runs while music plays too, so that says nothing.
        guard let id = device(kAudioHardwarePropertyDefaultInputDevice), id != device(kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        return (number(id, address(kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal)) ?? 0) != 0
    }
}
