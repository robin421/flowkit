import Crypto
import Foundation
import NIOCore
import NIOPosix

public struct MCPBridgeInfo: Codable, Hashable, Sendable, Equatable {
    public var host: String
    public var port: Int
    public var token: String
    public var pid: Int32
    public var version: String

    public init(host: String = "127.0.0.1", port: Int, token: String, pid: Int32 = ProcessInfo.processInfo.processIdentifier, version: String = "1.0") {
        self.host = host
        self.port = port
        self.token = token
        self.pid = pid
        self.version = version
    }

    public static var defaultBridgeFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Flowkit", isDirectory: true).appendingPathComponent("mcp-bridge.json")
    }

    public func writeSecurely(to url: URL = MCPBridgeInfo.defaultBridgeFileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func load(from url: URL = MCPBridgeInfo.defaultBridgeFileURL) -> MCPBridgeInfo? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MCPBridgeInfo.self, from: data)
    }
}

/// Strictly loopback-only (`127.0.0.1`) Bearer-authenticated HTTP JSON server used by `flowkit-mcp`
/// to communicate with a running `Flowkit.app` instance without exposing any control plane on LAN.
public final class LocalControlServer: @unchecked Sendable {
    public typealias Handler = @Sendable (_ path: String, _ method: String, _ body: Data) async -> (status: Int, body: Data)

    public let port: Int
    public let token: String
    public let bridgeFileURL: URL

    private let group: MultiThreadedEventLoopGroup
    private let channel: Channel

    private init(port: Int, token: String, bridgeFileURL: URL, group: MultiThreadedEventLoopGroup, channel: Channel) {
        self.port = port
        self.token = token
        self.bridgeFileURL = bridgeFileURL
        self.group = group
        self.channel = channel
    }

    public static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Data(bytes).map { String(format: "%02x", $0) }.joined()
    }

    public static func start(
        port: Int = 0,
        bridgeFileURL: URL = MCPBridgeInfo.defaultBridgeFileURL,
        handler: @escaping Handler
    ) async throws -> LocalControlServer {
        let token = generateToken()
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 64)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.addHandler(ControlConnectionHandler(token: token, handler: handler))
            }
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)

        let channel = try await bootstrap.bind(host: "127.0.0.1", port: port).get()
        let boundPort = channel.localAddress?.port ?? port
        let info = MCPBridgeInfo(host: "127.0.0.1", port: boundPort, token: token)
        try info.writeSecurely(to: bridgeFileURL)
        return LocalControlServer(port: boundPort, token: token, bridgeFileURL: bridgeFileURL, group: group, channel: channel)
    }

    public func stop() async {
        try? await channel.close()
        try? await group.shutdownGracefully()
    }
}

private final class ControlConnectionHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let token: String
    private let handler: LocalControlServer.Handler
    private var buffer = Data()
    private var handling = false

    init(token: String, handler: @escaping LocalControlServer.Handler) {
        self.token = token
        self.handler = handler
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard !handling else { return }
        var inbound = unwrapInboundIn(data)
        if let bytes = inbound.readBytes(length: inbound.readableBytes) {
            buffer.append(contentsOf: bytes)
        }
        if buffer.count > 16 * 1024 * 1024 {
            sendJSON(status: 413, body: Data(#"{"error":"请求体过大"}"#.utf8), context: context)
            return
        }
        processIfReady(context: context)
    }

    private func processIfReady(context: ChannelHandlerContext) {
        let parsed: (request: RawRequest, consumed: Int)?
        do {
            parsed = try HTTPCodec.takeRequest(buffer)
        } catch {
            sendJSON(status: 400, body: Data(#"{"error":"无效 HTTP 请求"}"#.utf8), context: context)
            return
        }
        guard let parsed else { return }
        handling = true
        let req = parsed.request
        let authHeader = req.value("Authorization") ?? ""
        guard authHeader == "Bearer \(token)" else {
            sendJSON(status: 401, body: Data(#"{"error":"Unauthorized"}"#.utf8), context: context)
            return
        }

        let route = req.uri.split(separator: "?", maxSplits: 1).first.map(String.init) ?? req.uri
        let loop = context.eventLoop
        let channel = context.channel
        let reqMethod = req.method
        let reqBody = req.body
        let exec = handler

        Task {
            let result = await exec(route, reqMethod, reqBody)
            loop.execute {
                let encoded = HTTPCodec.encodeResponse(
                    status: result.status,
                    headers: [
                        Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                        Header(name: "Cache-Control", value: "no-store"),
                        Header(name: "Connection", value: "close"),
                    ],
                    body: result.body
                )
                var out = channel.allocator.buffer(capacity: encoded.count)
                out.writeBytes(encoded)
                channel.writeAndFlush(out).whenComplete { _ in
                    channel.close(promise: nil)
                }
            }
        }
    }

    private func sendJSON(status: Int, body: Data, context: ChannelHandlerContext) {
        handling = true
        let encoded = HTTPCodec.encodeResponse(
            status: status,
            headers: [
                Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
        var out = context.channel.allocator.buffer(capacity: encoded.count)
        out.writeBytes(encoded)
        context.writeAndFlush(wrapOutboundOut(out)).whenComplete { _ in
            context.close(promise: nil)
        }
    }
}
