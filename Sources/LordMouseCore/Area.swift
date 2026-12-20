import AppKit
import ApplicationServices

/// The part of a window the person picked, for one request about just that part. It moves along with its window, and says nothing
/// about any other: an app or a window the task goes to from there is looked at whole.
public struct Area: @unchecked Sendable {
    public let rect: CGRect, pid: pid_t
    /// The window it is in, where that was then, and the others the app had.
    let window: AXUIElement?, frame: CGRect, others: [AXUIElement]
    /// What it said when it was picked, for whoever asks first. Later it is read again.
    var first: First?

    public init(_ rect: CGRect, in pid: pid_t) {
        let all = (Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? [], mid = CGPoint(x: rect.midX, y: rect.midY)
        let its = all.first { Screen.node($0).frame.contains(mid) } ?? Screen.window(pid)
        self.init(rect, in: pid, window: its, frame: its.map { Screen.node($0).frame } ?? .zero, others: all)
    }
    init(_ rect: CGRect, in pid: pid_t, window: AXUIElement?, frame: CGRect, others: [AXUIElement] = []) {
        self.rect = rect; self.pid = pid; self.window = window; self.frame = frame; self.others = others
    }

    /// Where it is now. Nil once the task is in another app or in a window that opened since.
    public func now(in pid: pid_t) -> CGRect? {
        let w = Screen.window(pid)
        return now(in: pid, window: w, frame: w.map { Screen.node($0).frame } ?? .zero)
    }
    func now(in pid: pid_t, window w: AXUIElement?, frame now: CGRect) -> CGRect? {
        guard pid == self.pid else { return nil }
        guard let w, let window else { return rect }
        if CFEqual(w, window) { return now.isEmpty || frame.isEmpty ? rect : rect.offsetBy(dx: now.minX - frame.minX, dy: now.minY - frame.minY) }
        // One the app had already isn't the task's doing: nothing outside the box is told of.
        return others.contains { CFEqual($0, w) } ? rect : nil
    }

    /// Begins to read the words in it, as they are now: a video goes on, and a message goes away. Picking a part is the wish to have it read,
    /// so it needs no setting, only macOS's OK. No picture is kept or sent.
    public func beginReading() -> Area {
        guard Eyes.allowed else { return self }
        var a = self
        a.first = First { [rect, pid] in await Self.words(pid, rect, for: "") }
        return a
    }
    /// The words from when it was picked, the first time only. Nil when there are none.
    func firstWords() async -> String? {
        let t = await first?.take()?.value
        return t?.isEmpty == false ? t : nil
    }
    final class First: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<String?, Never>?
        init(_ read: @escaping @Sendable () async -> String?) { task = Task.detached(priority: .userInitiated) { await read() } }
        func take() -> Task<String?, Never>? { lock.withLock { defer { task = nil }; return task } }
    }

    /// What is written there, read on this Mac. Nil when no picture can be taken: then there are the names of what is in it.
    static func words(_ pid: pid_t, _ part: CGRect, for request: String) async -> String? {
        guard let look = await Eyes.look(pid) else { return nil }
        var all: [[Sight.Word]] = []
        for s in Sight.scripts(for: request) { if let w = try? await Sight.read(look, s, part: part) { all.append(w) } }
        guard Policy.refusal(pid) == nil else { return nil }
        return Sight.merged(all).map(\.text).joined(separator: "\n")
    }
}

extension Engine {
    /// The words in the picked part, or nil when there are none or macOS doesn't let LordMouse look.
    func wordsPicked(_ request: String, _ pid: pid_t) async -> String? {
        guard let part = area?.now(in: pid) ?? region else { return nil }
        if let t = await area?.firstWords() { return t }
        return await wordsIn(pid, part, request).flatMap { $0.isEmpty ? nil : $0 }
    }
    /// A question about the picked part, with no AI to ask: the words in it, which is as far as this Mac alone can go.
    func inPicked(_ request: String, _ pid: pid_t) async -> Outcome? {
        guard region != nil else { return nil }
        if let t = await wordsPicked(request, pid) { return .answer("The words in that area:\n\(String(t.prefix(6000)))") }
        return Eyes.allowed ? .nothingChanged("I can’t read any words in that area.") : nil
    }
}

extension Agent {
    /// The latest picture, where its window is now: it can have been moved since.
    func shotNow(_ pid: pid_t) -> Eyes.Shot? {
        guard let shot, !lookedAt.isEmpty, let w = Screen.window(pid).map({ Screen.node($0).frame }), w.size == lookedAt.size else { return shot }
        return Eyes.Shot(jpeg: shot.jpeg, pixels: shot.pixels, frame: shot.frame.offsetBy(dx: w.minX - lookedAt.minX, dy: w.minY - lookedAt.minY))
    }
}
