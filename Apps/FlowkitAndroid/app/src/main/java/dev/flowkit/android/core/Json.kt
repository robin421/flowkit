package dev.flowkit.android.core

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/** Small JSON helpers shared by body preview, code export and HAR. */
object Json {
    /** Strict UTF-8 decode, null when the bytes are not valid UTF-8 (like Swift's `String(data:encoding:)`). */
    fun utf8(data: ByteArray): String? = try {
        Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(data))
            .toString()
    } catch (_: CharacterCodingException) {
        null
    }

    /** A quoted JSON string literal. Slashes and non-ASCII are left alone. */
    fun quote(value: String): String {
        val out = StringBuilder(value.length + 2)
        out.append('"')
        for (c in value) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (c < ' ') out.append(String.format("\\u%04x", c.code)) else out.append(c)
            }
        }
        out.append('"')
        return out.toString()
    }

    /** Parses an object or array document; null for anything else or trailing garbage. */
    fun parseDocument(text: String): Any? {
        val trimmed = text.trim()
        if (!(trimmed.startsWith("{") || trimmed.startsWith("["))) return null
        return try {
            val tokener = JSONTokener(trimmed)
            val value = tokener.nextValue()
            if (tokener.nextClean() != 0.toChar()) return null
            toPlain(value)
        } catch (_: Exception) {
            null
        }
    }

    /** Converts org.json values to Map/List/primitive. */
    fun toPlain(value: Any?): Any? = when (value) {
        is JSONObject -> value.keys().asSequence().associateWith { toPlain(value.opt(it)) }
        is JSONArray -> (0 until value.length()).map { toPlain(value.opt(it)) }
        JSONObject.NULL -> null
        else -> value
    }

    /** Writes Map/List/primitive values. Keys are sorted; pretty output uses two-space indents. */
    fun write(value: Any?, pretty: Boolean = true): String {
        val out = StringBuilder()
        write(value, out, pretty, 0)
        return out.toString()
    }

    private fun write(value: Any?, out: StringBuilder, pretty: Boolean, depth: Int) {
        when (value) {
            null -> out.append("null")
            is String -> out.append(quote(value))
            is Boolean -> out.append(value)
            is Double -> if (value.isFinite() && value == Math.floor(value) && Math.abs(value) < 1e15) {
                out.append(value.toLong())
            } else {
                out.append(value)
            }
            is Float -> write(value.toDouble(), out, pretty, depth)
            is Number -> out.append(value.toString())
            is Map<*, *> -> {
                if (value.isEmpty()) {
                    out.append("{}")
                    return
                }
                out.append('{')
                val keys = value.keys.map { it.toString() }.sorted()
                keys.forEachIndexed { index, key ->
                    if (index > 0) out.append(',')
                    newline(out, pretty, depth + 1)
                    out.append(quote(key)).append(if (pretty) ": " else ":")
                    write(value[key], out, pretty, depth + 1)
                }
                newline(out, pretty, depth)
                out.append('}')
            }
            is List<*> -> {
                if (value.isEmpty()) {
                    out.append("[]")
                    return
                }
                out.append('[')
                value.forEachIndexed { index, item ->
                    if (index > 0) out.append(',')
                    newline(out, pretty, depth + 1)
                    write(item, out, pretty, depth + 1)
                }
                newline(out, pretty, depth)
                out.append(']')
            }
            else -> out.append(quote(value.toString()))
        }
    }

    private fun newline(out: StringBuilder, pretty: Boolean, depth: Int) {
        if (!pretty) return
        out.append('\n')
        repeat(depth) { out.append("  ") }
    }
}
