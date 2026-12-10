import Foundation
import XCTest
import zlib
@testable import FlowCore

final class CoreTests: XCTestCase {
    func testPreferredIPv4SkipsLinkLocalAndLoopback() {
        XCTAssertEqual(LANAddress.preferredIPv4(from: ["169.254.224.98", "192.168.18.5"]), "192.168.18.5")
        XCTAssertEqual(LANAddress.preferredIPv4(from: ["127.0.0.1", "10.0.0.8", "169.254.1.1"]), "10.0.0.8")
        // Only a link-local address resolved: still better than nothing.
        XCTAssertEqual(LANAddress.preferredIPv4(from: ["169.254.224.98"]), "169.254.224.98")
        XCTAssertNil(LANAddress.preferredIPv4(from: ["127.0.0.1"]))
        XCTAssertNil(LANAddress.preferredIPv4(from: []))
        XCTAssertTrue(LANAddress.isLoopback("::1"))
        XCTAssertFalse(LANAddress.isLinkLocal("192.168.18.241"))
    }

    func testGlobAndRuleOrder() {
        XCTAssertTrue(RuleEngine.glob("*.example.com", "api.example.com", caseInsensitive: true))
        XCTAssertFalse(RuleEngine.glob("*.example.com", "example.com", caseInsensitive: true))
        XCTAssertTrue(RuleEngine.glob("", "anything", caseInsensitive: true))
        let first = RewriteRule(name: "one", hostPattern: "example.com", responseHeaderSet: [Header(name: "X-One", value: "1")])
        let second = RewriteRule(name: "two", hostPattern: "example.com", responseHeaderSet: [Header(name: "X-One", value: "2")], responseBody: "{\"n\":2}", statusOverride: 201)
        let outcome = RuleEngine.apply(
            rules: [first, second],
            target: .response,
            method: "GET",
            host: "example.com",
            path: "/v1",
            message: HTTPMessage(status: 200, headers: [Header(name: "X-One", value: "0")], body: Data("{}".utf8))
        )
        XCTAssertEqual(outcome.message.value("X-One"), "2")
        XCTAssertEqual(outcome.message.status, 201)
        XCTAssertEqual(String(data: outcome.message.body, encoding: .utf8), "{\"n\":2}")
        XCTAssertTrue(outcome.changed)
    }

    func testDisabledRuleDoesNotBreak() {
        var rule = RewriteRule(hostPattern: "*", breakOnRequest: true)
        rule.enabled = false
        let outcome = RuleEngine.apply(rules: [rule], target: .request, method: "GET", host: "a", path: "/", message: HTTPMessage())
        XCTAssertFalse(outcome.shouldBreak)
    }

    func testContentLengthAndChunked() throws {
        let raw = Data("POST /v1 HTTP/1.1\r\nHost: example.com\r\nContent-Length: 5\r\n\r\nhello".utf8)
        let taken = try HTTPCodec.takeRequest(raw)
        XCTAssertEqual(taken?.request.body, Data("hello".utf8))
        XCTAssertEqual(taken?.consumed, raw.count)

        let chunked = Data("POST /v1 HTTP/1.1\r\nHost: example.com\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n".utf8)
        let chunkedRequest = try HTTPCodec.takeRequest(chunked)
        XCTAssertEqual(chunkedRequest?.request.body, Data("hello".utf8))

        let partial = Data("GET / HTTP/1.1\r\nHost: example.com\r\n".utf8)
        XCTAssertNil(try HTTPCodec.takeRequest(partial))
    }

    func testBasicAuth() {
        let token = Data("flowkit:secret".utf8).base64EncodedString()
        XCTAssertTrue(HTTPCodec.basicMatches(header: "Basic \(token)", username: "flowkit", password: "secret"))
        XCTAssertFalse(HTTPCodec.basicMatches(header: "Basic \(token)", username: "flowkit", password: "other"))
        XCTAssertFalse(HTTPCodec.basicMatches(header: "Bearer \(token)", username: "flowkit", password: "secret"))
    }

    func testGzipDisplay() throws {
        let text = Data("{\"ok\":true}".utf8)
        let compressed = try gzip(text)
        let decoded = BodyCodec.decodeForDisplay(body: compressed, headers: [Header(name: "Content-Encoding", value: "gzip")])
        XCTAssertEqual(decoded.data, text)
    }

    func testCertificateSignsLeaf() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let authority = try CertificateAuthority(directory: directory)
        XCTAssertTrue(try authority.verifyLeaf(host: "example.com"))
        let again = try CertificateAuthority(directory: directory)
        XCTAssertEqual(again.certificateDER, authority.certificateDER)
    }

    func testHARContainsFinalBody() throws {
        let flow = Flow(
            method: "GET",
            scheme: "https",
            host: "example.com",
            port: 443,
            path: "/v1",
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(),
            responseOriginal: HTTPMessage(status: 200, body: Data("old".utf8)),
            responseFinal: HTTPMessage(status: 201, headers: [Header(name: "Content-Type", value: "text/plain")], body: Data("new".utf8)),
            rewritten: true
        )
        let data = try HAR.export(flows: [flow])
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("\"status\" : 201") || json.contains("\"status\" : 201".replacingOccurrences(of: " ", with: "")))
        XCTAssertTrue(json.contains("new"))
        XCTAssertTrue(json.contains("old"))
    }

    private func gzip(_ data: Data) throws -> Data {
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw HTTPError.malformed
        }
        defer { deflateEnd(&stream) }
        return try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw HTTPError.malformed }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            var output = Data()
            let chunk = 1024
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
            defer { buffer.deallocate() }
            while true {
                stream.next_out = buffer
                stream.avail_out = uInt(chunk)
                let status = deflate(&stream, Z_FINISH)
                let produced = chunk - Int(stream.avail_out)
                if produced > 0 { output.append(buffer, count: produced) }
                if status == Z_STREAM_END { return output }
                if status != Z_OK { throw HTTPError.malformed }
            }
        }
    }
}
