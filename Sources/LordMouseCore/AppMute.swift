import AppKit
import CoreAudio

/// Silences one app and leaves the rest of the Mac as it is: "mute the song", "unmute Spotify". macOS 14.2 and later.
///
/// macOS has no volume for each app. What there is: an app may ask for another one's sound, and that sound then doesn't reach the speakers.
/// LordMouse asks for it and throws it away as it comes: nothing is kept or sent, and all it notices is whether there is any sound at all. Both the asking and the silence belong to
/// LordMouse's own process, so when that ends, also by a crash, macOS takes them back and the app is heard again.
public enum AppMute {
    /// Lets the app be heard again.
    typealias Back = @Sendable () -> Void
    /// `arrives`: the app's sound came to LordMouse, so it is certain that the speakers don't get it. When macOS hasn't allowed it,
    /// everything looks as if it worked and only silence comes, as it also does in a quiet part of a song.
    struct Silence: Sendable { let back: Back, arrives: Bool }
    private struct Muted { let name: String, pids: Set<pid_t>, back: Back }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var muted: [Muted] = []
    private static func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    /// What really does it, for an app's sound objects. Nil: macOS didn't let it. Copies built for testing silence nothing.
    nonisolated(unsafe) static var really: @Sendable ([AudioObjectID]) -> Silence? = {
        #if DEBUG
        return { _ in Silence(back: {}, arrives: true) }
        #else
        return { ids in if #available(macOS 14.2, *) { Tap(ids).map { t in Silence(back: { t.end() }, arrives: t.hears(within: 2)) } } else { nil } }
        #endif
    }()

    static var isPossible: Bool { if #available(macOS 14.2, *) { true } else { false } }
    /// The apps that are silenced now. One that has quit since is gone from it.
    public static var names: [String] {
        locked {
            for m in muted where m.pids.allSatisfy({ kill($0, 0) != 0 && errno == ESRCH }) { m.back(); muted.removeAll { $0.pids == m.pids } }
            return muted.map(\.name)
        }
    }

    /// Which of these apps is meant: the one that was named, or every one that plays. Nil: none of them.
    static func meant(_ apps: [String], _ named: String?) -> [Int]? {
        guard let named else { return apps.isEmpty ? nil : Array(apps.indices) }
        let n = Language.norm(named)
        if n.isEmpty { return nil }
        let hits = apps.indices.filter { i in let a = Language.norm(apps[i]); return a == n || (n.count > 2 && a.contains(n)) || (a.count > 2 && n.contains(a)) }
        return hits.isEmpty ? nil : hits
    }

    /// Silences an app: the one named, else what is playing. Never one that listens as well, which is a call.
    static func mute(_ app: String? = nil, pid: pid_t) async -> Outcome {
        guard isPossible else { return .failed("Muting a single app needs macOS 14.2 or later.") }
        let playing = Media.players(), all = Media.owners(playing).filter { !names.contains($0.name) }
        guard let which = meant(all.map(\.name), app) else {
            if let app { return .failed("\(app) isn’t making any sound right now.") }
            return names.isEmpty ? .failed("Nothing is playing.") : .worked("It’s muted already.")
        }
        var done: [String] = [], unsure = false, apps = which.map { all[$0] }
        // What LordMouse is kept out of is left alone. Only when nothing else is meant, that is the answer.
        let no = apps.lazy.compactMap { $0.url.flatMap { Policy.refusal(.app($0)) } }.first
        apps.removeAll { $0.url.map { Policy.refusal(.app($0)) != nil } ?? false }
        if apps.isEmpty, let no { return .failed(no) }
        for o in apps {
            // The first time, macOS asks the person, which takes as long as they take.
            let ids = o.sounds.map(\.id), silence = really
            guard let quiet = await Task.detached(operation: { silence(ids) }).value else { continue }
            let back = quiet.back
            if !quiet.arrives { unsure = true }
            if Task.isCancelled { back(); for n in done { _ = unmute(n) }; return .stopped }
            locked { muted.append(Muted(name: o.name, pids: Set(o.sounds.map(\.pid)), back: back)) }
            done.append(o.name)
        }
        if done.isEmpty { return .failed("macOS didn’t let LordMouse mute that app. You can allow it in System Settings > Privacy & Security > Screen & System Audio Recording.") }
        let list = done.formatted(.list(type: .and))
        let said = unsure ? Said("Muted \(list). If you still hear it, allow LordMouse in System Settings > Privacy & Security > Screen & System Audio Recording.")
            : Said("Muted \(list). Say “unmute the song” to hear it again.")
        let these = done
        Journal.small(said, pid: pid) { for n in these { _ = unmute(n) }; return true }
        return .worked(said)
    }

    /// Brings the sound back: of the app named, or of all that LordMouse silenced.
    @discardableResult
    static func unmute(_ app: String? = nil) -> Outcome {
        let known = names
        guard let which = meant(known, app) else { return known.isEmpty ? .worked("The sound is already on.") : .failed("Only \(known.formatted(.list(type: .and))) is muted.") }
        let back = Set(which.map { known[$0] })
        let gone = locked { let g = muted.filter { back.contains($0.name) }; muted.removeAll { back.contains($0.name) }; return g }
        gone.forEach { $0.back() }
        return .worked("You can hear \(back.sorted().formatted(.list(type: .and))) again.")
    }
    /// Turns the Mac's sound on, off, up or down. With "on", the apps that LordMouse silenced are heard again too, but only after the person's yes.
    public static func change(_ c: MacSound.Change, pid: pid_t, ok: (Said) async -> Bool) async -> Outcome {
        guard c == .on(true), !names.isEmpty else { return await MacSound.change(c, pid: pid, ok: ok) }
        var asked = false, yes = false
        let o = await MacSound.change(c, pid: pid) { asked = true; yes = await ok($0); return yes }
        // A sound output without a switch of its own: the apps are what can be brought back.
        if !asked { yes = await ok(Said("Turn the sound on")) }
        guard yes else { return .failed("Cancelled. Nothing was done.") }
        let heard = unmute()
        return o.ok ? o : heard
    }
    /// Everything is heard again, as when LordMouse quits.
    public static func end() { if !names.isEmpty { unmute() } }

    /// Whether there is anything but silence in it.
    static func isSound(_ list: UnsafePointer<AudioBufferList>) -> Bool {
        for b in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)) {
            guard let d = b.mData else { continue }
            if UnsafeBufferPointer(start: d.assumingMemoryBound(to: Float32.self), count: Int(b.mDataByteSize) / 4).contains(where: { abs($0) > 0.00001 }) { return true }
        }
        return false
    }

