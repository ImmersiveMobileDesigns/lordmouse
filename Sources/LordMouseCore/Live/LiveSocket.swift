import Foundation

extension Live {
    /// The connection to the company's server. It goes to that one address and follows no redirect, so the key and the
    /// person's voice can't end up anywhere else.
    final class Socket: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
        enum Word: Sendable { case open, text(String), closed(Trouble?) }
        private let say: @Sendable (Word) -> Void
        private var session: URLSession!, task: URLSessionWebSocketTask!
        private let lock = NSLock()
        private var opened = false, over = false, waiting = 0

        /// `say` is called from any thread. `closed` comes once, with why it never opened, or nil when an open one was lost.
        init(_ url: URL, header: (name: String, value: String), say: @escaping @Sendable (Word) -> Void) {
            self.say = say
            super.init()
            let c = URLSessionConfiguration.ephemeral
            c.timeoutIntervalForRequest = 7200      // it would end a quiet conversation. LiveTalk has its own limits
            c.waitsForConnectivity = false
            c.httpShouldSetCookies = false; c.urlCache = nil
            session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
            var r = URLRequest(url: url)
            r.setValue(header.value, forHTTPHeaderField: header.name)
            task = session.webSocketTask(with: r)
            task.maximumMessageSize = 16 << 20
        }
        func open() { task.resume() }
        func send(_ text: String) {
            lock.lock(); waiting += 1; lock.unlock()
            task.send(.string(text)) { [weak self] e in
                guard let self else { return }
                lock.lock(); waiting -= 1; lock.unlock()
                if e != nil { end(nil) }
            }
        }
        /// Messages that haven't left this Mac yet.
        var behind: Int { lock.lock(); defer { lock.unlock() }; return waiting }
        /// Lets what was already sent go out first.
        func close() {
            lock.lock(); over = true; lock.unlock()
            task.cancel(with: .normalClosure, reason: nil)
            session.finishTasksAndInvalidate()
        }

        private func end(_ t: Trouble?) {
            lock.lock(); let first = !over; over = true; lock.unlock()
            if first { say(.closed(t)); session.invalidateAndCancel() }
        }
        private func listen() {
            task.receive { [weak self] r in
                guard let self else { return }
                switch r {
                case .success(.string(let s)): self.say(.text(s)); self.listen()
                case .success: self.listen()
                case .failure: self.end(nil)
                }
            }
        }
        func urlSession(_ s: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol p: String?) {
            lock.lock(); opened = true; let ended = over; lock.unlock()
            if !ended { say(.open); listen() }
        }
        func urlSession(_ s: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith code: URLSessionWebSocketTask.CloseCode, reason: Data?) { end(nil) }
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) { done(nil) }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            lock.lock(); let was = opened; lock.unlock()
            if was { end(nil); return }
            // It answered, but not with a conversation: the number says why.
            let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            end(status > 0 && status != 101 ? .status(status) : .offline)
        }
    }
}
