package dev.flowkit.android.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Fixtures in `src/test/resources/wire` are produced by the Swift FlowCore encoder
 * (the same code the Mac app uses to feed `/flowkit/live`).
 */
class WireCompatibilityTest {
    private fun fixture(name: String): String =
        requireNotNull(javaClass.getResource("/wire/$name")) { "missing fixture $name" }.readText()

    @Test
    fun decodesSwiftSnapshot() {
        val envelope = assertNotNullValue(LiveCoding.decode(fixture("snapshot.json")))
        assertEquals("snapshot", envelope.type)
        val flows = envelope.flows!!
        assertEquals(13, flows.size)

        val profile = flows[0]
        assertEquals("GET", profile.method)
        assertEquals("https://api.shop.dev/v1/user/profile?lang=zh&debug=0", profile.urlString)
        assertEquals(200, profile.statusCode)
        assertEquals(FlowKind.JSON, profile.kind)
        assertEquals(FlowPhase.COMPLETE, profile.phase)
        assertTrue(profile.rewritten)
        assertEquals(FlowSource.Proxy, profile.source)
        assertNotNull(profile.timing)
        assertTrue(Json.utf8(profile.responseFinal!!.body)!!.contains("\"vip\":true"))
        assertTrue(Json.utf8(profile.responseOriginal!!.body)!!.contains("\"vip\":false"))
        assertEquals(listOf("lang" to "zh", "debug" to "0"), Inspect.query(profile.path).map { it.name to it.value })
        assertEquals("182 ms", profile.durationText)

        val failed = flows.first { it.host == "api.weather.io" }
        assertEquals(FlowPhase.FAILED, failed.phase)
        assertNull(failed.responseFinal)
        assertNull(failed.statusCode)
        assertEquals("上游连接失败：连接超时", failed.error)
        assertTrue(failed.isError)

        val mapped = flows.first { it.path.startsWith("/v1/feed") }
        assertEquals("Map Local · feed.json", mapped.mappedNote)

        val replay = flows.last()
        assertEquals("11111111-2222-3333-4444-555555555555", replay.id)
        assertEquals(FlowSource.Replay(profile.id), replay.source)
        assertTrue(replay.isReplay)
        assertEquals("改了正文", replay.breakpointNote)
    }

    @Test
    fun appliesUpsertAndRemove() {
        var flows = LiveCoding.apply(LiveCoding.decode(fixture("snapshot.json"))!!, emptyList())
        val upsert = LiveCoding.decode(fixture("upsert.json"))!!
        flows = LiveCoding.apply(upsert, flows)
        assertEquals(14, flows.size)
        assertEquals("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", flows[0].id)

        // Upserting the same id again replaces in place.
        flows = LiveCoding.apply(upsert, flows)
        assertEquals(14, flows.size)

        flows = LiveCoding.apply(LiveCoding.decode(fixture("remove.json"))!!, flows)
        assertEquals(13, flows.size)
        assertFalse(flows.any { it.id == "11111111-2222-3333-4444-555555555555" })

        assertTrue(LiveCoding.apply(LiveEnvelope("reset"), flows).isEmpty())
        assertEquals(flows, LiveCoding.apply(LiveEnvelope("unknown"), flows))
    }

    @Test
    fun codeExportMatchesSwift() {
        val flow = LiveCoding.decode(fixture("snapshot.json"))!!.flows!![1]
        val swift = fixture("code.txt")
        val kotlin = CodeExport.Language.entries.joinToString("\n") { language ->
            "### ${language.name.lowercase()}\n" + CodeExport.render(language, flow)
        }
        assertEquals(swift, kotlin)
    }

    @Test
    fun harRoundTripsKeyFields() {
        val flow = LiveCoding.decode(fixture("snapshot.json"))!!.flows!![0]
        val ours = Json.parseDocument(Har.export(listOf(flow))) as Map<*, *>
        val theirs = Json.parseDocument(fixture("one.har")) as Map<*, *>
        fun entry(root: Map<*, *>) = ((root["log"] as Map<*, *>)["entries"] as List<*>)[0] as Map<*, *>
        val a = entry(ours)
        val b = entry(theirs)
        // The live feed carries whole seconds only, so compare up to the second.
        assertEquals(b["startedDateTime"].toString().take(19), a["startedDateTime"].toString().take(19))
        assertEquals(b["time"].toString().toDouble(), a["time"].toString().toDouble(), 0.0)
        assertEquals(b["request"], a["request"])
        assertEquals(b["response"], a["response"])
        assertEquals(b["_flowkit"], a["_flowkit"])
    }

    private fun <T> assertNotNullValue(value: T?): T {
        assertNotNull(value)
        return value!!
    }
}
