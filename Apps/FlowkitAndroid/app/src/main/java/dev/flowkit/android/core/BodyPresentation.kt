package dev.flowkit.android.core

class BodyPresentation(val kind: Kind, val text: String, val imageData: ByteArray? = null) {
    enum class Kind { EMPTY, JSON, TEXT, IMAGE, HEX }

    companion object {
        private const val TRUNCATED = "正文已截断，只保留前 8MB。"

        fun make(message: HttpMessage?): BodyPresentation {
            message ?: return BodyPresentation(Kind.EMPTY, "")
            val decoded = BodyCodec.decodeForDisplay(message.body, message.headers)
            var note = decoded.note ?: ""
            if (message.bodyTruncated) note = if (note.isEmpty()) TRUNCATED else "$note $TRUNCATED"
            val data = decoded.data
            if (data.isEmpty()) return BodyPresentation(Kind.EMPTY, note)
            if (isImage(data)) return BodyPresentation(Kind.IMAGE, note, data)
            val text = Json.utf8(data)
            if (text != null) {
                val document = Json.parseDocument(text)
                if (document != null) return BodyPresentation(Kind.JSON, prefix(note, Json.write(document)))
                if (isMostlyText(text)) return BodyPresentation(Kind.TEXT, prefix(note, text))
            }
            return BodyPresentation(Kind.HEX, prefix(note, hexDump(data)))
        }

        private fun prefix(note: String, body: String): String {
            val clipped = if (body.length > 200_000) body.take(200_000) + "\n… 预览已截断" else body
            return if (note.isEmpty()) clipped else "$note\n\n$clipped"
        }

        fun isImage(data: ByteArray): Boolean {
            fun starts(vararg bytes: Int) = data.size >= bytes.size &&
                bytes.indices.all { data[it] == bytes[it].toByte() }
            if (starts(0x89, 0x50, 0x4E, 0x47)) return true
            if (starts(0xFF, 0xD8, 0xFF)) return true
            if (starts(0x47, 0x49, 0x46)) return true
            if (starts(0x52, 0x49, 0x46, 0x46) && data.size >= 12 &&
                data[8] == 0x57.toByte() && data[9] == 0x45.toByte() &&
                data[10] == 0x42.toByte() && data[11] == 0x50.toByte()
            ) return true
            return false
        }

        private fun isMostlyText(text: String): Boolean {
            if (text.isEmpty()) return false
            val sample = text.take(2000)
            val bad = sample.count { it.code < 32 && it != '\t' && it != '\n' && it != '\r' }
            return bad * 20 < sample.length
        }

        fun hexDump(data: ByteArray): String {
            val shown = minOf(data.size, 4096)
            val lines = mutableListOf<String>()
            var offset = 0
            while (offset < shown) {
                val end = minOf(offset + 16, shown)
                val hex = (offset until end).joinToString(" ") { String.format("%02x", data[it].toInt() and 0xFF) }
                val ascii = (offset until end).joinToString("") {
                    val byte = data[it].toInt() and 0xFF
                    if (byte in 32..126) byte.toChar().toString() else "."
                }
                lines += String.format("%04x  ", offset) + hex.padEnd(47) + "  " + ascii
                offset = end
            }
            if (data.size > shown) lines += "… 还有 ${data.size - shown} 字节"
            return lines.joinToString("\n")
        }
    }
}
