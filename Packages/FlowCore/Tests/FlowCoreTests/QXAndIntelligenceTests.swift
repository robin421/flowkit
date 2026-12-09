import XCTest
@testable import FlowCore

final class QXAndIntelligenceTests: XCTestCase {
    func testRedactionPreservesStructureAndHidesCredentials() {
        let headers = [
            Header(name: "Authorization", value: "Bearer secret_token_1234567890abcdef"),
            Header(name: "Cookie", value: "uid=987654; session_id=abcdef123456; theme=dark"),
            Header(name: "User-Agent", value: "DemoApp/1.0"),
        ]
        let redacted = TrafficRedactor.redactHeaders(headers)
        XCTAssertTrue(redacted[0].value.hasPrefix("Bearer <REDACTED:len="))
        XCTAssertFalse(redacted[0].value.contains("secret_token"))
        XCTAssertTrue(redacted[1].value.contains("uid"))
        XCTAssertTrue(redacted[1].value.contains("session_id"))
        XCTAssertFalse(redacted[1].value.contains("987654"))
        XCTAssertEqual(redacted[2].value, "DemoApp/1.0")

        let url = TrafficRedactor.redactURL("https://api.demo.com/v1/checkin?token=abc123456&page=1&phone=13800138000")
        XCTAssertTrue(url.contains("page=1"))
        XCTAssertFalse(url.contains("abc123456"))
        XCTAssertFalse(url.contains("13800138000"))

        let json = #"{"user":{"name":"Lin","access_token":"tok_super_secret","mobile":"13912345678"},"items":[1,2]}"#
        let sanitized = TrafficRedactor.redactBodyText(json, contentType: "application/json")
        XCTAssertTrue(sanitized.contains("\"name\" : \"Lin\""))
        XCTAssertTrue(sanitized.contains("<REDACTED:"))
        XCTAssertFalse(sanitized.contains("tok_super_secret"))
        XCTAssertFalse(sanitized.contains("13912345678"))

        let badScript = #"const headers = { "Authorization": "Bearer super_long_hardcoded_secret_token_999" };"#
        XCTAssertFalse(TrafficRedactor.scanScriptForHardcodedSecrets(badScript).isEmpty)

        let goodScript = #"const headers = { "Authorization": $prefs.valueForKey("demo_auth") };"#
        XCTAssertTrue(TrafficRedactor.scanScriptForHardcodedSecrets(goodScript).isEmpty)
    }

    func testQXScriptEngineModifiesResponseAndCapturesPrefs() {
        let rewriteJS = """
        let obj = JSON.parse($response.body);
        obj.ads = [];
        obj.banner = null;
        console.log("removed ads");
        $done({ body: JSON.stringify(obj) });
        """
        XCTAssertNil(QXScriptEngine.validateSyntax(rewriteJS))

        let result = QXScriptEngine.run(
            script: rewriteJS,
            phase: .responseBody,
            url: "https://api.example.com/v1/feed",
            method: "GET",
            requestHeaders: [Header(name: "Host", value: "api.example.com")],
            requestBody: "",
            responseStatus: 200,
            responseHeaders: [Header(name: "Content-Type", value: "application/json")],
            responseBody: #"{"ads":[{"id":1}],"banner":"promo","feed":["ok"]}"#
        )
        XCTAssertTrue(result.ok)
        XCTAssertTrue(result.doneCalled)
        XCTAssertEqual(result.consoleLogs, ["removed ads"])
        let modified = result.modifiedBody ?? ""
        XCTAssertTrue(modified.contains("\"ads\":[]"))
        XCTAssertTrue(modified.contains("\"feed\":[\"ok\"]"))

        let captureJS = """
        const ck = $request.headers["Cookie"] || $request.headers["cookie"];
        if (ck) {
          $prefs.setValueForKey(ck, "demo_checkin_cookie");
          $notify("签到工具", "Cookie 获取成功", "已保存");
        }
        $done({});
        """
        let cap = QXScriptEngine.run(
            script: captureJS,
            phase: .requestHeader,
            url: "https://api.example.com/v1/checkin",
            method: "POST",
            requestHeaders: [Header(name: "Cookie", value: "sid=test123")],
            requestBody: ""
        )
        XCTAssertTrue(cap.ok)
        XCTAssertEqual(cap.prefsWrites["demo_checkin_cookie"], "sid=test123")
        XCTAssertEqual(cap.notifications.first?.subtitle, "Cookie 获取成功")

        XCTAssertNotNil(QXScriptEngine.validateSyntax("function broken( {"))
    }

