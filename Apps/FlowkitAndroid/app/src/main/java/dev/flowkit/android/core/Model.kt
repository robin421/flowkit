package dev.flowkit.android.core

import java.time.Duration
import java.time.Instant
import java.util.Locale

data class Header(val name: String, val value: String)

class HttpMessage(
    val status: Int? = null,
    val headers: List<Header> = emptyList(),
    val body: ByteArray = ByteArray(0),
    val bodyTruncated: Boolean = false,
) {
    fun value(name: String): String? = headers.firstOrNull { it.name.equals(name, ignoreCase = true) }?.value

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HttpMessage) return false
        return status == other.status && headers == other.headers &&
            bodyTruncated == other.bodyTruncated && body.contentEquals(other.body)
    }

    override fun hashCode(): Int {
        var result = status ?: 0
        result = 31 * result + headers.hashCode()
        result = 31 * result + body.contentHashCode()
        result = 31 * result + bodyTruncated.hashCode()
        return result
    }
}

enum class FlowPhase(val raw: String) {
    ACTIVE("active"),
    WAITING_BREAKPOINT("waitingBreakpoint"),
    COMPLETE("complete"),
    FAILED("failed"),
    DROPPED("dropped");

    companion object {
        fun from(raw: String?): FlowPhase = entries.firstOrNull { it.raw == raw } ?: ACTIVE
    }
}

sealed interface FlowSource {
    data object Proxy : FlowSource
    data class Replay(val of: String) : FlowSource
}

data class FlowTiming(val connectMs: Double, val waitMs: Double, val receiveMs: Double)

data class Flow(
    val id: String,
    val startedAt: Instant,
    val endedAt: Instant? = null,
    val method: String,
    val scheme: String,
    val host: String,
    val port: Int,
    val path: String,
    val phase: FlowPhase = FlowPhase.ACTIVE,
    val error: String? = null,
    val requestOriginal: HttpMessage,
    val requestFinal: HttpMessage,
    val responseOriginal: HttpMessage? = null,
    val responseFinal: HttpMessage? = null,
    val rewritten: Boolean = false,
    val breakpointNote: String? = null,
    val source: FlowSource = FlowSource.Proxy,
    /** Set when Map Local / Map Remote handled this flow. */
    val mappedNote: String? = null,
    val timing: FlowTiming? = null,
) {
    val urlString: String
        get() {
            val defaultPort = if (scheme == "https") 443 else 80
            val portPart = if (port != defaultPort) ":$port" else ""
            return "$scheme://$host$portPart${path.ifEmpty { "/" }}"
        }

    val statusCode: Int? get() = responseFinal?.status ?: responseOriginal?.status

    /**
     * The Mac sends dates with whole-second precision, so the per-phase timing (milliseconds)
     * is preferred when it is there; the dates are the fallback.
     */
    val durationMs: Double?
        get() {
            val ended = endedAt ?: return null
            val phases = timing?.let { it.connectMs + it.waitMs + it.receiveMs }
            if (phases != null && phases > 0) return phases
            return Duration.between(startedAt, ended).toNanos() / 1_000_000.0
        }

    val durationText: String
        get() {
            val ms = durationMs ?: return "…"
            if (ms < 1000) return "${Math.round(ms)} ms"
            return String.format(Locale.US, "%.2f s", ms / 1000)
        }

    val responseSize: Int get() = (responseFinal ?: responseOriginal)?.body?.size ?: 0
    val requestSize: Int get() = requestFinal.body.size
    val sizeText: String get() = ByteText.format(responseSize)
    val isReplay: Boolean get() = source is FlowSource.Replay
    val isError: Boolean
        get() = phase == FlowPhase.FAILED || phase == FlowPhase.DROPPED || (statusCode ?: 0) >= 400

    val kind: FlowKind by lazy { FlowKind.classify(this) }

    /** Path without the query string. */
    val pathOnly: String
        get() {
            val index = path.indexOf('?')
            if (index < 0) return path.ifEmpty { "/" }
            return path.substring(0, index)
        }

    val contentType: String
        get() = (responseFinal ?: responseOriginal)?.value("Content-Type")
            ?.split(';')?.firstOrNull()?.trim() ?: ""
}

enum class FlowKind(val title: String) {
    JSON("JSON/XHR"),
    DOCUMENT("文档"),
    SCRIPT("JS"),
    STYLE("CSS"),
    IMAGE("图片"),
    MEDIA("媒体"),
    FONT("字体"),
    WEBSOCKET("WS"),
    TUNNEL("隧道"),
    OTHER("其他");

    companion object {
        fun classify(flow: Flow): FlowKind {
            if (flow.method == "CONNECT") return TUNNEL
            if (flow.requestOriginal.value("Upgrade")?.lowercase() == "websocket") return WEBSOCKET
            val type = flow.contentType.lowercase()
            if (type.isNotEmpty()) {
                if ("json" in type || "protobuf" in type || "grpc" in type) return JSON
                if ("html" in type) return DOCUMENT
                if ("javascript" in type || "ecmascript" in type) return SCRIPT
                if ("css" in type) return STYLE
                if (type.startsWith("image/")) return IMAGE
                if (type.startsWith("video/") || type.startsWith("audio/") || "mpegurl" in type) return MEDIA
                if (type.startsWith("font/") || "font" in type) return FONT
                if ("xml" in type || type.startsWith("text/plain")) return JSON
            }
            val last = flow.pathOnly.substringAfterLast('/')
            val ext = if ('.' in last) last.substringAfterLast('.').lowercase() else ""
            when (ext) {
                "json" -> return JSON
                "html", "htm" -> return DOCUMENT
                "js", "mjs" -> return SCRIPT
                "css" -> return STYLE
                "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "avif" -> return IMAGE
                "mp4", "m3u8", "ts", "mp3", "m4a", "webm" -> return MEDIA
                "woff", "woff2", "ttf", "otf" -> return FONT
            }
            val accept = flow.requestOriginal.value("Accept")?.lowercase() ?: ""
            if ("json" in accept || flow.requestOriginal.value("X-Requested-With") != null) return JSON
            return OTHER
        }
    }
}

object ByteText {
    fun format(count: Int): String {
        if (count < 1024) return "$count B"
        if (count < 1024 * 1024) return String.format(Locale.US, "%.1f KB", count / 1024.0)
        return String.format(Locale.US, "%.1f MB", count / 1024.0 / 1024.0)
    }
}
