package dev.flowkit.android.capture

import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QrDecoderTest {
    /** Renders a QR code into a Y plane with row padding, like a camera frame. */
    private fun frame(text: String, width: Int = 640, height: Int = 480, stride: Int = 704): ByteArray {
        val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 360, 360)
        val data = ByteArray(stride * height) { 0xD0.toByte() }
        val left = (width - matrix.width) / 2
        val top = (height - matrix.height) / 2
        for (y in 0 until matrix.height) for (x in 0 until matrix.width) {
            if (matrix[x, y]) data[(top + y) * stride + left + x] = 0x18
        }
        return data
    }

    @Test
    fun decodesPairingCodeFromFrame() {
        val url = "http://192.168.1.10:8899/flowkit/pair?token=k3x9mpq2"
        assertEquals(url, QrDecoder.decode(frame(url), 704, 640, 480))
    }

    @Test
    fun returnsNullWithoutCode() {
        assertNull(QrDecoder.decode(ByteArray(704 * 480) { 0x80.toByte() }, 704, 640, 480))
    }
}
