import AppKit
import CoreAudio

/// The song or video that is playing on this Mac, through the same keys as play and pause on the keyboard.
///
/// They work whichever window is in front, so "pause the song" needs no AI. macOS tells no app what is playing, only which
/// apps are making sound, so LordMouse presses a key only when something plays, or when it paused it itself. Otherwise the
/// same key could start something nobody asked for.
public enum Media {
    public enum Ask: Sendable {
        case pause, play, next, previous
        /// Only the app that is playing, not the whole Mac.
        case mute, unmute
        /// The whole request a lone "pause" or "next" stands for.
        public var words: String { switch self { case .pause: "pause the song"; case .play: "resume the song"; case .next: "next song"; case .previous: "previous song"; case .mute: "mute the song"; case .unmute: "unmute the song" } }
        /// The step, for a question or Guide Mode.
        var step: Said {
            switch self {
            case .pause, .play: Step.keys("Play/Pause")
            case .next: Step.keys("Next")
            case .previous: Step.keys("Previous")
            case .mute: Said("Mute the app that is playing")
            case .unmute: Said("Turn that app’s sound back on")
            }
        }
    }

    // MARK: what is playing

    /// An app that makes sound now. One that also listens is a call, not a song.
    /// `id`: macOS's own number for its sound. `plays`: false for one that only listens.
    struct Sound: Equatable, Sendable { let pid: pid_t, app: String, listens: Bool; var id: AudioObjectID = 0, plays = true }
    /// Parts of macOS that make sounds of their own.
    private static let own = ["com.apple.audio", "com.apple.mediaremote", "systemsound", "com.apple.speech", "com.apple.siri", "com.apple.assistant", "com.apple.corespeech", "com.apple.avconference", "com.apple.controlcenter", "com.apple.replayd", "com.apple.accessibility", "com.apple.universalaccess", "com.apple.facetime", "com.apple.telephony"]
    static func counts(_ s: Sound) -> Bool { s.pid != getpid() && !s.listens && !own.contains { s.app.lowercased().contains($0) } }

    /// Parts of macOS that listen, for Siri or to show the level. FaceTime's isn't one of them: that is a call.
    private static let ears = ["com.apple.audio", "com.apple.mediaremote", "com.apple.speech", "com.apple.siri", "com.apple.assistant", "com.apple.corespeech", "com.apple.controlcenter", "com.apple.accessibility", "com.apple.universalaccess"]

    /// What a test makes of it.
    @TaskLocal static var pretend: Bool?
    @TaskLocal static var pretendSounds: [Sound]?
    /// Whether another app is playing something.
    public static var playing: Bool {
        #if DEBUG
        if let pretendPlays { return pretendPlays }
        #endif
        return pretend ?? sounds().contains(where: counts)
    }
    #if DEBUG
    /// For the app's own checks: the person may have music on meanwhile.
    nonisolated(unsafe) public static var pretendPlays: Bool?
    #endif

