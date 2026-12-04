import Foundation

public enum BreakpointDecision: Sendable, Equatable {
    case forward(HTTPMessage)
    case drop
    case timeout
}

public final class BreakpointCenter: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [UUID: ResumeOnce] = [:]

    public init() {}

    public func pause(token: UUID, timeout: TimeInterval) async -> BreakpointDecision {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            lock.lock()
            waiters[token] = once
            lock.unlock()
            Task {
                let nanos = UInt64(max(0, timeout) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                self.finish(token: token, decision: .timeout)
            }
        }
    }

    public func resolve(token: UUID, decision: BreakpointDecision) {
        finish(token: token, decision: decision)
    }

    private func finish(token: UUID, decision: BreakpointDecision) {
        lock.lock()
        let waiter = waiters.removeValue(forKey: token)
        lock.unlock()
        waiter?.resume(decision)
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<BreakpointDecision, Never>?

    init(_ continuation: CheckedContinuation<BreakpointDecision, Never>) {
        self.continuation = continuation
    }

    func resume(_ decision: BreakpointDecision) {
        lock.lock()
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.resume(returning: decision)
    }
}
