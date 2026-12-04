package dev.flowkit.android.net

import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/**
 * Minimal RFC 6455 client for the Mac's `/flowkit/live` feed, on a plain socket.
 * Callbacks run on the socket's own thread.
 */
class LiveSocket(
    private val host: String,
    private val port: Int,
    private val token: String,
    private val listener: Listener,
) {
    interface Listener {
        fun onOpen()
        fun onText(text: String)
        fun onClosed(failure: Failure?)
    }

    enum class Failure { UNREACHABLE, UNAUTHORIZED, PROTOCOL, DROPPED }

    class HandshakeException(val failure: Failure, message: String) : IOException(message)

    @Volatile private var socket: Socket? = null
    @Volatile private var closing = false
    private val writeLock = Any()

    fun start() {
        Thread({ run() }, "flowkit-live").apply { isDaemon = true }.start()
    }

    /** Sends a close frame and drops the socket. Safe to call from the main thread. */
    fun close() {
        closing = true
        val socket = socket ?: return
        Thread({
            try {
                if (socket.isConnected) send(socket.getOutputStream(), OP_CLOSE, byteArrayOf(0x03, 0xE9.toByte()))
            } catch (_: IOException) {
            }
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }, "flowkit-live-close").apply { isDaemon = true }.start()
    }

    private fun run() {
        var failure: Failure? = null
        try {
            val socket = Socket()
            this.socket = socket
            if (closing) return
            try {
                socket.connect(InetSocketAddress(host, port), CONNECT_TIMEOUT_MS)
            } catch (error: IOException) {
                throw HandshakeException(Failure.UNREACHABLE, error.message ?: "connect failed")
            }
            socket.tcpNoDelay = true
            val input = BufferedInputStream(socket.getInputStream(), 64 * 1024)
            val output = socket.getOutputStream()
            handshake(input, output)
            listener.onOpen()
            readFrames(input, output)
        } catch (error: HandshakeException) {
            failure = error.failure
        } catch (_: IOException) {
            failure = Failure.DROPPED
        } finally {
            try {
                socket?.close()
            } catch (_: IOException) {
            }
            listener.onClosed(if (closing) null else failure ?: Failure.DROPPED)
        }
    }

    private fun handshake(input: InputStream, output: OutputStream) {
        val key = Base64.getEncoder().encodeToString(ByteArray(16).also { SecureRandom().nextBytes(it) })
        val hostHeader = if (':' in host) "[$host]:$port" else "$host:$port"
        val path = "/flowkit/live?token=" + URLEncoder.encode(token, "UTF-8").replace("+", "%20")
        val request = "GET $path HTTP/1.1\r\n" +
            "Host: $hostHeader\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Key: $key\r\n" +
            "Sec-WebSocket-Version: 13\r\n" +
            "\r\n"
        synchronized(writeLock) {
            output.write(request.toByteArray(Charsets.UTF_8))
            output.flush()
        }
        val head = readHead(input)
        val lines = head.split("\r\n")
        val status = lines.first().split(' ').getOrNull(1)?.toIntOrNull()
        if (status == 401 || status == 403 || status == 407) {
            throw HandshakeException(Failure.UNAUTHORIZED, "token rejected")
        }
        if (status != 101) throw HandshakeException(Failure.PROTOCOL, "unexpected status ${lines.first()}")
        val accept = lines.drop(1).firstNotNullOfOrNull { line ->
            val colon = line.indexOf(':')
            if (colon > 0 && line.substring(0, colon).trim().equals("Sec-WebSocket-Accept", ignoreCase = true)) {
                line.substring(colon + 1).trim()
            } else {
                null
            }
        }
        if (accept != acceptKey(key)) throw HandshakeException(Failure.PROTOCOL, "bad accept key")
    }

    private fun readHead(input: InputStream): String {
        val buffer = ByteArrayOutputStream()
        var matched = 0
        val terminator = byteArrayOf(13, 10, 13, 10)
        while (matched < 4) {
            val byte = input.read()
            if (byte < 0) throw HandshakeException(Failure.PROTOCOL, "closed during handshake")
            buffer.write(byte)
            matched = if (byte.toByte() == terminator[matched]) matched + 1 else if (byte == 13) 1 else 0
            if (buffer.size() > MAX_HEAD) throw HandshakeException(Failure.PROTOCOL, "handshake too large")
        }
        return buffer.toString("UTF-8").trimEnd()
    }

    private fun readFrames(input: InputStream, output: OutputStream) {
        val message = ByteArrayOutputStream()
        var messageOpcode = -1
        while (!closing) {
            val frame = Frames.read(input)
            when (frame.opcode) {
                OP_TEXT, OP_BINARY -> {
                    message.reset()
                    messageOpcode = frame.opcode
                    message.write(frame.payload)
                    if (frame.fin) deliver(message).also { messageOpcode = -1 }
                }
                OP_CONTINUATION -> {
                    if (messageOpcode < 0) throw HandshakeException(Failure.PROTOCOL, "stray continuation")
                    message.write(frame.payload)
                    if (message.size() > MAX_MESSAGE) throw HandshakeException(Failure.PROTOCOL, "message too large")
                    if (frame.fin) deliver(message).also { messageOpcode = -1 }
                }
                OP_PING -> send(output, OP_PONG, frame.payload)
                OP_PONG -> Unit
                OP_CLOSE -> {
                    try {
                        send(output, OP_CLOSE, frame.payload.take(2).toByteArray())
                    } catch (_: IOException) {
                    }
                    throw EOFException("closed by peer")
                }
                else -> throw HandshakeException(Failure.PROTOCOL, "unknown opcode ${frame.opcode}")
            }
        }
    }

    private fun deliver(message: ByteArrayOutputStream) {
        listener.onText(message.toString("UTF-8"))
        message.reset()
    }

    private fun send(output: OutputStream, opcode: Int, payload: ByteArray) {
        val bytes = Frames.encodeClient(opcode, payload)
        synchronized(writeLock) {
            output.write(bytes)
            output.flush()
        }
    }

    class Frame(val fin: Boolean, val opcode: Int, val payload: ByteArray)

    object Frames {
        fun read(input: InputStream): Frame {
            val b0 = readByte(input)
            val b1 = readByte(input)
            val fin = b0 and 0x80 != 0
            val opcode = b0 and 0x0F
            val masked = b1 and 0x80 != 0
            var length = (b1 and 0x7F).toLong()
            if (length == 126L) {
                length = ((readByte(input) shl 8) or readByte(input)).toLong()
            } else if (length == 127L) {
                length = 0
                repeat(8) { length = (length shl 8) or readByte(input).toLong() }
            }
            if (length < 0 || length > MAX_MESSAGE) throw HandshakeException(Failure.PROTOCOL, "frame too large")
            val mask = if (masked) ByteArray(4).also { readFully(input, it) } else null
            val payload = ByteArray(length.toInt())
            readFully(input, payload)
            if (mask != null) for (i in payload.indices) payload[i] = (payload[i].toInt() xor mask[i % 4].toInt()).toByte()
            return Frame(fin, opcode, payload)
        }

        /** A client frame: always masked, always final. */
        fun encodeClient(opcode: Int, payload: ByteArray, mask: ByteArray = randomMask()): ByteArray {
            val out = ByteArrayOutputStream(payload.size + 14)
            out.write(0x80 or opcode)
            when {
                payload.size < 126 -> out.write(0x80 or payload.size)
                payload.size <= 0xFFFF -> {
                    out.write(0x80 or 126)
                    out.write(payload.size shr 8 and 0xFF)
                    out.write(payload.size and 0xFF)
                }
                else -> {
                    out.write(0x80 or 127)
                    val length = payload.size.toLong()
                    for (shift in 56 downTo 0 step 8) out.write((length shr shift and 0xFF).toInt())
                }
            }
            out.write(mask)
            for (i in payload.indices) out.write(payload[i].toInt() xor mask[i % 4].toInt())
            return out.toByteArray()
        }

        private fun randomMask() = ByteArray(4).also { SecureRandom().nextBytes(it) }

        private fun readByte(input: InputStream): Int {
            val value = input.read()
            if (value < 0) throw EOFException()
            return value
        }

        private fun readFully(input: InputStream, target: ByteArray) {
            var offset = 0
            while (offset < target.size) {
                val count = input.read(target, offset, target.size - offset)
                if (count < 0) throw EOFException()
                offset += count
            }
        }
    }

    companion object {
        const val OP_CONTINUATION = 0x0
        const val OP_TEXT = 0x1
        const val OP_BINARY = 0x2
        const val OP_CLOSE = 0x8
        const val OP_PING = 0x9
        const val OP_PONG = 0xA
        private const val CONNECT_TIMEOUT_MS = 8_000
        private const val MAX_HEAD = 16 * 1024
        /** Snapshots carry up to 200 flows with base64 bodies. */
        private const val MAX_MESSAGE = 256L * 1024 * 1024

        fun acceptKey(key: String): String {
            val digest = MessageDigest.getInstance("SHA-1")
                .digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").toByteArray(Charsets.UTF_8))
            return Base64.getEncoder().encodeToString(digest)
        }
    }
}
