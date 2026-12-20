import Foundation
import LordMouseCore

// Names from LordMouseCore, in the person's language, for the app's own windows and menu.
// Core keeps its English for the command line, the MCP helper and the AI.

extension Policy.Ask {
    var label: String {
        switch self {
        case .risky: String(localized: "Only when it matters")
        case .everything: String(localized: "Before every step")
        case .sending: String(localized: "Before paying or sending")
        case .never: String(localized: "Never, except paying")
        }
    }
}

extension Policy.Pace {
    var label: String {
        switch self {
        case .deliberate: String(localized: "Deliberate")
        case .balanced: String(localized: "Balanced")
        case .fast: String(localized: "Fast")
        }
    }
}

extension Policy.Touch {
    var label: String {
        switch self {
        case .resume: String(localized: "Pause, and carry on when I stop")
        case .stay: String(localized: "Pause until I say carry on")
        case .ignore: String(localized: "Keep going")
        }
    }
}

extension Preferences.ScrollBy {
    var label: String { switch self { case .short: String(localized: "Short"); case .normal: String(localized: "Normal"); case .long: String(localized: "Long") } }
}
extension Preferences.ScrollSpeed {
    var label: String { switch self { case .slower: String(localized: "Slower"); case .normal: String(localized: "Normal"); case .faster: String(localized: "Faster") } }
}

extension Cloud.Effort {
    var label: String {
        switch self {
        case .low: String(localized: "Quick")
        case .medium: String(localized: "Balanced")
        case .high: String(localized: "Thorough")
        }
    }
}

extension Cloud.Provider {
    /// The full name, for the AI picker.
    var label: String {
        switch self {
        case .onDevice: String(localized: "On this Mac (Apple Intelligence)")
        case .ollama where !Preferences.isRemote(self): String(localized: "Ollama on this Mac")
        case .lmStudio where !Preferences.isRemote(self): String(localized: "LM Studio on this Mac")
        case .ollama, .lmStudio: short
        case .claudeCode: String(localized: "Claude Code (your Claude plan)")
        case .codex: String(localized: "Codex (your ChatGPT plan)")
        case .custom: String(localized: "Another server (OpenAI-compatible)")
        default: title
        }
    }
    /// The short name, inside sentences: "Claude", "your server".
    var shortLabel: String { self == .custom ? String(localized: "your server") : short }
    /// Who gets the data: "Anthropic", "your server".
    var companyLabel: String { self == .custom ? String(localized: "your server") : self == .claudeCode ? String(localized: "Anthropic, through your Claude plan") : self == .codex ? String(localized: "OpenAI, through your ChatGPT plan") : company }
    /// What to do on its side first.
    var setupNote: String? {
        switch self {
        case .hermes: String(localized: "Turn on Hermes’ API server (API_SERVER_ENABLED=true in ~/.hermes/.env) and run hermes gateway run. Add the key only if you set API_SERVER_KEY.")
        case .openClaw: String(localized: "Turn on the gateway’s OpenAI-compatible HTTP API in OpenClaw (it’s off by default), then paste the gateway token as the key.")
        case .openWebUI: String(localized: "Make an API key in Open WebUI under Settings > Account. If Open WebUI runs on another port, change the port here.")
        case .anythingLLM: String(localized: "Make an API key in AnythingLLM’s settings, under Developer API. Each workspace is a model.")
        case .liteLLM: String(localized: "Use your proxy’s master key or a virtual key from it.")
        case .custom: String(localized: "Paste its address (for most servers it ends in /v1), and its key if it needs one.")
        case .ollama: String(localized: "Open Ollama, then press Check connection.")
        case .lmStudio: String(localized: "Start the server in LM Studio’s Developer tab, then press Check connection.")
        case .vLLM: String(localized: "Start it with vllm serve. If it runs on another computer, put its address here. Add the key only if you started it with --api-key.")
        case .llamaCpp: String(localized: "Start llama-server with a model. Add the key only if you used --api-key.")
        case .localAI: String(localized: "Start LocalAI. Add the key only if you set LOCALAI_API_KEY.")
        case .jan: String(localized: "In Jan, open Settings > Local API Server, set a key and press Start Server. Paste the same key here.")
        case .xinference: String(localized: "Start it with xinference-local --port 9997 and launch a model in it.")
        case .tgi: String(localized: "Start TGI. Docker usually puts it on port 8080; change the address if yours differs.")
        default: nil
        }
    }
    /// What this AI is sent, for Settings and Setup.
    var sentNote: String {
        guard Preferences.sees, self != .onDevice, runsProgram || Preferences.isRemote(self) else { return wordsNote }
        return wordsNote + " " + String(localized: "Pictures of your screen go too, with password fields blacked out. You can turn that off in Settings > AI.")
    }
    private var wordsNote: String {
        if self == .claudeCode { return String(localized: "Uses the Claude Code program on this Mac, with the account you signed in to there. When a request needs it, what you asked and the names and text in the app’s window go to Anthropic. Never what’s in password fields.") }
        if self == .codex { return String(localized: "Uses the Codex program on this Mac, with the account you signed in to there. When a request needs it, what you asked and the names and text in the app’s window go to OpenAI. Never what’s in password fields.") }
        var t = Preferences.isRemote(self)
            ? String(localized: "When a request needs it, LordMouse sends \(shortLabel) what you asked and the names and text in the app’s window. Never what’s in password fields. Simple commands still run on this Mac.")
            : OwnKey.goesOut ?? String(localized: "Runs on this Mac through \(shortLabel). Nothing leaves it.")
        if group == .agent, self != .custom { t += " " + String(localized: "It may pass them on to the AI services it uses.") }
        if self == .claude { t += " " + String(localized: "If Claude declines a request, Anthropic may answer it with another Claude model instead.") }
        return t
    }
}

