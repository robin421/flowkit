package dev.flowkit.android.core

import java.io.ByteArrayOutputStream

/** Key/value row used by header, query, cookie and form tables. */
data class KeyValue(val id: Int, val name: String, val value: String)

object Inspect {
    fun headers(message: HttpMessage?): List<KeyValue> =
        message?.headers.orEmpty().mapIndexed { index, header -> KeyValue(index, header.name, header.value) }

    fun query(path: String): List<KeyValue> {
        val index = path.indexOf('?')
        if (index < 0) return emptyList()
        return pairs(path.substring(index + 1))
    }

    fun requestCookies(message: HttpMessage?): List<KeyValue> {
        message ?: return emptyList()
        val rows = mutableListOf<KeyValue>()
        for (header in message.headers) {
            if (!header.name.equals("Cookie", ignoreCase = true)) continue
            for (pair in header.value.split(';')) {
                val parts = pair.split('=', limit = 2)
                val name = parts[0].trim()
                if (name.isEmpty()) continue
                val value = if (parts.size > 1) parts[1].trim() else ""
                rows += KeyValue(rows.size, name, value)
            }
        }
        return rows
    }

    fun responseCookies(message: HttpMessage?): List<KeyValue> {
        message ?: return emptyList()
        val rows = mutableListOf<KeyValue>()
        for (header in message.headers) {
            if (!header.name.equals("Set-Cookie", ignoreCase = true)) continue
            val first = header.value.split(';', limit = 2)
            val parts = first[0].split('=', limit = 2)
            val name = parts[0].trim()
            if (name.isEmpty()) continue
            var value = if (parts.size > 1) parts[1] else ""
            if (first.size > 1) value += "  ·" + first[1]
            rows += KeyValue(rows.size, name, value)
        }
        return rows
    }

    /** application/x-www-form-urlencoded fields. */
    fun form(message: HttpMessage?): List<KeyValue> {
        message ?: return emptyList()
        if ("x-www-form-urlencoded" !in (message.value("Content-Type") ?: "").lowercase()) return emptyList()
        val text = Json.utf8(message.body) ?: return emptyList()
        return pairs(text.replace("+", "%20"))
    }

    /** Decoded body text (gzip/deflate handled), null for binary. */
    fun bodyText(message: HttpMessage?): String? {
        if (message == null || message.body.isEmpty()) return null
        return Json.utf8(BodyCodec.decodeForDisplay(message.body, message.headers).data)
    }

    private fun pairs(query: String): List<KeyValue> =
        query.split('&').filter { it.isNotEmpty() }.mapIndexed { index, pair ->
            val parts = pair.split('=', limit = 2)
            KeyValue(index, percentDecode(parts[0]), if (parts.size > 1) percentDecode(parts[1]) else "")
        }

    /** RFC 3986 percent-decoding; `+` stays as is. Returns the input when it is not valid. */
    fun percentDecode(text: String): String {
        if ('%' !in text) return text
        val out = ByteArrayOutputStream(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '%') {
                if (i + 2 >= text.length) return text
                val hi = Character.digit(text[i + 1], 16)
                val lo = Character.digit(text[i + 2], 16)
                if (hi < 0 || lo < 0) return text
                out.write(hi * 16 + lo)
                i += 3
            } else {
                val end = text.indexOf('%', i).let { if (it < 0) text.length else it }
                out.write(text.substring(i, end).toByteArray(Charsets.UTF_8))
                i = end
            }
        }
        return Json.utf8(out.toByteArray()) ?: text
    }
}
