import Foundation

/// Flowkit's own session file (.flowkit): lossless, keeps originals, notes and timing.
public struct SessionArchive: Codable, Sendable {
    public static let fileExtension = "flowkit"
    public static let currentVersion = 1

    public var version: Int
    public var savedAt: Date
    public var flows: [Flow]

    public init(flows: [Flow], savedAt: Date = Date()) {
        self.version = Self.currentVersion
        self.savedAt = savedAt
        self.flows = flows.map { flow in
            var copy = flow
            if copy.phase == .waitingBreakpoint || copy.phase == .active {
                copy.phase = copy.responseOriginal == nil ? .failed : .complete
            }
            copy.breakpoint = nil
            return copy
        }
    }

    public func encoded() throws -> Data {
        let encoder = LiveCoding.encoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> SessionArchive {
        try LiveCoding.decoder().decode(SessionArchive.self, from: data)
    }

    /// Opens either a .flowkit archive or a HAR file.
    public static func load(_ data: Data) throws -> [Flow] {
        if let archive = try? decode(data) { return archive.flows }
        return try HAR.import(data: data)
    }
}
