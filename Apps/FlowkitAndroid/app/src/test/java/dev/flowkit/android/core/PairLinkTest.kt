package dev.flowkit.android.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PairLinkTest {
    @Test
    fun parsesMacQrUrl() {
        assertEquals(
            PairLink("192.168.1.10", 8899, "k3x9mpq2"),
            PairLink.parse("http://192.168.1.10:8899/flowkit/pair?token=k3x9mpq2"),
        )
        assertEquals(PairLink("mac.local", 80, "a b"), PairLink.parse(" http://mac.local/flowkit/pair?token=a%20b "))
    }

    @Test
    fun parsesAppLink() {
        assertEquals(
            PairLink("10.0.0.5", 9090, "secret"),
            PairLink.parse("flowkit://pair?token=secret&host=10.0.0.5&port=9090"),
        )
    }

    @Test
    fun rejectsOtherCodes() {
        assertNull(PairLink.parse("https://example.com/"))
        assertNull(PairLink.parse("http://192.168.1.10:8899/flowkit/install"))
        assertNull(PairLink.parse("http://192.168.1.10:8899/flowkit/pair"))
        assertNull(PairLink.parse("http://192.168.1.10:8899/flowkit/pair?token="))
        assertNull(PairLink.parse("flowkit://pair?token=x&host=10.0.0.5"))
        assertNull(PairLink.parse("flowkit://pair?token=x&host=10.0.0.5&port=99999"))
        assertNull(PairLink.parse("WIFI:S:home;T:WPA;P:pw;;"))
        assertNull(PairLink.parse("not a url at all"))
    }
}