    /// An app's sound, taken before it reaches the speakers and thrown away.
    @available(macOS 14.2, *)
    private final class Tap: @unchecked Sendable {
        private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), reads: AudioDeviceIOProcID?
        /// Set by the sound's own thread, which may not wait for anything.
        private let heard = { let p = UnsafeMutablePointer<Bool>.allocate(capacity: 1); p.initialize(to: false); return p }()

        init?(_ ids: [AudioObjectID]) {
            let what = CATapDescription(stereoMixdownOfProcesses: ids)
            what.name = "LordMouse"; what.isPrivate = true; what.muteBehavior = .muted
            guard AudioHardwareCreateProcessTap(what, &tap) == noErr else { end(); return nil }
            // A device of its own that nobody else sees. As long as it runs, the sound comes here.
            let own: [String: Any] = [kAudioAggregateDeviceNameKey: "LordMouse", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
                                      kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: what.uuid.uuidString]]]
            guard AudioHardwareCreateAggregateDevice(own as CFDictionary, &device) == noErr else { end(); return nil }
            let heard = heard
            guard AudioDeviceCreateIOProcIDWithBlock(&reads, device, nil, { _, sound, _, _, _ in if !heard.pointee, AppMute.isSound(sound) { heard.pointee = true } }) == noErr, let reads, AudioDeviceStart(device, reads) == noErr else { end(); return nil }
        }
        func end() {
            if let reads { AudioDeviceStop(device, reads); AudioDeviceDestroyIOProcID(device, reads) }
            if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
            if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
            reads = nil; device = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
        }
        /// Waits until some sound has come, but not for long.
        func hears(within seconds: Double) -> Bool {
            let until = Date(timeIntervalSinceNow: seconds)
            while !heard.pointee, Date() < until { usleep(20000) }
            return heard.pointee
        }
        deinit { end(); heard.deallocate() }
    }
}
