import Combine
import Foundation

/// Connecting AI apps to LordMouse, for Settings. Claude Code makes its own change and can take many seconds, so the work never
/// holds up the window. There is one of these for the whole app: a Settings window that was closed and opened again still knows
/// what is going on, and a second click doesn't start it twice.
@MainActor public final class Links: ObservableObject {
    public enum Result: Equatable, Sendable { case added(Connect.Client), removed(Connect.Client), failed(String) }

    public static let shared = Links()
    @Published public private(set) var linked: Set<Connect.Client> = []
    /// The ones LordMouse can't tell from another program with that name, until they are connected again.
    @Published public private(set) var keyless: Set<Connect.Client> = []
    @Published public private(set) var busy: Set<Connect.Client> = []
    /// How the last one went.
    @Published public private(set) var last: Result?
    /// What to say when the comments in that app's file couldn't be kept: where the file is as it was.
    @Published public private(set) var lost: String?
    private var changes = 0

    init() { saw(Self.look()) }

    /// Connects or disconnects one app. Nothing happens while that app's last change is still being made.
    @discardableResult public func change(_ c: Connect.Client, _ on: Bool, helper: String) -> Task<Void, Never>? {
        guard busy.insert(c).inserted else { return nil }
        last = nil; lost = nil; changes += 1
        return Task {
            let (problem, copy, now) = await Self.away { () -> (String?, URL?, Connect.Link) in
                var problem: String?, copy: URL?
                do { copy = on ? try Connect.connect(c, helper: helper) : try Connect.disconnect(c) } catch { problem = error.localizedDescription }
                return (problem, copy, Connect.link(c))
            }
            saw([c: now])
            lost = copy.map { Said("Its settings file had comments, and LordMouse can’t keep those. The file as it was is beside it: \($0.lastPathComponent)").text }
            last = problem.map { .failed($0) } ?? (on ? .added(c) : .removed(c))
            busy.remove(c); changes += 1
        }
    }

    /// Settings is opened: another app, or the person, may have changed the files since.
    @discardableResult public func refresh() -> Task<Void, Never> {
        if busy.isEmpty { last = nil; lost = nil }
        let before = changes
        return Task { let now = await Self.away { Self.look() }; if changes == before { saw(now) } }
    }

    private func saw(_ found: [Connect.Client: Connect.Link]) {
        for (c, l) in found {
            if l == .none { linked.remove(c) } else { linked.insert(c) }
            if l == .keyless { keyless.insert(c) } else { keyless.remove(c) }
        }
    }
    private nonisolated static func look() -> [Connect.Client: Connect.Link] {
        Dictionary(uniqueKeysWithValues: Connect.Client.allCases.map { ($0, Connect.link($0)) })
    }
    /// Off the main thread, and off the ones Swift's own tasks share: this waits for another program.
    private nonisolated static func away<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) } }
    }
}
