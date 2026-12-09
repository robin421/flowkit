import Foundation
import XCTest
@testable import FlowCore

final class FeatureTests: XCTestCase {
    func testOldRuleJSONStillDecodes() throws {
        let json = """
        {"id":"7B4D1A54-2A55-4D35-9F0E-3D8C8B3E9A10","enabled":true,"name":"old","hostPattern":"a.com","pathPattern":"","requestHeaderSet":[],"requestHeaderRemove":[],"responseHeaderSet":[],"responseHeaderRemove":[],"breakOnRequest":true,"breakOnResponse":false}
        """
        let rule = try JSONDecoder().decode(RewriteRule.self, from: Data(json.utf8))
        XCTAssertEqual(rule.kind, .rewrite)
        XCTAssertEqual(rule.hostPattern, "a.com")
        XCTAssertTrue(rule.breakOnRequest)
        XCTAssertTrue(rule.queryParamSet.isEmpty)
        let again = try JSONDecoder().decode(RewriteRule.self, from: JSONEncoder().encode(rule))
        XCTAssertEqual(again, rule)
    }

    func testRegexAndStatusMatching() {
        let rule = RewriteRule(hostPattern: "^api\\.(dev|prod)\\.com$", pathPattern: "^/v\\d+/", useRegex: true)
        XCTAssertTrue(RuleEngine.matches(rule, method: "GET", host: "api.dev.com", path: "/v2/user"))
        XCTAssertFalse(RuleEngine.matches(rule, method: "GET", host: "api.test.com", path: "/v2/user"))
        XCTAssertTrue(RuleEngine.statusMatches("4xx", status: 404))
        XCTAssertFalse(RuleEngine.statusMatches("4xx", status: 500))
        XCTAssertTrue(RuleEngine.statusMatches("", status: nil))
    }

    func testGlobPathIgnoresQuery() {
        let rule = RewriteRule(hostPattern: "*", pathPattern: "/api/user")
        XCTAssertTrue(RuleEngine.matches(rule, method: "GET", host: "x", path: "/api/user?id=1"))
    }

    func testQueryEdit() {
        XCTAssertEqual(RuleEngine.applyQuery("/a?x=1&y=2", set: [Header(name: "x", value: "9")], remove: ["y"]), "/a?x=9")
        XCTAssertEqual(RuleEngine.applyQuery("/a?x=1", set: [], remove: ["x"]), "/a")
    }

    func testRegexBodyReplacement() {
        let replacement = BodyReplacement(find: "\"price\":\\d+", replace: "\"price\":0", regex: true)
        XCTAssertEqual(replacement.apply("{\"price\":199}"), "{\"price\":0}")
    }

    func testMapLocalMissingFile() {
        let rule = RewriteRule(kind: .mapLocal, localFilePath: "/nope.json")
        let decision = RuleEngine.route(rules: [rule], method: "GET", scheme: "https", host: "a", port: 443, path: "/", readFile: { _ in nil })
        guard case .local(let message, _, _) = decision else { return XCTFail() }
        XCTAssertEqual(message.status, 404)
    }

    func testInspectTables() {
        XCTAssertEqual(Inspect.query("/p?a=1&b=two%20words").map(\.value), ["1", "two words"])
        let request = HTTPMessage(headers: [Header(name: "Cookie", value: "sid=abc; theme=dark")])
        XCTAssertEqual(Inspect.requestCookies(request).map(\.name), ["sid", "theme"])
        let form = HTTPMessage(headers: [Header(name: "Content-Type", value: "application/x-www-form-urlencoded")], body: Data("a=1&b=x+y".utf8))
        XCTAssertEqual(Inspect.form(form).map(\.value), ["1", "x y"])
        let node = JSONNode.parse(Data("{\"a\":[1,true,null]}".utf8))
        XCTAssertEqual(node?.children?.first?.children?.count, 3)
    }

    func testCurlExport() {
        let text = CodeExport.render(.curl, method: "POST", url: "https://a.com/x", headers: [Header(name: "Host", value: "a.com"), Header(name: "X-Q", value: "it's")], body: Data("{}".utf8))
        XCTAssertTrue(text.contains("-X POST"))
        XCTAssertTrue(text.contains("'X-Q: it'\\''s'"))
        XCTAssertFalse(text.contains("Host:"))
        XCTAssertTrue(text.contains("--data-raw '{}'"))
    }

    func testHARRoundTripAndArchive() throws {
        var flow = Flow(
            method: "POST", scheme: "https", host: "example.com", port: 443, path: "/v1?a=1",
            phase: .complete,
            requestOriginal: HTTPMessage(headers: [Header(name: "Content-Type", value: "application/json")], body: Data("{\"x\":1}".utf8)),
            requestFinal: HTTPMessage(headers: [Header(name: "Content-Type", value: "application/json")], body: Data("{\"x\":2}".utf8)),
            responseOriginal: HTTPMessage(status: 200, body: Data([0xFF, 0x00, 0x01])),
            responseFinal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "image/png")], body: Data([0xFF, 0x00, 0x01])),
            rewritten: true
        )
        flow.endedAt = flow.startedAt.addingTimeInterval(0.25)
        let imported = try HAR.import(data: HAR.export(flows: [flow]))
        XCTAssertEqual(imported.count, 1)
        XCTAssertEqual(imported[0].id, flow.id)
        XCTAssertEqual(imported[0].path, "/v1?a=1")
        XCTAssertEqual(imported[0].responseFinal?.body, Data([0xFF, 0x00, 0x01]))
        XCTAssertEqual(imported[0].requestOriginal.body, Data("{\"x\":1}".utf8))
        XCTAssertTrue(imported[0].rewritten)

        let archive = try SessionArchive(flows: [flow]).encoded()
        let loaded = try SessionArchive.load(archive)
        XCTAssertEqual(loaded.first?.requestFinal, flow.requestFinal)
        XCTAssertEqual(loaded.first?.kind, .image)
    }

    func testKindClassification() {
        let json = Flow(method: "GET", scheme: "https", host: "a", port: 443, path: "/x",
                        requestOriginal: HTTPMessage(), requestFinal: HTTPMessage(),
                        responseOriginal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "application/json; charset=utf-8")]))
        XCTAssertEqual(json.kind, .json)
        let script = Flow(method: "GET", scheme: "https", host: "a", port: 443, path: "/app.js?v=3",
                          requestOriginal: HTTPMessage(), requestFinal: HTTPMessage())
        XCTAssertEqual(script.kind, .script)
    }
}
