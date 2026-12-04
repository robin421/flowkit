package dev.flowkit.android.core

import java.net.URI

/**
 * What the Mac's pairing QR code carries.
 * - `http://192.168.1.10:8899/flowkit/pair?token=…` (the QR code itself)
 * - `flowkit://pair?token=…&host=…&port=…` (the "open in app" link on the Mac's landing page)
 */
data class PairLink(val host: String, val port: Int, val token: String) {
    companion object {
        fun parse(text: String): PairLink? {
            val uri = try {
                URI(text.trim())
            } catch (_: Exception) {
                return null
            }
            val query = (uri.rawQuery ?: return null).split('&').mapNotNull { pair ->
                val parts = pair.split('=', limit = 2)
                if (parts[0].isEmpty()) null else Inspect.percentDecode(parts[0]) to Inspect.percentDecode(parts.getOrElse(1) { "" })
            }.toMap()
            val token = query["token"]?.takeIf { it.isNotEmpty() } ?: return null
            return when (uri.scheme?.lowercase()) {
                "http", "https" -> {
                    if (uri.path != "/flowkit/pair") return null
                    val host = uri.host?.removePrefix("[")?.removeSuffix("]") ?: return null
                    PairLink(host, if (uri.port > 0) uri.port else 80, token)
                }
                "flowkit" -> {
                    if (uri.host != "pair") return null
                    val host = query["host"]?.takeIf { it.isNotEmpty() } ?: return null
                    val port = query["port"]?.toIntOrNull()?.takeIf { it in 1..65535 } ?: return null
                    PairLink(host, port, token)
                }
                else -> null
            }
        }
    }
}