    /// Whether macOS tells which apps make sound. Without that, silence can't be told from not knowing.
    static var canTell: Bool { if pretend != nil || pretendSounds != nil { return true }; if #available(macOS 14.2, *) { return true } else { return false } }
    static func sounds() -> [Sound] { all().filter(\.plays) }
    /// The ones that count as playing.
    static func players() -> [Sound] { sounds().filter(counts) }

    /// Whether another app is listening to a microphone now, as in a call. LordMouse's own listening doesn't count. Nil before macOS 14.2.
    public static var othersListen: Bool? { canTell ? all().contains(where: hears) : nil }
    static func hears(_ s: Sound) -> Bool { s.listens && s.pid != getpid() && !s.app.lowercased().hasPrefix("app.lordmouse") && !ears.contains { s.app.lowercased().contains($0) } }
    /// "Mute the sound", unlike "mute" by itself, can't be about a microphone.
    public static func namesTheSound(_ said: String) -> Bool {
        Language.norm(said).split(separator: " ").contains { ["sound", "sounds", "volume", "audio", "speaker", "speakers", "mac", "pc", "computer", "laptop", "system", "everything"].contains($0) }
    }

    /// An app that makes sound, as the person knows it, and its sounds. A browser's come from a helper of its.
    struct Owner { let name: String, url: URL?; var sounds: [Sound] }
    static func owners(_ sounds: [Sound]) -> [Owner] {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var out: [Owner] = []
        for s in sounds {
            // What Safari plays comes from a part of macOS that shows its pages.
            let id = s.app.lowercased().hasPrefix("com.apple.webkit") ? "com.apple.safari" : s.app.lowercased()
            let app = open.first { $0.processIdentifier == s.pid } ?? open.first { a in a.bundleIdentifier.map { let b = $0.lowercased(); return id == b || id.hasPrefix(b + ".") } ?? false }
            let name = app?.localizedName ?? s.app.split(separator: ".").last.map(String.init) ?? ""
            if name.isEmpty { continue }
            if let i = out.firstIndex(where: { $0.name == name }) { out[i].sounds.append(s) } else { out.append(Owner(name: name, url: app?.bundleURL, sounds: [s])) }
        }
        return out
    }

    private static func all() -> [Sound] {
        if let pretendSounds { return pretendSounds }
        guard #available(macOS 14.2, *) else { return [] }
        func at(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
        func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 {
            var a = at(s), v: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : 0
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = at(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { id in
            let plays = number(id, kAudioProcessPropertyIsRunningOutput) == 1, listens = number(id, kAudioProcessPropertyIsRunningInput) == 1
            guard plays || listens else { return nil }
            var a = at(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
            let app = AudioObjectGetPropertyData(id, &a, 0, nil, &n, &name) == noErr ? name?.takeRetainedValue() as String? : nil
            return Sound(pid: pid_t(bitPattern: number(id, kAudioProcessPropertyPID)), app: app ?? "", listens: listens, id: id, plays: plays)
        }
    }

    // MARK: doing it

    private static let lock = NSLock()
    nonisolated(unsafe) private static var pausedAt = Date.distantPast
    /// When LordMouse last paused something. What was paused long ago may be something else by now.
    static var paused: Date {
        get { lock.lock(); defer { lock.unlock() }; return pausedAt }
        set { lock.lock(); defer { lock.unlock() }; pausedAt = newValue }
    }
    /// Whether there is anything the request could be about.
    public static func can(_ a: Ask) -> Bool {
        switch a {
        // Before macOS 14.2 only the player itself can tell.
        case .pause where !canTell: return Player.among(.playing) != nil
        // What the person paused themselves, however long ago, in a player that says so.
        case .play: return !playing && (can(a, playing: false, paused: byUs) || Player.among(.paused) != nil)
        // Only what is playing, and not while somebody may be in a call.
        case .mute: return AppMute.isPossible && playing && othersListen != true
        case .unmute: return !AppMute.names.isEmpty
        default: return can(a, playing: playing, paused: byUs)
        }
    }
    private static var byUs: Bool { Date().timeIntervalSince(paused) < 3600 }
    /// The same, when the person just asked for it: macOS may ask them first whether LordMouse may talk to their player.
    static func could(_ a: Ask) async -> Bool {
        if can(a) { return true }
        guard a == .play, !playing else { return false }
        await Player.askToKnow()
        return can(a)
    }
    static func can(_ a: Ask, playing: Bool, paused: Bool) -> Bool {
        switch a { case .pause: playing; case .play: paused && !playing; case .next, .previous: playing || paused; case .mute, .unmute: false }
    }

    /// Presses the keyboard's own media key.
    static func act(_ a: Ask, pid: pid_t = 0) async -> Outcome {
        if a == .unmute { return AppMute.unmute() }
        guard can(a) else { return a == .play ? .failed(playing ? Said("Something is playing already.") : Said("I can’t see anything that is paused.")) : .failed("Nothing is playing.") }
        if a == .mute { return await AppMute.mute(pid: pid) }
        if a == .play {
            // What LordMouse paused a moment ago is what the media key is about. Else the player that is paused is told itself.
            let player = byUs ? nil : Player.among(.paused)
            if let player { player.play() } else if !press(16) { return .failed("LordMouse couldn't press the media key.") }
            paused = .distantPast
            if player == nil, !canTell { return .worked("Pressed Play") }
            return await Hands.wait(patience, until: { playing || Player.among(.playing) != nil }) ? .worked("Playing") : .nothingChanged("I told it to play, but it hasn’t started.")
        }
        guard press(a == .next ? 17 : a == .previous ? 18 : 16) else { return .failed("LordMouse couldn't press the media key.") }
        switch a {
        case .pause:
            paused = Date()
            // Some browsers keep their sound open for a while after a pause, so silence proves it and sound proves nothing.
            return await Hands.wait(1.2) { !playing } ? .worked("Paused") : .worked("Pressed Pause")
        case .play, .mute, .unmute: return .worked("Pressed Play")      // done above
        case .next: return .worked("Skipped to the next one")
        case .previous: return .worked("Went back to the one before")
        }
    }
    /// How long a player gets to start.
    @TaskLocal static var patience = 2.5
    /// A test's own media keys.
    @TaskLocal static var keys: (@Sendable (Int) -> Bool)?
    private static func press(_ key: Int) -> Bool {
        if let keys { return keys(key) }
        for down in [true, false] {
            guard let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil,
                                             subtype: 8, data1: key << 16 | (down ? 0xA : 0xB) << 8, data2: -1)?.cgEvent else { return false }
            e.setIntegerValueField(.eventSourceUserData, value: Hands.mark)
            e.post(tap: .cghidEventTap)
        }
        return true
    }

    // MARK: what was asked

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: "|").map { Words.plain(String($0)) }) }
    private static let things = set("song|songs|music|video|track|playback|lied|musik|titel|wiedergabe|canción|música|vídeo|chanson|musique|vidéo|morceau|canzone|musica|brano|liedje|muziek|canção|faixa|गाना|गाने|गान|सॉन्ग|सोंग|सांग|सॉंग|म्यूजिक|म्युजिक|संगीत|वीडियो|विडियो|गाणे|ગીત|ગીતો|ગાનું|સોંગ|મ્યુઝિક|મ્યૂઝિક|વિડિયો|વીડિયો|ਗਾਣਾ|ਗੀਤ")
    private static let pauses = set("pause|paused|stop|halt|pausiere|pausieren|stoppe|stopp|anhalten|pausa|pausar|para|detén|arrête|ferma|metti in pausa|pauzeer|stop|pare|बंद|बन|बन्द|रोको|रोक|रुको|रोकिए|पॉज|पॉस|पाज|पोज|स्टॉप|थांबवा|બંધ|રોકો|અટકાવો|પોઝ|સ્ટોપ|ਬੰਦ|ਰੋਕੋ")
    private static let plays = set("resume|unpause|continue|fortsetzen|weiterspielen|reanuda|reprends|reprendre|riprendi|hervat|retoma|retomar|चालू|फिर|जारी|रिज्यूम|ચાલુ|ફરી|ਚਾਲੂ|वापस|પાછું")
    private static let nexts = set("next|skip|nächstes|nächster|nächste|nächsten|überspringe|siguiente|suivante|suivant|prochaine|prossima|prossimo|successiva|successivo|volgende|próxima|próximo|अगला|अगले|नेक्स्ट|दूसरा|पुढचे|આગલું|નેક્સ્ટ|બીજું|ਅਗਲਾ")
    private static let befores = set("previous|last|vorheriges|vorherige|vorheriger|letztes|anterior|précédente|précédent|precedente|vorige|पिछला|पिछले|back|પાછલું|પહેલાનું|ਪਿਛਲਾ")
    /// "Play" itself. It can mean a new song as well, so by itself it only counts with the song that is there: see `asked`.
    private static let starters = set("play|played|चलाओ|चला|चलाइए|लगाओ|बजाओ|बजा|प्ले|વગાડો|ચલાવો|પ્લે|ਚਲਾਓ|ਵਜਾਓ|वाजवा")
    /// What "play" needs beside it in English: "play a song" and "play this song" mean one that isn't on yet.
    private static let theOne = set("the|current")
    private static let another = set("this|that|ये|यह|इस|इसे|આ|my|a|songs|गाने|ગીતો")
    private static let mutes = set("mute|muted|silence|म्यूट|म्युट|मूट|મ્યૂટ|મ્યુટ|ਮਿਊਟ|ম্যূট|মিউট")
    private static let unmutes = set("unmute|unmuted|अनम्यूट|अनम्युट|અનમ્યૂટ|અનમ્યુટ|ਅਨਮਿਊਟ")
    /// What "pause" turns into when it is misheard. Only next to a song or music: "post the video" means something else.
    private static let likePause = set("post|pose|paws|boss|close|pass")
    /// Words around them that change nothing.
    private static let small = set("the|this|that|it|a|my|please|now|playing|to|go|current|das|den|die|der|bitte|jetzt|zum|la|el|los|esta|este|por|favor|le|les|de|cette|mets|en|il|questa|questo|in|metti|het|dit|deze|zet|op|o|as|essa|esse|को|करो|कर|दो|करें|कीजिए|दीजिए|करना|ये|यह|इस|इसे|अभी|से|रखो|जरा|ज़रा|करा|कृपया|ને|કરો|કરી|દો|આ|થી|રાખો|ਕਰੋ|ਨੂੰ")
    /// Languages written without spaces: whole phrases.
    private static let whole: [(Ask, Set<String>)] = [
        (.pause, set("音楽を止めて|曲を止めて|動画を止めて|音楽を一時停止|曲を一時停止|動画を一時停止|음악 멈춰|노래 멈춰|음악 꺼|노래 꺼|음악 일시정지|노래 일시정지|동영상 멈춰|暂停音乐|暂停歌曲|暂停视频|停止音乐|停止播放|暂停播放|把音乐停了|關掉音樂|暫停音樂")),
        (.play, set("音楽を再開|音楽を再開して|曲を再開|再生を再開|음악 다시 틀어|노래 다시 틀어|음악 계속|继续播放|继续放音乐|恢复播放|繼續播放")),
        (.next, set("次の曲|次の曲にして|次の動画|曲をスキップ|다음 곡|다음 노래|다음 동영상|下一首|下一首歌|下一曲|下一个视频|切歌")),
        (.previous, set("前の曲|前の曲にして|前の動画|이전 곡|이전 노래|이전 동영상|上一首|上一首歌|上一曲|上一个视频"))]

    /// "pause the song", "गाना बंद करो", "next video": a request about what is playing. Every word must be one of the words
    /// above, so "stop the music when the timer ends" is left to the AI. `alone`: a lone "pause" or "next" counts too.
    public static func asked(_ said: String, alone: Bool = false) -> Ask? {
        let joined = Words.plain(Language.clean(said))
        if let hit = whole.first(where: { $0.1.contains(joined) }) { return hit.0 }
        let words = Language.clean(said).split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.map { Words.plain(String($0)) }.filter { !$0.isEmpty }
        guard (1...7).contains(words.count) else { return nil }
        var thing = false, loose = false, start: String?, ask: Ask?
        for w in words {
            if things.contains(w) { thing = true; continue }
            if starters.contains(w) { start = w; continue }
            let what: Ask
            if nexts.contains(w) { what = .next } else if befores.contains(w) { what = .previous } else if plays.contains(w) { what = .play }
            else if mutes.contains(w) { what = .mute } else if unmutes.contains(w) { what = .unmute }
            else if pauses.contains(w) { what = .pause } else if likePause.contains(w) { what = .pause; loose = true } else if small.contains(w) { continue } else { return nil }
            // Two different things asked at once is more than this knows.
            if let ask, ask != what { return nil }
            ask = what
        }
        if let start {
            let english = start.allSatisfy(\.isASCII)
            guard let a = ask else {
                // "Play the song", with nothing else said: the one that is paused goes on. More than one, or one pointed at, is a choice.
                return !thing || words.contains(where: another.contains) || (english && !words.contains(where: theOne.contains)) ? nil : .play
            }
            // "Play the last song" may be the last one of a list, and "play and pause" is no one thing.
            if english, a != .next && a != .previous || words.contains(where: { ["last", "back"].contains($0) }) { return nil }
        }
        // "Mute" by itself is the whole Mac, or the microphone in a call.
        if ask == .mute || ask == .unmute { return thing ? ask : nil }
        if loose { return words.contains { ["song", "songs", "music"].contains($0) } ? ask : nil }
        // "Go back" by itself is as likely about a page.
        return thing || (alone && words.count <= 3 && !words.contains { ["back", "वापस", "પાછું"].map(Words.plain).contains($0) }) ? ask : nil
    }
    /// "Play the song": the one that is paused, if that is all that was asked. After "search for Monsoon", or as an answer, it can be about
    /// another one, which is for the AI to tell. "Resume the song" can't.
    public static func starts(_ said: String) -> Bool {
        asked(said) == .play && !Language.clean(said).split { !$0.isLetter && !$0.isNumber }.contains { plays.contains(Words.plain(String($0))) }
    }

    // MARK: for the AI

    /// Whether a request may be about something that plays or how loud it is.
    static func concerns(_ request: String) -> Bool {
        let more: Set = ["play", "mute", "unmute", "sound", "sounds", "volume", "audio", "loud", "louder", "quiet", "quieter", "playlist", "album", "podcast", "radio"]
        return Language.norm(request).split(separator: " ").contains { more.contains(String($0)) || things.contains(Words.plain(String($0))) || starters.contains(Words.plain(String($0))) }
    }
    /// What makes sound now. Not an app the person keeps LordMouse out of. Nil when macOS doesn't tell.
    static func told() -> String? {
        guard canTell else { return nil }
        let all = owners(players()).filter { o in o.url.map { Policy.refusal(.app($0)) == nil } ?? !Preferences.onlyListed }.map(\.name), quiet = AppMute.names
        var t = all.isEmpty ? (playing ? "Something is playing." : "No app is making sound now.") : "Sound is coming from \(all.formatted(.list(type: .and).locale(Locale(identifier: "en"))))."
        if !quiet.isEmpty { t += " LordMouse has muted \(quiet.joined(separator: ", "))." }
        if MacSound.isOff { t += " The whole Mac is muted." }
        return t
    }

    /// Whether a request that went to the AI wants something to play, or a song to be paused. Only for checking its answer, so it is looser
    /// than `asked`: nothing is done by it.
    static func wanted(_ request: String) -> Ask? {
        let words = Language.norm(request).split(separator: " ").map { Words.plain(String($0)) }
        func has(_ s: Set<String>) -> Bool { words.contains(where: s.contains) }
        // "Play chess" and "continue the form" are about something else, and so is most of a long request.
        if !has(things) || words.count > 9 || request.lowercased().replacingOccurrences(of: "’", with: "'").contains("n't") || has(set("dont|not|never|without|मत|नहीं|નહીં|ના")) { return nil }
        return switch (has(starters) || has(plays), has(pauses)) { case (true, false): .play; case (false, true): .pause; default: nil }
    }
    /// Ending as if a song played or were paused, when the Mac says otherwise. `acted`: something was done about it, and then what else plays
    /// is no sign that the right one wasn't paused.
    static func against(_ request: String, acted: Bool) async -> String? {
        guard canTell, let want = wanted(request) else { return nil }
        if want == .play { return await Hands.wait(min(patience, 1.5), until: { playing }) ? nil : "No app on this Mac is making sound at this moment, so nothing is playing." }
        return !acted && playing ? "Something is still playing on this Mac at this moment." : nil
    }
}
