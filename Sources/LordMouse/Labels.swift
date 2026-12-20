import Foundation
import LordMouseCore

// Names from LordMouseCore, in the person's language, for the app's own windows and menu.
// Core keeps its English for the command line, the MCP helper and the AI.

extension Policy.Ask {
    var label: String {
        switch self {
        case .risky: String(localized: "Only when it matters")
        case .everything: String(localized: "Before every step")
        case .never: String(localized: "Never, except paying, quitting and closing")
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
        case .ollama: String(localized: "Ollama on this Mac")
        case .lmStudio: String(localized: "LM Studio on this Mac")
        case .custom: String(localized: "Another server (OpenAI-compatible)")
        default: title
        }
    }
    /// The short name, inside sentences: "Claude", "your server".
    var shortLabel: String { self == .custom ? String(localized: "your server") : short }
    /// Who gets the data: "Anthropic", "your server".
    var companyLabel: String { self == .custom ? String(localized: "your server") : company }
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