extension OwnKey {
    /// In place of "nothing leaves this Mac", for who has a company write down what they say with the shortcut held.
    static var goesOut: String? { inUse.map { String(localized: "Nothing you type leaves this Mac. What you say with the shortcut held goes to \($0.provider.companyLabel).") } }
}

extension Cloud.Provider.Group {
    var label: String {
        switch self {
        case .cloud: String(localized: "Cloud AI")
        case .agent: String(localized: "Your own agent")
        case .server: String(localized: "Model servers")
        }
    }
}

extension Workflow.Schedule.Repeat {
    var label: String {
        switch self {
        case .daily: String(localized: "Every day")
        case .weekdays: String(localized: "Weekdays")
        case .weekly: String(localized: "Every week")
        case .once: String(localized: "Once")
        }
    }
}

extension Workflow.Schedule {
    /// Like "Weekdays at 9:00".
    var label: String {
        let time = DateComponents(calendar: .current, hour: hour, minute: minute).date?.formatted(date: .omitted, time: .shortened) ?? "\(hour):\(minute)"
        switch repeats {
        case .daily: return String(localized: "Every day at \(time)")
        case .weekdays: return String(localized: "Weekdays at \(time)")
        case .weekly: return String(localized: "Every \(Calendar.current.weekdaySymbols[(weekday - 1) % 7]) at \(time)", comment: "Every Monday at 9:00")
        case .once:
            guard let day else { return String(localized: "Once at \(time)") }
            return String(localized: "On \(day.formatted(date: .abbreviated, time: .omitted)) at \(time)", comment: "On 3 Jan 2027 at 9:00")
        }
    }
}

extension Links {
    /// What Settings says under the list.
    var note: String? {
        switch last {
        case .added(let c): String(localized: "Added LordMouse to \(c.title). \(c.nextStep)")
        case .removed(let c): String(localized: "Took LordMouse out of \(c.title).")
        case .failed(let why): why
        case nil: nil
        }
    }
}

extension Connect.Client {
    /// What to do before the app sees LordMouse.
    var nextStep: String {
        switch self {
        case .claudeCode: String(localized: "Start a new Claude Code session to use it.")
        case .claudeDesktop: String(localized: "Quit and reopen Claude to use it.")
        case .vsCode: String(localized: "Use it from Copilot Chat in agent mode.")
        default: String(localized: "Restart \(title) to use it.")
        }
    }
}
