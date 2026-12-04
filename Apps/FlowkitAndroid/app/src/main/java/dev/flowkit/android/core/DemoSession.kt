package dev.flowkit.android.core

import java.time.Instant
import java.util.UUID

/** Offline sample traffic for UI previews and screenshots. Never touches the network. */
object DemoSession {
    fun flows(now: Instant = Instant.now()): List<Flow> {
        val result = mutableListOf<Flow>()

        fun add(
            method: String, host: String, path: String, status: Int, type: String, body: String,
            ms: Double, offset: Double, request: String = "", requestType: String? = null,
            rewritten: Boolean = false, mapped: String? = null, phase: FlowPhase = FlowPhase.COMPLETE,
        ) {
            val requestHeaders = mutableListOf(
                Header("Host", host),
                Header("User-Agent", "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36"),
                Header("Accept", if ("json" in type) "application/json" else "*/*"),
                Header("Cookie", "sid=8f2c1e; theme=dark; ab=b"),
            )
            if (requestType != null) requestHeaders += Header("Content-Type", requestType)
            val requestMessage = HttpMessage(headers = requestHeaders, body = request.toByteArray())
            val responseHeaders = listOf(
                Header("Content-Type", type),
                Header("Content-Length", body.toByteArray().size.toString()),
                Header("Cache-Control", "no-cache"),
                Header("Set-Cookie", "sid=8f2c1e; Path=/; HttpOnly; Secure"),
                Header("Server", "nginx"),
            )
            val responseMessage = HttpMessage(status, responseHeaders, body.toByteArray())
            val original = if (rewritten) {
                HttpMessage(status, responseHeaders, body.replace("true", "false").toByteArray())
            } else {
                responseMessage
            }
            val started = now.minusMillis((offset * 1000).toLong())
            val complete = phase == FlowPhase.COMPLETE
            result += Flow(
                id = UUID.randomUUID().toString().uppercase(),
                startedAt = started,
                endedAt = if (complete || phase == FlowPhase.FAILED) started.plusMillis(ms.toLong()) else null,
                method = method, scheme = "https", host = host, port = 443, path = path,
                phase = phase,
                error = if (phase == FlowPhase.FAILED) "上游连接失败：连接超时" else null,
                requestOriginal = requestMessage, requestFinal = requestMessage,
                responseOriginal = if (complete) original else null,
                responseFinal = if (complete) responseMessage else null,
                rewritten = rewritten, mappedNote = mapped,
                timing = FlowTiming(ms * 0.2, ms * 0.6, ms * 0.2),
            )
        }

        val profile = """{"id":10086,"name":"Lin","vip":true,"plan":{"tier":"pro","expires":"2027-01-01"},"tags":["beta","android"],"quota":{"used":12,"total":100}}"""
        add("GET", "api.shop.dev", "/v1/user/profile?lang=zh&debug=0", 200, "application/json; charset=utf-8", profile, 182.0, 2.0, rewritten = true)
        add("POST", "api.shop.dev", "/v1/cart/items", 201, "application/json", """{"ok":true,"count":3}""", 240.0, 4.0, request = """{"sku":"A-1001","qty":1}""", requestType = "application/json")
        add("GET", "api.shop.dev", "/v1/feed?page=2&size=20", 200, "application/json", """{"items":[{"id":1,"title":"新品"},{"id":2,"title":"秒杀"}],"next":3}""", 96.0, 6.0, mapped = "Map Local · feed.json")
        add("POST", "auth.shop.dev", "/oauth/token", 401, "application/json", """{"error":"invalid_grant"}""", 310.0, 9.0, request = "grant_type=password&username=lin&password=%2A%2A%2A", requestType = "application/x-www-form-urlencoded")
        add("GET", "www.shop.dev", "/", 200, "text/html; charset=utf-8", "<!doctype html><html><head><title>Shop</title></head><body><h1>Hello</h1></body></html>", 420.0, 12.0)
        add("GET", "cdn.shop.dev", "/static/app.3f9a.js", 200, "application/javascript", "console.log('app ready');", 64.0, 12.5)
        add("GET", "cdn.shop.dev", "/static/app.3f9a.css", 200, "text/css", "body{font-family:sans-serif}", 58.0, 12.6)
        add("GET", "img.shop.dev", "/banner/spring.webp", 304, "image/webp", "", 35.0, 13.0)
        add("GET", "api.analytics.io", "/collect?v=2&tid=G-XXXX&en=page_view", 204, "text/plain", "", 120.0, 15.0)
        add("GET", "api.shop.dev", "/v1/orders/9921", 500, "application/json", """{"error":"internal","trace":"c0ffee"}""", 1820.0, 20.0)
        add("GET", "staging.shop.dev", "/v1/config", 200, "application/json", """{"featureFlags":{"newCheckout":true}}""", 150.0, 25.0, mapped = "Map Remote → https://staging.shop.dev")
        add("GET", "api.weather.io", "/now?city=shanghai", 0, "", "", 30000.0, 40.0, phase = FlowPhase.FAILED)
        return result
    }
}
