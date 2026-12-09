import Crypto
import Foundation
import NIOCore

public final class SessionHub: @unchecked Sendable {
    public static let flowLimit = 200

    private let lock = NSLock()
    private var order: [UUID] = []
    private var flows: [UUID: Flow] = [:]
    private var sockets: [ObjectIdentifier: Channel] = [:]
    private var listeners: [UUID: @Sendable (LiveEnvelope) -> Void] = [:]
    private var socketObserver: (@Sendable (Int) -> Void)?

    public init() {}

    public var socketCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sockets.count
    }

    func setSocketObserver(_ observer: (@Sendable (Int) -> Void)?) {
        lock.lock()
        socketObserver = observer
        lock.unlock()
    }

    public func flow(_ id: UUID) -> Flow? {
        lock.lock()
        defer { lock.unlock() }
        return flows[id]
    }

    public func snapshot() -> [Flow] {
        lock.lock()
        defer { lock.unlock() }
        return order.compactMap { flows[$0] }.reversed()
    }

    @discardableResult
    public func upsert(_ flow: Flow) -> [UUID] {
        lock.lock()
        var removed: [UUID] = []
        if flows[flow.id] == nil {
            order.append(flow.id)
        }
        flows[flow.id] = flow
        while order.count > Self.flowLimit {
            let id = order.removeFirst()
            flows[id] = nil
            removed.append(id)
        }
        let ears = Array(listeners.values)
        let channels = Array(sockets.values)
        lock.unlock()
        let envelope = LiveEnvelope(type: "upsert", flow: flow)
        dispatch(envelope, listeners: ears, channels: channels)
        if !removed.isEmpty {
            dispatch(LiveEnvelope(type: "remove", removed: removed), listeners: ears, channels: channels)
        }
        return removed
    }

    public func reset() {
        lock.lock()
        order.removeAll()
        flows.removeAll()
        let ears = Array(listeners.values)
        let channels = Array(sockets.values)
        lock.unlock()
        dispatch(LiveEnvelope(type: "reset"), listeners: ears, channels: channels)
    }

    public func addListener(_ body: @escaping @Sendable (LiveEnvelope) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        listeners[id] = body
        let current = order.compactMap { flows[$0] }.reversed()
        lock.unlock()
        body(LiveEnvelope(type: "snapshot", flows: Array(current)))
        return id
    }

    public func removeListener(_ id: UUID) {
        lock.lock()
        listeners[id] = nil
        lock.unlock()
    }

    func addSocket(_ channel: Channel) {
        lock.lock()
        sockets[ObjectIdentifier(channel)] = channel
        let current = order.compactMap { flows[$0] }.reversed()
        let count = sockets.count
        let observer = socketObserver
        lock.unlock()
        send(LiveEnvelope(type: "snapshot", flows: Array(current)), to: channel)
        observer?(count)
    }

    func removeSocket(_ channel: Channel) {
        lock.lock()
        sockets[ObjectIdentifier(channel)] = nil
        let count = sockets.count
        let observer = socketObserver
        lock.unlock()
        observer?(count)
    }

    private func dispatch(_ envelope: LiveEnvelope, listeners: [@Sendable (LiveEnvelope) -> Void], channels: [Channel]) {
        for listener in listeners {
            listener(envelope)
        }
        for channel in channels {
            send(envelope, to: channel)
        }
    }

    private func send(_ envelope: LiveEnvelope, to channel: Channel) {
        guard let data = try? LiveCoding.encoder().encode(envelope),
              let text = String(data: data, encoding: .utf8) else { return }
        let bytes = WebSocketFrames.encodeText(text)
        var buffer = channel.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        channel.writeAndFlush(buffer, promise: nil)
    }
}

enum WebSocketFrames {
    static func encodeText(_ text: String) -> [UInt8] {
        let payload = [UInt8](text.utf8)
        var bytes: [UInt8] = [0x81]
        if payload.count < 126 {
            bytes.append(UInt8(payload.count))
        } else if payload.count <= Int(UInt16.max) {
            bytes.append(126)
            bytes.append(UInt8((payload.count >> 8) & 0xFF))
            bytes.append(UInt8(payload.count & 0xFF))
        } else {
            bytes.append(127)
            let length = UInt64(payload.count)
            for shift in stride(from: 56, through: 0, by: -8) {
                bytes.append(UInt8((length >> UInt64(shift)) & 0xFF))
            }
        }
        bytes.append(contentsOf: payload)
        return bytes
    }

    static func acceptKey(_ key: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data((key + magic).utf8))
        return Data(digest).base64EncodedString()
    }
}
