package dev.flowkit.android.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.GZIPOutputStream

class CoreTest {
    private fun flow(
        path: String = "/",
        responseHeaders: List<Header> = emptyList(),
        body: ByteArray = ByteArray(0),
        method: String = "GET",
        port: Int = 443,
    ): Flow {
        val request = HttpMessage(headers = listOf(Header("Host", "example.com")))
        val response = HttpMessage(200, responseHeaders, body)
        return Flow(
            id = "1", startedAt = Instant.EPOCH, endedAt = Instant.EPOCH.plusMillis(1500),
            method = method, scheme = "https", host = "example.com", port = port, path = path,
            phase = FlowPhase.COMPLETE, requestOriginal = request, requestFinal = request,
            responseOriginal = response, responseFinal = response,
        )
    }

    @Test
    fun urlAndDuration() {
        assertEquals("https://example.com/a?b=1", flow("/a?b=1").urlString)
        assertEquals("https://example.com:8443/", flow("", port = 8443).urlString)
        assertEquals("1.50 s", flow().durationText)
        assertEquals("/a", flow("/a?b=1").pathOnly)
    }

    @Test
    fun classifiesKinds() {
        assertEquals(FlowKind.JSON, flow(responseHeaders = listOf(Header("Content-Type", "application/json; charset=utf-8"))).kind)
        assertEquals(FlowKind.IMAGE, flow("/x/logo.PNG?v=2").kind)
        assertEquals(FlowKind.SCRIPT, flow("/app.mjs").kind)
        assertEquals(FlowKind.TUNNEL, flow(method = "CONNECT").kind)
        assertEquals(FlowKind.OTHER, flow("/v1.2/thing/").kind)
    }

    @Test
    fun byteText() {
        assertEquals("512 B", ByteText.format(512))
        assertEquals("1.5 KB", ByteText.format(1536))
        assertEquals("2.0 MB", ByteText.format(2 * 1024 * 1024))
    }

    @Test
    fun decodesGzipAndDeflate() {
        val text = "{\"b\":1,\"a\":[true,null,\"x/y\"]}".repeat(1).toByteArray()
        val gz = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(text) } }.toByteArray()
        val decoded = BodyCodec.decodeForDisplay(gz, listOf(Header("Content-Encoding", "gzip")))
        assertEquals("已解压 gzip", decoded.note)
        assertTrue(decoded.data.contentEquals(text))

        val raw = ByteArrayOutputStream().also { out ->
            DeflaterOutputStream(out, Deflater(Deflater.DEFAULT_COMPRESSION, true)).use { it.write(text) }
        }.toByteArray()
        assertTrue(BodyCodec.decodeForDisplay(raw, listOf(Header("Content-Encoding", "deflate"))).data.contentEquals(text))
        val zlib = ByteArrayOutputStream().also { out -> DeflaterOutputStream(out).use { it.write(text) } }.toByteArray()
        assertTrue(BodyCodec.decodeForDisplay(zlib, listOf(Header("Content-Encoding", "deflate"))).data.contentEquals(text))

        val broken = BodyCodec.decodeForDisplay(byteArrayOf(1, 2, 3), listOf(Header("Content-Encoding", "gzip")))
        assertEquals("gzip 解压失败，显示原始字节", broken.note)
    }

    @Test
    fun presentsJsonSortedAndPretty() {
        val message = HttpMessage(200, emptyList(), "{\"b\":1,\"a\":[true,null,\"x/y\"],\"c\":{}}".toByteArray())
        val presentation = BodyPresentation.make(message)
        assertEquals(BodyPresentation.Kind.JSON, presentation.kind)
        assertEquals("{\n  \"a\": [\n    true,\n    null,\n    \"x/y\"\n  ],\n  \"b\": 1,\n  \"c\": {}\n}", presentation.text)
    }

    @Test
    fun presentsTextHexImageAndEmpty() {
        assertEquals(BodyPresentation.Kind.TEXT, BodyPresentation.make(HttpMessage(body = "hello <b>".toByteArray())).kind)
        assertEquals(BodyPresentation.Kind.TEXT, BodyPresentation.make(HttpMessage(body = "{not json".toByteArray())).kind)
        val binary = BodyPresentation.make(HttpMessage(body = byteArrayOf(0, 1, 2, 0xFF.toByte(), 65)))
        assertEquals(BodyPresentation.Kind.HEX, binary.kind)
        assertEquals("0000  00 01 02 ff 41" + " ".repeat(47 - 14) + "  ....A", binary.text)
        val png = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A)
        assertEquals(BodyPresentation.Kind.IMAGE, BodyPresentation.make(HttpMessage(body = png)).kind)
        assertEquals(BodyPresentation.Kind.EMPTY, BodyPresentation.make(null).kind)
        val truncated = BodyPresentation.make(HttpMessage(body = "x".toByteArray(), bodyTruncated = true))
        assertTrue(truncated.text.startsWith("正文已截断"))
    }

    @Test
    fun inspectTables() {
        assertEquals(
            listOf(KeyValue(0, "q", "a b"), KeyValue(1, "x", "中"), KeyValue(2, "plus", "1+1"), KeyValue(3, "flag", "")),
            Inspect.query("/s?q=a%20b&x=%E4%B8%AD&plus=1+1&flag"),
        )
        val request = HttpMessage(
            headers = listOf(
                Header("Cookie", "sid=8f2c1e; theme=dark; ab=b"),
                Header("Content-Type", "application/x-www-form-urlencoded"),
            ),
            body = "grant_type=password&username=lin+wu&password=%2A%2A%2A".toByteArray(),
        )
        assertEquals(listOf("sid" to "8f2c1e", "theme" to "dark", "ab" to "b"), Inspect.requestCookies(request).map { it.name to it.value })
        assertEquals(listOf("grant_type" to "password", "username" to "lin wu", "password" to "***"), Inspect.form(request).map { it.name to it.value })
        val response = HttpMessage(200, listOf(Header("Set-Cookie", "sid=8f2c1e; Path=/; HttpOnly")))
        assertEquals(listOf(KeyValue(0, "sid", "8f2c1e  · Path=/; HttpOnly")), Inspect.responseCookies(response))
        assertNull(Inspect.bodyText(HttpMessage()))
    }

    @Test
    fun demoSessionIsOffline() {
        val flows = DemoSession.flows()
        assertEquals(12, flows.size)
        assertTrue(flows.any { it.isError })
        assertTrue(flows.all { it.urlString.startsWith("https://") })
    }
}
