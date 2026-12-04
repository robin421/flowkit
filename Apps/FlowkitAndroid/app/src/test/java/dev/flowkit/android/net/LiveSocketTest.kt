package dev.flowkit.android.net

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class LiveSocketTest {
    @Test
    fun acceptKeyMatchesRfc6455Example() {
        assertEquals("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", LiveSocket.acceptKey("dGhlIHNhbXBsZSBub25jZQ=="))
    }

    @Test
    fun clientFramesAreMaskedAndReadable() {
        for (size in listOf(0, 5, 125, 126, 65_535, 70_000)) {
            val payload = ByteArray(size) { (it % 251).toByte() }
            val bytes = LiveSocket.Frames.encodeClient(LiveSocket.OP_TEXT, payload)
            assertTrue((bytes[1].toInt() and 0x80) != 0)
            val frame = LiveSocket.Frames.read(ByteArrayInputStream(bytes))
            assertTrue(frame.fin)
            assertEquals(LiveSocket.OP_TEXT, frame.opcode)
            assertTrue(payload.contentEquals(frame.payload))
        }
    }

    /** End-to-end over loopback against a server that frames like the Mac's SessionHub. */
    @Test
    fun talksToLoopbackServer() {
        val server = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
        val requestLine = LinkedBlockingQueue<String>()
        val pong = LinkedBlockingQueue<ByteArray>()
        val big = "x".repeat(70_000)
        thread(isDaemon = true) {
            server.accept().use { client ->
                val input = client.getInputStream()
                val output = client.getOutputStream()
                val head = readHead(input)
                requestLine += head.lineSequence().first()
                val key = head.lineSequence().first { it.startsWith("Sec-WebSocket-Key:") }.substringAfter(':').trim()
                output.write(
                    ("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
                        "Sec-WebSocket-Accept: ${LiveSocket.acceptKey(key)}\r\n\r\n").toByteArray(),
                )
                serverFrame(output, 0x81, "{\"type\":\"reset\"}".toByteArray())
                serverFrame(output, 0x81, big.toByteArray())
                // Fragmented text message: "frag" + "ment".
                serverFrame(output, 0x01, "frag".toByteArray())
                serverFrame(output, 0x89, "hi".toByteArray()) // ping in the middle
                serverFrame(output, 0x80, "ment".toByteArray())
                output.flush()
                val frame = LiveSocket.Frames.read(input)
                if (frame.opcode == LiveSocket.OP_PONG) pong += frame.payload
                serverFrame(output, 0x88, byteArrayOf(0x03, 0xE8.toByte()))
                output.flush()
                Thread.sleep(200)
            }
        }

        val texts = LinkedBlockingQueue<String>()
        val closed = CountDownLatch(1)
        val socket = LiveSocket("127.0.0.1", server.localPort, "p@ss word", object : LiveSocket.Listener {
            override fun onOpen() = Unit
            override fun onText(text: String) {
                texts += text
            }
            override fun onClosed(failure: LiveSocket.Failure?) {
                failureHolder[0] = failure
                closed.countDown()
            }
        })
        socket.start()
        assertTrue(closed.await(10, TimeUnit.SECONDS))
        val failure = failureHolder[0]
        server.close()

        assertEquals("GET /flowkit/live?token=p%40ss%20word HTTP/1.1", requestLine.poll(1, TimeUnit.SECONDS))
        assertEquals("{\"type\":\"reset\"}", texts.poll())
        assertEquals(big, texts.poll())
        assertEquals("fragment", texts.poll())
        assertTrue("hi".toByteArray().contentEquals(pong.poll(1, TimeUnit.SECONDS)))
        // A close from the Mac is reported as a dropped connection (not a user disconnect).
        assertEquals(LiveSocket.Failure.DROPPED, failure)
    }

    @Test
    fun reportsRejectedPassword() {
        val server = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
        thread(isDaemon = true) {
            server.accept().use { client ->
                readHead(client.getInputStream())
                client.getOutputStream().write("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n".toByteArray())
                client.getOutputStream().flush()
                Thread.sleep(100)
            }
        }
        val closed = CountDownLatch(1)
        LiveSocket("127.0.0.1", server.localPort, "wrong", object : LiveSocket.Listener {
            override fun onOpen() = Unit
            override fun onText(text: String) = Unit
            override fun onClosed(failure: LiveSocket.Failure?) {
                failureHolder[0] = failure
                closed.countDown()
            }
        }).start()
        assertTrue(closed.await(10, TimeUnit.SECONDS))
        server.close()
        assertEquals(LiveSocket.Failure.UNAUTHORIZED, failureHolder[0])
    }

    private val failureHolder = arrayOfNulls<LiveSocket.Failure>(1)

    private fun readHead(input: InputStream): String {
        val out = ByteArrayOutputStream()
        while (!out.toString().endsWith("\r\n\r\n")) {
            val b = input.read()
            if (b < 0) break
            out.write(b)
        }
        return out.toString()
    }

    /** Unmasked server frame, encoded the way FlowCore's WebSocketFrames does. */
    private fun serverFrame(output: OutputStream, first: Int, payload: ByteArray) {
        output.write(first)
        when {
            payload.size < 126 -> output.write(payload.size)
            payload.size <= 0xFFFF -> {
                output.write(126)
                output.write(payload.size shr 8)
                output.write(payload.size and 0xFF)
            }
            else -> {
                output.write(127)
                for (shift in 56 downTo 0 step 8) output.write((payload.size.toLong() shr shift).toInt() and 0xFF)
            }
        }
        output.write(payload)
    }
}
