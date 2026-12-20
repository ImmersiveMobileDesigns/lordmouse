import Foundation

/// How a request ended, for the words in the panel's header and the mark on the arrow.
public enum Ending: Equatable, Sendable {
    case asked, stopped, failed, unsure, done

    /// `waiting`: LordMouse asked something and waits for the answer.
    public init(_ all: [Outcome], waiting: Bool = false) {
        // The same order as the light around the panel.
        self = if waiting { .asked } else if all.contains(where: \.wasStopped) { .stopped }
            else if all.last?.onlyShown == true { .done }
            else if all.contains(where: { if case .failed = $0 { true } else { false } }) { .failed }
            else if !all.allSatisfy(\.ok) { .unsure } else { .done }
    }
    public var words: String {
        switch self {
        case .asked: String(localized: "Waiting for your answer")
        case .stopped: String(localized: "Stopped")
        case .failed: String(localized: "Couldn’t do it")
        case .unsure: String(localized: "Not sure it worked")
        case .done: String(localized: "Done")
        }
    }
}
