package dev.flowkit.android.core

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.DataFormatException
import java.util.zip.GZIPInputStream
import java.util.zip.Inflater

class DecodedBody(val data: ByteArray, val note: String?)

object BodyCodec {
    fun decodeForDisplay(body: ByteArray, headers: List<Header>): DecodedBody {
        if (body.isEmpty()) return DecodedBody(body, null)
        val encoding = headers.firstOrNull { it.name.equals("Content-Encoding", ignoreCase = true) }
            ?.value?.lowercase() ?: ""
        if ("gzip" in encoding) {
            gzip(body)?.let { return DecodedBody(it, "已解压 gzip") }
            return DecodedBody(body, "gzip 解压失败，显示原始字节")
        }
        if ("deflate" in encoding) {
            deflate(body)?.let { return DecodedBody(it, "已解压 deflate") }
            return DecodedBody(body, "deflate 解压失败，显示原始字节")
        }
        if ("br" in encoding) {
            return DecodedBody(body, "Android 版暂不能解压 brotli，显示原始字节")
        }
        return DecodedBody(body, null)
    }

    fun gzip(data: ByteArray): ByteArray? = try {
        GZIPInputStream(ByteArrayInputStream(data)).use { it.readBytes() }
    } catch (_: Exception) {
        null
    }

    fun deflate(data: ByteArray): ByteArray? = inflate(data, nowrap = true) ?: inflate(data, nowrap = false)

    private fun inflate(data: ByteArray, nowrap: Boolean): ByteArray? {
        val inflater = Inflater(nowrap)
        return try {
            // Raw deflate needs one trailing dummy byte (see Inflater docs).
            inflater.setInput(if (nowrap) data + 0 else data)
            val out = ByteArrayOutputStream(data.size * 2)
            val buffer = ByteArray(16 * 1024)
            while (!inflater.finished()) {
                val count = inflater.inflate(buffer)
                if (count == 0 && (inflater.needsInput() || inflater.needsDictionary())) return null
                out.write(buffer, 0, count)
            }
            out.toByteArray()
        } catch (_: DataFormatException) {
            null
        } finally {
            inflater.end()
        }
    }
}
