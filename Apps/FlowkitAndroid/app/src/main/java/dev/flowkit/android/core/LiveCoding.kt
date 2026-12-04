package dev.flowkit.android.core

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.OffsetDateTime
import java.util.Base64

/** One message from the Mac's `/flowkit/live` WebSocket. */
data class LiveEnvelope(
    val type: String,
    val flows: List<Flow>? = null,
    val flow: Flow? = null,
    val removed: List<String>? = null,
)

/**
 * Reads the JSON the Mac sends: Swift `Codable` with ISO-8601 dates, base64 bodies,
 * omitted keys for nil, and `{"proxy":{}}` / `{"replay":{"_0":id}}` for the source enum.
 */
object LiveCoding {
    fun decode(text: String): LiveEnvelope? = try {
        envelope(JSONObject(text))
    } catch (_: Exception) {
        null
    }

    fun apply(envelope: LiveEnvelope, flows: List<Flow>): List<Flow> = when (envelope.type) {
        "snapshot" -> envelope.flows ?: emptyList()
        "upsert" -> {
            val flow = envelope.flow
            if (flow == null) {
                flows
            } else {
                val index = flows.indexOfFirst { it.id == flow.id }
                if (index >= 0) flows.toMutableList().also { it[index] = flow } else listOf(flow) + flows
            }
        }
        "remove" -> {
            val ids = envelope.removed.orEmpty().toSet()
            flows.filterNot { it.id in ids }
        }
        "reset" -> emptyList()
        else -> flows
    }

    private fun envelope(json: JSONObject) = LiveEnvelope(
        type = json.getString("type"),
        flows = json.optJSONArray("flows")?.let { array -> objects(array).map(::flow) },
        flow = json.optJSONObject("flow")?.let(::flow),
        removed = json.optJSONArray("removed")?.let { array -> (0 until array.length()).map { array.getString(it) } },
    )

    fun flow(json: JSONObject): Flow {
        val request = message(json.getJSONObject("requestOriginal"))
        return Flow(
            id = json.getString("id"),
            startedAt = date(json.getString("startedAt")),
            endedAt = json.string("endedAt")?.let(::date),
            method = json.getString("method"),
            scheme = json.getString("scheme"),
            host = json.getString("host"),
            port = json.getInt("port"),
            path = json.optString("path", "/"),
            phase = FlowPhase.from(json.string("phase")),
            error = json.string("error"),
            requestOriginal = request,
            requestFinal = json.optJSONObject("requestFinal")?.let(::message) ?: request,
            responseOriginal = json.optJSONObject("responseOriginal")?.let(::message),
            responseFinal = json.optJSONObject("responseFinal")?.let(::message),
            rewritten = json.optBoolean("rewritten", false),
            breakpointNote = json.string("breakpointNote"),
            source = source(json.optJSONObject("source")),
            mappedNote = json.string("mappedNote"),
            timing = json.optJSONObject("timing")?.let {
                FlowTiming(it.optDouble("connectMs", 0.0), it.optDouble("waitMs", 0.0), it.optDouble("receiveMs", 0.0))
            },
        )
    }

    private fun message(json: JSONObject): HttpMessage {
        val headers = json.optJSONArray("headers")?.let { array ->
            objects(array).map { Header(it.optString("name"), it.optString("value")) }
        }.orEmpty()
        val body = json.string("body")?.let { text ->
            try {
                Base64.getMimeDecoder().decode(text)
            } catch (_: IllegalArgumentException) {
                ByteArray(0)
            }
        } ?: ByteArray(0)
        return HttpMessage(
            status = if (json.has("status") && !json.isNull("status")) json.getInt("status") else null,
            headers = headers,
            body = body,
            bodyTruncated = json.optBoolean("bodyTruncated", false),
        )
    }

    private fun source(json: JSONObject?): FlowSource {
        val replay = json?.optJSONObject("replay") ?: return FlowSource.Proxy
        return FlowSource.Replay(replay.optString("_0"))
    }

    private fun date(text: String): Instant = try {
        OffsetDateTime.parse(text).toInstant()
    } catch (_: Exception) {
        Instant.parse(text)
    }

    private fun objects(array: JSONArray): List<JSONObject> =
        (0 until array.length()).mapNotNull { array.optJSONObject(it) }

    private fun JSONObject.string(key: String): String? =
        if (has(key) && !isNull(key)) getString(key) else null
}
