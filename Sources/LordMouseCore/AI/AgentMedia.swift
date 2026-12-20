import Foundation

/// What plays and how loud it is, for the AI: the same doing as for the person's own "pause the song" and "volume to 30".
extension Agent {
    static let mediaTool = Cloud.Tool("media", "Control what is playing on this Mac, and the sound: a song, a video, a podcast. It works from any app, on what is playing already, and opens nothing.", [
        "do": ["type": "string", "enum": ["pause", "play", "next", "previous", "mute", "unmute", "louder", "quieter", "volume"], "description": "play goes on with what is paused. louder, quieter and volume are for the whole Mac."],
        "level": ["type": "integer", "description": "With volume: 0 to 100."],
        "app": ["type": "string", "description": "With mute or unmute: only this app. Leave out for what is playing. \"everything\" for the whole Mac."]], required: ["do"])

    /// What one of its calls comes to.
    enum Sounding: Equatable { case player(Media.Ask), app(mute: Bool, String), mac(MacSound.Change) }
    static func sounding(_ what: String, level: Int?, app: String?) -> Sounding? {
        let app = app?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", all = ["everything", "all", "mac", "the mac", "this mac"].contains(app.lowercased())
        switch what {
        case "louder": return .mac(.by(10))
        case "quieter": return .mac(.by(-10))
        case "volume": return level.map { .mac(.to($0)) }
        case "mute", "unmute": return all ? .mac(.on(what == "unmute")) : app.isEmpty ? .player(what == "mute" ? .mute : .unmute) : .app(mute: what == "mute", app)
        default: return [Media.Ask.pause, .play, .next, .previous].first { "\($0)" == what }.map { .player($0) }
        }
    }

    func media(_ call: Cloud.Call, pid: pid_t) async -> Done {
        let what = call.string("do") ?? ""
        guard let s = Self.sounding(what, level: call.int("level"), app: call.string("app")) else {
            return Done(text: what == "volume" ? "Give the level, 0 to 100." : "media can pause, play, next, previous, mute, unmute, louder, quieter or volume.", error: true)
        }
        if dryRun { return Done(text: "Guide Mode does nothing itself. Tell the user which key does it: the media and volume keys work in any app.") }
        await Hold.shared.wait()
        if Task.isCancelled { return Done(text: "Not done: the task ended.", error: true) }
        let ask = confirm, app = Self.name(pid)
        func may(_ s: Said) async -> Bool { !Policy.mustAsk(nil) ? true : await ask(.init(s, app: app, frame: .zero, risky: false)) }
        let o: Outcome
        switch s {
        case .mac(let c):
            o = await AppMute.change(c, pid: pid, ok: may)
        case .app(let mute, let name):
            guard await may(mute ? Said("Mute \(name)") : Said("Unmute \(name)")) else { return cancelled() }
            o = mute ? await AppMute.mute(name, pid: pid) : AppMute.unmute(name)
        case .player(let a):
            guard Media.can(a) else {
                // Nothing went wrong: it has to look for another way.
                return Done(text: a == .play ? "LordMouse can't see anything that is paused. If it is on screen, use the player's own button." : a == .unmute ? "LordMouse has muted no app."
                    : a == .mute && Media.playing ? "One app can't be muted now, on this version of macOS or during a call. Pause it instead, or mute everything if that is what the user means." : "Nothing is playing.", error: true)
            }
            guard await may(a.step) else { return cancelled() }
            o = await Media.act(a, pid: pid)
        }
        return Done(text: o.english, outcome: o, error: !o.ok)
    }

    /// Asked to play or pause a song, it ends as if that were done, and the Mac shows it isn't so. Said once.
    func notSo(_ request: String) async -> String? {
        guard !toldOfSound, !dryRun, !Language.isQuestion(request), let now = await Media.against(request, acted: used) else { return nil }
        toldOfSound = true
        return "Not finished, and the user hasn't seen that message. \(now) If that is about the song or video of the goal, see to it now, with the media tool or the player's own button. If the goal is about another one, or about something else, don't touch this one: go on with the goal, or call finish again if it is reached."
    }
}
