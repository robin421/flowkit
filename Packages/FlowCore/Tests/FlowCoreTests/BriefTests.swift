import Foundation
import XCTest
@testable import FlowCore

final class BriefTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testBriefRanksSignedCheckinFirstAndRedacts() throws {
        let now = Int(Date().timeIntervalSince1970)
        let flows = [
            checkin(at: 10, sign: "0f2c9a7be41d3f8a6c5b2e19d07a4f61", time: now - 30),
            json(at: 11, host: "api.smzdm.com", path: "/v1/feed?page=1", body: #"{"rows":[{"title":"a"}]}"#),
            image(at: 12),
            json(at: 13, host: "pangolin-sdk-toutiao.com", path: "/api/ad/union/sdk/get_ads", body: #"{"ads":[]}"#),
            checkin(at: 14, sign: "9b1e77c0d2a64f5e8a3c1d0f2b6e4a79", time: now),
        ]
        let recording = RecordingSession(name: "自动签到任务", appName: "什么值得买", goal: .checkin, startedAt: start, endedAt: start.addingTimeInterval(60))

        let brief = TrafficAnalyzer.buildBrief(flows: flows, recording: recording)

        XCTAssertEqual(brief.appName, "什么值得买")
        XCTAssertEqual(brief.totalFlows, 5)
        let top = try XCTUnwrap(brief.candidates.first)
        XCTAssertEqual(top.path, "/checkin")
        XCTAssertEqual(top.method, "POST")
        XCTAssertEqual(top.count, 2)
        XCTAssertEqual(top.flowIDs.count, 2)
        XCTAssertEqual(top.bodyFormat, "form")
        XCTAssertEqual(top.bodyKeys, ["f", "sign", "time", "v"])
        XCTAssertEqual(top.params["f"], "iphone")
        XCTAssertTrue(top.params["sign"]?.hasPrefix("<REDACTED") == true, "sign must not reach the AI")
        XCTAssertEqual(top.cookieNames, ["sess", "smzdm_id"])
        XCTAssertNil(top.headers["Cookie"])
        XCTAssertTrue(top.signals.contains { $0.contains("sign") && $0.contains("签名") && $0.contains("每次请求都不同") }, "\(top.signals)")
        XCTAssertTrue(top.signals.contains { $0.contains("time") && $0.contains("秒级时间戳") }, "\(top.signals)")
        XCTAssertTrue(top.signals.contains { $0.contains("Cookie") })
        XCTAssertTrue(brief.notes.contains { $0.contains("不要上网搜索") })
        XCTAssertFalse(brief.candidates.contains { $0.path.hasSuffix(".png") }, "images are never candidates")

        // Nothing secret leaves in the encoded answer.
        let encoded = String(decoding: try JSONEncoder().encode(brief), as: UTF8.self)
        for secret in ["cookie-secret", "id-secret", "token-secret", "0f2c9a7be41d3f8a6c5b2e19d07a4f61"] {
            XCTAssertFalse(encoded.contains(secret), "leaked \(secret)")
        }
        XCTAssertTrue(top.responsePreview?.contains("签到成功") == true)
    }

    func testBriefFallsBackToJSONWhenNoCheckinFound() {
        let flows = [json(at: 1, host: "api.example.com", path: "/v1/profile", body: #"{"name":"x"}"#)]
        let recording = RecordingSession(name: "签到", goal: .checkin, startedAt: start)
        let brief = TrafficAnalyzer.buildBrief(flows: flows, recording: recording)
        XCTAssertEqual(brief.candidates.map(\.path), ["/v1/profile"])
        XCTAssertTrue(brief.notes.contains { $0.contains("没找到明显的签到接口") })
    }

    func testBriefIsFarSmallerThanListingEverything() throws {
        let flows = DemoSession.flows(now: start)
        let recording = RecordingSession(name: "演示", goal: .checkin, startedAt: start.addingTimeInterval(-86_400))
        let scoped = flows.filter { $0.method != "CONNECT" }

        let pretty = JSONEncoder()
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        let oldDomains = try pretty.encode(TrafficAnalyzer.summarizeDomains(flows: scoped, limit: 100))
        let oldFlows = try pretty.encode(scoped.prefix(100).map { FlowHeadline(flow: $0, redacted: true) })
        let oldSize = oldDomains.count + oldFlows.count

        let brief = TrafficAnalyzer.buildBrief(flows: flows, recording: recording)
        let raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(brief))
        let newSize = try JSONSerialization.data(withJSONObject: CompactJSON.prune(raw)).count

        print("brief size: \(newSize) B for \(scoped.count) flows; listing domains + flows: \(oldSize) B")
        XCTAssertLessThan(newSize, oldSize, "brief \(newSize) B vs old \(oldSize) B")
    }

    func testCompactJSONDropsNullsAndNestedEmpties() throws {
        let missing: Int? = nil
        let input: [String: Any] = [
            "bundles": [Any](),
            "gone": NSNull(),
            "optional": missing as Any,
            "nested": ["blank": "", "kept": 1, "none": [Any](), "deep": ["x": NSNull()]],
            "rows": [["id": "a", "error": NSNull(), "tags": [Any]()]],
        ]
        let pruned = try XCTUnwrap(CompactJSON.prune(input) as? [String: Any])
        XCTAssertEqual(Set(pruned.keys), ["bundles", "nested", "rows"], "an empty list right under the top is the answer itself")
        let nested = try XCTUnwrap(pruned["nested"] as? [String: Any])
        XCTAssertEqual(Set(nested.keys), ["kept"])
        let rows = try XCTUnwrap(pruned["rows"] as? [[String: Any]])
        XCTAssertEqual(Set(rows[0].keys), ["id"])
    }

    func testTaskFetchIsRecordedAndAnswersWithMock() {
        let script = """
        $task.fetch({ url: "https://user-api.smzdm.com/checkin", method: "post", headers: { Cookie: $prefs.valueForKey("ck") || "" }, body: "f=1" })
          .then(function (resp) { $notify("签到", "", resp.statusCode + " " + resp.body); $done(); });
        """
        let result = QXScriptEngine.run(
            script: script,
            phase: .requestHeader,
            url: "https://user-api.smzdm.com/checkin",
            method: "POST",
            requestHeaders: [],
            requestBody: "",
            initialPrefs: ["ck": "sess=1"],
            mockFetchBody: #"{"error_msg":"签到成功"}"#
        )
        XCTAssertTrue(result.ok, result.error ?? "")
        XCTAssertTrue(result.doneCalled, "the promise must settle before the run returns")
        XCTAssertEqual(result.fetchCalls, [QXFetchCall(url: "https://user-api.smzdm.com/checkin", method: "POST", headerNames: ["Cookie"], bodyLength: 3)])
        XCTAssertEqual(result.notifications.first?.message, #"200 {"error_msg":"签到成功"}"#)
    }

    func testAssistantPromptStatesBriefAndSignaturePolicy() {
        let id = UUID()
        let text = AssistantPrompt.workflow(goal: .checkin, appName: "什么值得买", recordingID: id, recordingName: "自动签到任务 23:12")
        XCTAssertTrue(text.contains("「什么值得买」"))
        XCTAssertTrue(text.contains("flowkit_get_recording_brief(recording_id: \"\(id.uuidString)\")"))
        XCTAssertTrue(text.contains("不要上网搜索或逆向"))
        XCTAssertTrue(AssistantPrompt.workflow(goal: .adblock, appName: nil, recordingID: nil).contains("「这个 App」"))
    }

    // MARK: - Fixtures

    private func checkin(at offset: TimeInterval, sign: String, time: Int) -> Flow {
        let body = "f=iphone&sign=\(sign)&time=\(time)&v=10.4.0"
        return Flow(
            startedAt: start.addingTimeInterval(offset),
            endedAt: start.addingTimeInterval(offset + 0.2),
            method: "POST",
            scheme: "https",
            host: "user-api.smzdm.com",
            port: 443,
            path: "/checkin",
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(
                headers: [
                    Header(name: "Content-Type", value: "application/x-www-form-urlencoded"),
                    Header(name: "Cookie", value: "sess=cookie-secret; smzdm_id=id-secret"),
                    Header(name: "User-Agent", value: "smzdm 10.4.0 rv:150 (iPhone; iOS 18.0)"),
                ],
                body: Data(body.utf8)
            ),
            responseOriginal: HTTPMessage(
                status: 200,
                headers: [Header(name: "Content-Type", value: "application/json")],
                body: Data(#"{"error_code":"0","error_msg":"签到成功","data":{"token":"token-secret","continue_checkin_days":3}}"#.utf8)
            )
        )
    }

    private func json(at offset: TimeInterval, host: String, path: String, body: String) -> Flow {
        Flow(
            startedAt: start.addingTimeInterval(offset),
            endedAt: start.addingTimeInterval(offset + 0.1),
            method: "GET",
            scheme: "https",
            host: host,
            port: 443,
            path: path,
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(),
            responseOriginal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "application/json")], body: Data(body.utf8))
        )
    }

    private func image(at offset: TimeInterval) -> Flow {
        Flow(
            startedAt: start.addingTimeInterval(offset),
            endedAt: start.addingTimeInterval(offset + 0.1),
            method: "GET",
            scheme: "https",
            host: "y.zdmimg.com",
            port: 443,
            path: "/checkin/banner.png",
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(),
            responseOriginal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "image/png")], body: Data([0x89, 0x50]))
        )
    }
}
