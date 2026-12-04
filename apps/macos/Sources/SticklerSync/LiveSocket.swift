import Foundation

/// `/api/live`: the server's notices (and, later, presence), as JSON messages (`format/SyncFormat.md`).
/// Reconnects by itself, waiting longer each time, until closed.
public final class LiveSocket: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let url: URL
    private let token: String
    private var task: URLSessionWebSocketTask?
    private var session: URLSession!
    private var closed = false
    private var delay: TimeInterval = 1
    /// Called on the main queue with each message.
    public var onMessage: (([String: Any]) -> Void)?
    /// Called on the main queue when the socket opens (true) or drops (false).
    public var onConnected: ((Bool) -> Void)?

    public init(base: URL, token: String) {
        var components = URLComponents(url: base.appendingPathComponent("api/live"), resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        url = components.url!
        self.token = token
        super.init()
        session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    }

    public func open() {
        closed = false
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        task = session.webSocketTask(with: request)
        task?.resume()
        receive()
    }

    public func close() {
        closed = true
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
    }

    public func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message), let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { _ in }
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(message):
                var data: Data?
                switch message {
                case let .string(text): data = Data(text.utf8)
                case let .data(d): data = d
                @unknown default: break
                }
                if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    DispatchQueue.main.async { self.onMessage?(json) }
                }
                self.receive()
            case .failure:
                self.dropped()
            }
        }
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        delay = 1
        onConnected?(true)
    }

    private func dropped() {
        task = nil
        onConnected?(false)
        guard !closed else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.closed, self.task == nil else { return }
            self.open()
        }
        delay = min(delay * 2, 60)
    }
}
