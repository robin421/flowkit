import Foundation

/// Offline sample traffic for UI previews and screenshots. Never touches the network.
public enum DemoSession {
    public static func flows(now: Date = Date()) -> [Flow] {
        var result: [Flow] = []
        func add(
            _ method: String, _ host: String, _ path: String, status: Int, type: String, body: String,
            ms: Double, request: String = "", requestType: String? = nil, rewritten: Bool = false,
            mapped: String? = nil, phase: FlowPhase = .complete, offset: Double
        ) {
            var requestHeaders = [
                Header(name: "Host", value: host),
                Header(name: "User-Agent", value: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15"),
                Header(name: "Accept", value: type.contains("json") ? "application/json" : "*/*"),
                Header(name: "Cookie", value: "sid=8f2c1e; theme=dark; ab=b"),
            ]
            if let requestType { requestHeaders.append(Header(name: "Content-Type", value: requestType)) }
            let requestMessage = HTTPMessage(headers: requestHeaders, body: Data(request.utf8))
            let responseMessage = HTTPMessage(
                status: status,
                headers: [
                    Header(name: "Content-Type", value: type),
                    Header(name: "Content-Length", value: String(body.utf8.count)),
                    Header(name: "Cache-Control", value: "no-cache"),
                    Header(name: "Set-Cookie", value: "sid=8f2c1e; Path=/; HttpOnly; Secure"),
                    Header(name: "Server", value: "nginx"),
                ],
                body: Data(body.utf8)
            )
            var original = responseMessage
            if rewritten {
                original.body = Data(body.replacingOccurrences(of: "true", with: "false").utf8)
            }
            let started = now.addingTimeInterval(-offset)
            var flow = Flow(
                method: method, scheme: "https", host: host, port: 443, path: path,
                phase: phase,
                requestOriginal: requestMessage, requestFinal: requestMessage,
                responseOriginal: phase == .complete ? original : nil,
                responseFinal: phase == .complete ? responseMessage : nil,
                rewritten: rewritten, mappedNote: mapped,
                timing: FlowTiming(connectMs: ms * 0.2, waitMs: ms * 0.6, receiveMs: ms * 0.2)
            )
            flow.startedAt = started
            flow.endedAt = phase == .complete ? started.addingTimeInterval(ms / 1000) : nil
            if phase == .failed {
                flow.endedAt = started.addingTimeInterval(ms / 1000)
                flow.error = "上游连接失败：连接超时"
            }
            result.append(flow)
        }
        let profile = """
        {"id":10086,"name":"Lin","vip":true,"plan":{"tier":"pro","expires":"2027-01-01"},"tags":["beta","ios"],"quota":{"used":12,"total":100}}
        """
        add("GET", "api.shop.dev", "/v1/user/profile?lang=zh&debug=0", status: 200, type: "application/json; charset=utf-8", body: profile, ms: 182, rewritten: true, offset: 2)
        add("POST", "api.shop.dev", "/v1/cart/items", status: 201, type: "application/json", body: "{\"ok\":true,\"count\":3}", ms: 240, request: "{\"sku\":\"A-1001\",\"qty\":1}", requestType: "application/json", offset: 4)
        add("GET", "api.shop.dev", "/v1/feed?page=2&size=20", status: 200, type: "application/json", body: "{\"items\":[{\"id\":1,\"title\":\"新品\"},{\"id\":2,\"title\":\"秒杀\"}],\"next\":3}", ms: 96, mapped: "Map Local · feed.json", offset: 6)
        add("POST", "auth.shop.dev", "/oauth/token", status: 401, type: "application/json", body: "{\"error\":\"invalid_grant\"}", ms: 310, request: "grant_type=password&username=lin&password=%2A%2A%2A", requestType: "application/x-www-form-urlencoded", offset: 9)
        add("GET", "www.shop.dev", "/", status: 200, type: "text/html; charset=utf-8", body: "<!doctype html><html><head><title>Shop</title></head><body><h1>Hello</h1></body></html>", ms: 420, offset: 12)
        add("GET", "cdn.shop.dev", "/static/app.3f9a.js", status: 200, type: "application/javascript", body: "console.log('app ready');", ms: 64, offset: 12.5)
        add("GET", "cdn.shop.dev", "/static/app.3f9a.css", status: 200, type: "text/css", body: "body{font-family:-apple-system}", ms: 58, offset: 12.6)
        add("GET", "img.shop.dev", "/banner/spring.webp", status: 304, type: "image/webp", body: "", ms: 35, offset: 13)
        add("GET", "api.analytics.io", "/collect?v=2&tid=G-XXXX&en=page_view", status: 204, type: "text/plain", body: "", ms: 120, offset: 15)
        add("GET", "api.shop.dev", "/v1/orders/9921", status: 500, type: "application/json", body: "{\"error\":\"internal\",\"trace\":\"c0ffee\"}", ms: 1820, offset: 20)
        add("GET", "staging.shop.dev", "/v1/config", status: 200, type: "application/json", body: "{\"featureFlags\":{\"newCheckout\":true}}", ms: 150, mapped: "Map Remote → https://staging.shop.dev", offset: 25)
        add("GET", "api.weather.io", "/now?city=shanghai", status: 0, type: "", body: "", ms: 30000, phase: .failed, offset: 40)
        return result
    }
}