    func testQXBundleValidationExportAndTrialCompilation() throws {
        let bundle = QXRuleBundle(
            name: "测试App去广告",
            category: .adblock,
            summary: "拦截开屏广告并清理信息流广告字段",
            filters: [
                QXFilterRule(matchType: .hostSuffix, pattern: "pangolin-sdk-toutiao.com", policy: .reject, reason: "穿山甲广告 SDK"),
                QXFilterRule(matchType: .hostSuffix, pattern: "openai.com", policy: .proxy, reason: "海外服务走代理"),
            ],
            rewrites: [
                QXRewriteRule(urlRegex: #"^https?://api\.demo\.app/v1/splash"#, action: .rejectDict, reason: "拦截开屏广告返回空 JSON"),
                QXRewriteRule(urlRegex: #"^https?://api\.demo\.app/v1/feed"#, action: .scriptResponseBody, scriptFilename: "demo_feed.js", reason: "移除广告卡片"),
            ],
            hostnames: [],
            scripts: [
                QXScriptFile(
                    filename: "demo_feed.js",
                    kind: .responseRewrite,
                    content: #"let d = JSON.parse($response.body); d.ads = []; $done({ body: JSON.stringify(d) });"#,
                    description: "去信息流广告"
                )
            ],
            tasks: []
        )

        let report = QXValidator.validate(bundle)
        XCTAssertTrue(report.valid, "Expected valid bundle, got errors: \(report.errors)")
        XCTAssertTrue(report.resolvedHostnames.contains("api.demo.app"))

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("flowkit-qx-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let export = try QXExporter.export(
            bundle: bundle,
            policyMapping: QXPolicyMapping(proxyPolicy: "Proxy", directPolicy: "DIRECT", rejectPolicy: "REJECT"),
            writeScripts: true,
            customScriptsDirectory: tempDir,
            resourceHost: "127.0.0.1",
            resourcePort: 8899
        )

        XCTAssertTrue(export.filterListText.contains("host-suffix, pangolin-sdk-toutiao.com, REJECT"))
        XCTAssertTrue(export.filterListText.contains("host-suffix, openai.com, Proxy"))
        XCTAssertTrue(export.rewriteSnippetText.contains("hostname = api.demo.app"))
        XCTAssertTrue(export.rewriteSnippetText.contains("url reject-dict"))
        XCTAssertTrue(export.rewriteSnippetText.contains("url script-response-body flowkit_demo_feed.js"))
        XCTAssertEqual(export.writtenScriptPaths.count, 1)
        XCTAssertTrue(export.writtenScriptPaths[0].hasSuffix("/flowkit_demo_feed.js"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.writtenScriptPaths[0]))
        XCTAssertNotNil(export.addResourceURL)
        XCTAssertTrue(export.addResourceURL?.hasPrefix("quantumult-x:///add-resource?remote-resource=") == true)

        let trialRules = QXExporter.compileTrialRules(for: bundle)
        let rejectDecision = RuleEngine.route(
            rules: trialRules,
            method: "GET",
            scheme: "https",
            host: "api.demo.app",
            port: 443,
            path: "/v1/splash?platform=ios"
        )
        if case .local(let msg, _, let matchedID) = rejectDecision {
            XCTAssertEqual(msg.status, 200)
            XCTAssertEqual(String(data: msg.body, encoding: .utf8), "{}")
            XCTAssertEqual(matchedID, bundle.id)
        } else {
            XCTFail("Expected local reject-dict decision")
        }

        let feedInput = HTTPMessage(
            status: 200,
            headers: [Header(name: "Content-Type", value: "application/json")],
            body: Data(#"{"ads":[1,2],"posts":["hello"]}"#.utf8)
        )
        let rewriteOutcome = RuleEngine.apply(
            rules: trialRules,
            target: .response,
            method: "GET",
            host: "api.demo.app",
            path: "/v1/feed",
            url: "https://api.demo.app/v1/feed",
            message: feedInput
        )
        XCTAssertTrue(rewriteOutcome.changed)
        XCTAssertEqual(rewriteOutcome.matchedBundleIDs, [bundle.id])
        let outText = String(data: rewriteOutcome.message.body, encoding: .utf8) ?? ""
        XCTAssertTrue(outText.contains("\"ads\":[]"))
        XCTAssertTrue(outText.contains("\"posts\":[\"hello\"]"))
    }

    func testTrafficAnalyzerTagsAdsCheckinAndRouting() {
        let now = Date()
        let adFlow = Flow(
            startedAt: now,
            endedAt: now.addingTimeInterval(0.05),
            method: "POST",
            scheme: "https",
            host: "api-access.pangolin-sdk-toutiao.com",
            port: 443,
            path: "/api/ad/union/sdk/get_ads/",
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(),
            responseFinal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "application/json")], body: Data("{}".utf8))
        )
        let checkinFlow = Flow(
            startedAt: now.addingTimeInterval(0.2),
            endedAt: now.addingTimeInterval(0.4),
            method: "POST",
            scheme: "https",
            host: "api.myapp.cn",
            port: 443,
            path: "/v1/user/daily_checkin",
            phase: .complete,
            requestOriginal: HTTPMessage(),
            requestFinal: HTTPMessage(),
            responseFinal: HTTPMessage(status: 200, headers: [Header(name: "Content-Type", value: "application/json")], body: Data(#"{"ok":true}"#.utf8))
        )

        let session = RecordingSession(name: "测试录制", goal: .adblock, startedAt: now.addingTimeInterval(-1), endedAt: now.addingTimeInterval(5))
        let digest = TrafficAnalyzer.buildDigest(flows: [adFlow, checkinFlow], recording: session)
        XCTAssertEqual(digest.totalFlows, 2)
        XCTAssertEqual(digest.uniqueDomains, 2)
        XCTAssertTrue(digest.suspiciousAdDomains.contains("api-access.pangolin-sdk-toutiao.com"))
        XCTAssertEqual(digest.checkinCandidates.count, 1)
        XCTAssertEqual(digest.checkinCandidates.first?.host, "api.myapp.cn")
    }

    func testProxyServesHostedQXBundleSnippet() async throws {
        let caDir = FileManager.default.temporaryDirectory.appendingPathComponent("flowkit-ca-qx-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: caDir) }
        let ca = try CertificateAuthority(directory: caDir)
        let server = try await ProxyServer.start(
            configuration: ProxyConfiguration(host: "127.0.0.1", port: 0),
            authority: ca
        )
        defer { Task { await server.stop() } }

        let bundle = QXRuleBundle(
            name: "青藤/牵手/喜马拉雅分流",
            category: .routing,
            summary: "Hosted test",
            filters: [
                QXFilterRule(matchType: .hostSuffix, pattern: "ximalaya.com", policy: .direct, reason: "喜马拉雅直连"),
                QXFilterRule(matchType: .hostSuffix, pattern: "openai.com", policy: .proxy, reason: "海外服务走代理"),
                QXFilterRule(matchType: .hostSuffix, pattern: "gdt.qq.com", policy: .reject, reason: "广点通广告拦截"),
            ],
            rewrites: [
                QXRewriteRule(urlRegex: #"^https?://ads\.example\.org/splash"#, action: .reject200, reason: "Block splash")
            ]
        )
        server.update(qxBundles: [bundle])

        let snippetURL = URL(string: "http://127.0.0.1:\(server.port)/qx/bundle/\(bundle.id.uuidString)/rewrite.snippet")!
        let (data, response) = try await URLSession.shared.data(from: snippetURL)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 200)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("hostname = ads.example.org"))
        XCTAssertTrue(text.contains("url reject-200"))

        let directURL = URL(string: "http://127.0.0.1:\(server.port)/qx/bundle/\(bundle.id.uuidString)/filter-direct.list")!
        let (directData, directResp) = try await URLSession.shared.data(from: directURL)
        XCTAssertEqual((directResp as? HTTPURLResponse)?.statusCode, 200)
        let directText = String(data: directData, encoding: .utf8) ?? ""
        XCTAssertTrue(directText.contains("host-suffix, ximalaya.com, direct"))
        XCTAssertFalse(directText.contains("gdt.qq.com"))
        XCTAssertFalse(directText.contains("openai.com"))

        let rejectURL = URL(string: "http://127.0.0.1:\(server.port)/qx/bundle/\(bundle.id.uuidString)/filter-reject.list")!
        let (rejectData, rejectResp) = try await URLSession.shared.data(from: rejectURL)
        XCTAssertEqual((rejectResp as? HTTPURLResponse)?.statusCode, 200)
        let rejectText = String(data: rejectData, encoding: .utf8) ?? ""
        XCTAssertTrue(rejectText.contains("host-suffix, gdt.qq.com, reject"))
        XCTAssertFalse(rejectText.contains("ximalaya.com"))

        let importURL = URL(string: "http://127.0.0.1:\(server.port)/qx/import/\(bundle.id.uuidString)")!
        let (importData, importResp) = try await URLSession.shared.data(from: importURL)
        XCTAssertEqual((importResp as? HTTPURLResponse)?.statusCode, 200)
        let importHTML = String(data: importData, encoding: .utf8) ?? ""
        XCTAssertTrue(importHTML.contains("quantumult-x:///add-resource?remote-resource="))
        XCTAssertTrue(importHTML.contains("一键添加到 Quantumult X"))
        XCTAssertTrue(importHTML.contains("仅导入直连 / 代理分流"))

        let listURL = URL(string: "http://127.0.0.1:\(server.port)/qx/bundles.json")!
        let (listData, listResp) = try await URLSession.shared.data(from: listURL)
        XCTAssertEqual((listResp as? HTTPURLResponse)?.statusCode, 200)
        let listText = String(data: listData, encoding: .utf8) ?? ""
        XCTAssertTrue(listText.contains(bundle.id.uuidString))
        XCTAssertTrue(listText.contains("mobileImportURL"))
        XCTAssertTrue(listText.contains("addResourceURL"))
    }

    func testAddResourceURLUsesOfflineCacheAndForcePolicyAndExcludesTaskLocal() throws {
        let bundle = QXRuleBundle(
            name: "青藤/牵手/喜马拉雅,测试",
            category: .mixed,
            summary: "Mixed test",
            filters: [
                QXFilterRule(matchType: .hostSuffix, pattern: "ximalaya.com", policy: .direct, reason: "直连"),
                QXFilterRule(matchType: .hostSuffix, pattern: "gdt.qq.com", policy: .reject, reason: "去广告"),
            ],
            rewrites: [
                QXRewriteRule(urlRegex: #"^https?://api\.demo\.app/ad"#, action: .rejectDict, reason: "拦截"),
            ],
            scripts: [
                QXScriptFile(filename: "demo_checkin.js", kind: .checkinTask, content: "$done();", description: "签到"),
            ],
            tasks: [
                QXTaskRule(cron: "0 8 * * *", scriptFilename: "demo_checkin.js", tag: "每日签到"),
            ]
        )

        let url = try XCTUnwrap(QXExporter.buildAddResourceURL(
            bundle: bundle,
            hostAddress: "192.168.1.10",
            port: 8899,
            policyMapping: QXPolicyMapping(proxyPolicy: "Proxy", directPolicy: "direct", rejectPolicy: "reject")
        ))
        let prefix = "quantumult-x:///add-resource?remote-resource="
        XCTAssertTrue(url.hasPrefix(prefix))
        let encoded = String(url.dropFirst(prefix.count))
        let decoded = try XCTUnwrap(encoded.removingPercentEncoding)
        XCTAssertTrue(decoded.contains("update-interval=-1"))
        XCTAssertTrue(decoded.contains("opt-parser=false"))
        XCTAssertTrue(decoded.contains("force-policy=direct"))
        XCTAssertTrue(decoded.contains("force-policy=reject"))
        XCTAssertTrue(decoded.contains("filter-direct.list"))
        XCTAssertTrue(decoded.contains("filter-reject.list"))
        XCTAssertFalse(decoded.contains("task_local"))
        XCTAssertFalse(decoded.contains("update-interval=86400"))

        let routingOnly = try XCTUnwrap(QXExporter.buildAddResourceURL(
            bundle: bundle,
            hostAddress: "192.168.1.10",
            port: 8899,
            includeReject: false
        ))
        let decodedRoutingOnly = try XCTUnwrap(String(routingOnly.dropFirst(prefix.count)).removingPercentEncoding)
        XCTAssertTrue(decodedRoutingOnly.contains("filter-direct.list"))
        XCTAssertFalse(decodedRoutingOnly.contains("filter-reject.list"))
    }

    func testTrafficAnalyzerOptionalExcludeAdsAndTrackers() {
        let now = Date()
        let hosts = [
            "adse.ximalaya.com",
            "gdtimg.com",
            "cnlogs.umeng.com",
            "app-analytics-services.com",
            "ca.iadsdk.apple.com",
            "afunapp.com",
            "api.ximalaya.com",
        ]
        let flows = hosts.map { h in
            Flow(
                startedAt: now,
                endedAt: now.addingTimeInterval(0.05),
                method: "GET",
                scheme: "https",
                host: h,
                port: 443,
                path: "/v1/data",
                phase: .complete,
                requestOriginal: HTTPMessage(),
                requestFinal: HTTPMessage(),
                responseFinal: HTTPMessage(status: 200, headers: [], body: Data())
            )
        }
        let all = TrafficAnalyzer.summarizeDomains(flows: flows, limit: 20, excludeAdsAndTrackers: false)
        XCTAssertEqual(all.count, 7)
        let clean = TrafficAnalyzer.summarizeDomains(flows: flows, limit: 20, excludeAdsAndTrackers: true)
        XCTAssertEqual(Set(clean.map(\.host)), Set(["afunapp.com", "api.ximalaya.com"]))
    }

    func testLocalControlServerEnforcesBearerAuthAndRespondsJSON() async throws {
        let bridgeFile = FileManager.default.temporaryDirectory.appendingPathComponent("flowkit-bridge-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: bridgeFile) }

        let server = try await LocalControlServer.start(port: 0, bridgeFileURL: bridgeFile) { path, _, body in
            let text = String(data: body, encoding: .utf8) ?? ""
            let resp = #"{"ok":true,"path":"\#(path)","echoLen":\#(text.count)}"#
            return (200, Data(resp.utf8))
        }
        defer { Task { await server.stop() } }

        let loaded = try XCTUnwrap(MCPBridgeInfo.load(from: bridgeFile))
        XCTAssertEqual(loaded.port, server.port)
        XCTAssertEqual(loaded.token, server.token)

        let url = URL(string: "http://127.0.0.1:\(server.port)/api/ping")!
        var unauth = URLRequest(url: url)
        unauth.httpMethod = "POST"
        unauth.httpBody = Data("{}".utf8)
        let (_, r1) = try await URLSession.shared.data(for: unauth)
        XCTAssertEqual((r1 as? HTTPURLResponse)?.statusCode, 401)

        var authed = URLRequest(url: url)
        authed.httpMethod = "POST"
        authed.setValue("Bearer \(loaded.token)", forHTTPHeaderField: "Authorization")
        authed.httpBody = Data(#"{"hello":"mcp"}"#.utf8)
        let (data2, r2) = try await URLSession.shared.data(for: authed)
        XCTAssertEqual((r2 as? HTTPURLResponse)?.statusCode, 200)
        let s2 = String(data: data2, encoding: .utf8) ?? ""
        XCTAssertTrue(s2.contains(#""path":"/api/ping""#))
        XCTAssertTrue(s2.contains(#""echoLen":15"#))
    }
}
