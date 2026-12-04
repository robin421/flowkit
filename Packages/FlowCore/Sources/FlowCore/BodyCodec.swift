import Compression
import Foundation
import zlib

public struct DecodedBody: Sendable, Equatable {
    public var data: Data
    public var note: String?
}

public enum BodyCodec {
    public static func decodeForDisplay(body: Data, headers: [Header]) -> DecodedBody {
        guard !body.isEmpty else { return DecodedBody(data: body, note: nil) }
        let encoding = headers.first { $0.name.caseInsensitiveCompare("Content-Encoding") == .orderedSame }?
            .value.lowercased() ?? ""
        if encoding.contains("gzip") {
            if let data = gzip(body) { return DecodedBody(data: data, note: "已解压 gzip") }
            return DecodedBody(data: body, note: "gzip 解压失败，显示原始字节")
        }
        if encoding.contains("deflate") {
            if let data = deflate(body) { return DecodedBody(data: data, note: "已解压 deflate") }
            return DecodedBody(data: body, note: "deflate 解压失败，显示原始字节")
        }
        if encoding.contains("br") {
            if let data = brotli(body) { return DecodedBody(data: data, note: "已解压 brotli") }
            return DecodedBody(data: body, note: "brotli 解压失败，显示原始字节")
        }
        return DecodedBody(data: body, note: nil)
    }

    static func gzip(_ data: Data) -> Data? {
        inflate(data, window: 16 + MAX_WBITS)
    }

    static func deflate(_ data: Data) -> Data? {
        inflate(data, window: -MAX_WBITS) ?? inflate(data, window: MAX_WBITS)
    }

    static func brotli(_ data: Data) -> Data? {
        transform(data, operation: COMPRESSION_STREAM_DECODE, algorithm: COMPRESSION_BROTLI)
    }

    private static func inflate(_ data: Data, window: Int32) -> Data? {
        guard !data.isEmpty else { return Data() }
        var stream = z_stream()
        guard inflateInit2_(&stream, window, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return nil
        }
        defer { inflateEnd(&stream) }
        return data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            var output = Data()
            let chunk = 16 * 1024
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
            defer { buffer.deallocate() }
            while true {
                stream.next_out = buffer
                stream.avail_out = uInt(chunk)
                let status = zlib.inflate(&stream, Z_NO_FLUSH)
                let produced = chunk - Int(stream.avail_out)
                if produced > 0 { output.append(buffer, count: produced) }
                if status == Z_STREAM_END { return output }
                if status != Z_OK { return nil }
            }
        }
    }

    private static func transform(_ data: Data, operation: compression_stream_operation, algorithm: compression_algorithm) -> Data? {
        guard !data.isEmpty else { return Data() }
        let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPointer.deallocate() }
        guard compression_stream_init(streamPointer, operation, algorithm) == COMPRESSION_STATUS_OK else {
            return nil
        }
        defer { compression_stream_destroy(streamPointer) }
        let capacity = 64 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { destination.deallocate() }
        var output = Data()
        let finished: Bool = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            streamPointer.pointee.src_ptr = base
            streamPointer.pointee.src_size = data.count
            while true {
                streamPointer.pointee.dst_ptr = destination
                streamPointer.pointee.dst_size = capacity
                let status = compression_stream_process(streamPointer, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = capacity - streamPointer.pointee.dst_size
                if produced > 0 { output.append(destination, count: produced) }
                if status == COMPRESSION_STATUS_END { return true }
                if status != COMPRESSION_STATUS_OK { return false }
            }
        }
        return finished ? output : nil
    }
}
