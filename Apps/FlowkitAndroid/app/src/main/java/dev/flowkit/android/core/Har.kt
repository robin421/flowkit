package dev.flowkit.android.core

import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Base64

/** HAR 1.2 export, same layout as the Mac app (including the `_flowkit` extension). */
object Har {
    private val isoFormat = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)

    fun export(flows: List<Flow>): String = Json.write(
        mapOf(
            "log" to mapOf(
                "version" to "1.2",
                "creator" to mapOf("name" to "Flowkit", "version" to "1.0"),
                "entries" to flows.map(::entry),
            ),
        ),
    )

    private fun entry(flow: Flow): Map<String, Any?> {
        val time = time(flow)
        return mapOf(
            "startedDateTime" to isoFormat.format(flow.startedAt),
            "time" to time,
            "request" to request(flow, flow.requestFinal),
            "response" to response(flow.responseFinal ?: flow.responseOriginal),
            "cache" to emptyMap<String, Any>(),
            "timings" to mapOf("send" to 0, "wait" to time, "receive" to 0),
            "_flowkit" to mapOf(
                "id" to flow.id,
                "rewritten" to flow.rewritten,
                "phase" to flow.phase.raw,
                "note" to (flow.breakpointNote ?: flow.error ?: ""),
                "originalRequest" to request(flow, flow.requestOriginal),
                "originalResponse" to response(flow.responseOriginal),
            ),
        )
    }

    private fun request(flow: Flow, message: HttpMessage): Map<String, Any?> {
        val record = mutableMapOf<String, Any?>(
            "method" to flow.method,
            "url" to flow.urlString,
            "httpVersion" to "HTTP/1.1",
            "headers" to message.headers.map { mapOf("name" to it.name, "value" to it.value) },
            "queryString" to Inspect.query(flow.path).map { mapOf("name" to it.name, "value" to it.value) },
            "cookies" to emptyList<Any>(),
            "headersSize" to -1,
            "bodySize" to message.body.size,
        )
        if (message.body.isNotEmpty()) {
            val mime = message.value("Content-Type") ?: ""
            val text = Json.utf8(message.body)
            record["postData"] = if (text != null) {
                mapOf("mimeType" to mime, "text" to text)
            } else {
                mapOf("mimeType" to mime, "text" to Base64.getEncoder().encodeToString(message.body), "_encoding" to "base64")
            }
        }
        return record
    }

    private fun response(message: HttpMessage?): Map<String, Any?> {
        if (message == null) {
            return mapOf(
                "status" to 0,
                "statusText" to "",
                "httpVersion" to "HTTP/1.1",
                "headers" to emptyList<Any>(),
                "content" to mapOf("size" to 0, "mimeType" to "", "text" to ""),
                "redirectURL" to "",
                "headersSize" to -1,
                "bodySize" to 0,
            )
        }
        val content = mutableMapOf<String, Any?>("size" to message.body.size, "mimeType" to (message.value("Content-Type") ?: ""))
        val text = Json.utf8(message.body)
        if (text != null) {
            content["text"] = text
        } else {
            content["text"] = Base64.getEncoder().encodeToString(message.body)
            content["encoding"] = "base64"
        }
        val status = message.status ?: 0
        return mapOf(
            "status" to status,
            "statusText" to reason(status),
            "httpVersion" to "HTTP/1.1",
            "headers" to message.headers.map { mapOf("name" to it.name, "value" to it.value) },
            "content" to content,
            "redirectURL" to (message.value("Location") ?: ""),
            "headersSize" to -1,
            "bodySize" to message.body.size,
        )
    }

    private fun time(flow: Flow): Long = flow.durationMs?.let { Math.round(it) } ?: 0

    fun reason(status: Int): String = when (status) {
        200 -> "OK"
        201 -> "Created"
        204 -> "No Content"
        301 -> "Moved Permanently"
        302 -> "Found"
        304 -> "Not Modified"
        400 -> "Bad Request"
        401 -> "Unauthorized"
        403 -> "Forbidden"
        404 -> "Not Found"
        407 -> "Proxy Authentication Required"
        500 -> "Internal Server Error"
        502 -> "Bad Gateway"
        503 -> "Service Unavailable"
        else -> "Status"
    }
}
