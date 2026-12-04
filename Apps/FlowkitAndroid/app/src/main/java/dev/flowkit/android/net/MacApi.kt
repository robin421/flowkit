package dev.flowkit.android.net

import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.net.URLEncoder

/** Plain HTTP calls to the Mac's `/flowkit/…` control endpoints. Blocking: call off the main thread. */
object MacApi {
    sealed interface PairResult {
        data class Paired(val name: String) : PairResult
        data object Rejected : PairResult
        data class Unreachable(val reason: String) : PairResult
    }

    fun pair(host: String, port: Int, token: String): PairResult = try {
        val (status, body) = get(base(host, port) + "/flowkit/pair?token=" + encode(token), Proxy.NO_PROXY)
        when {
            status == 200 && JSONObject(body).optBoolean("ok") ->
                PairResult.Paired(JSONObject(body).optString("name").ifEmpty { host })
            status == 401 -> PairResult.Rejected
            else -> PairResult.Unreachable("HTTP $status")
        }
    } catch (error: Exception) {
        PairResult.Unreachable(error.message ?: error.javaClass.simpleName)
    }

    /** The Flowkit CA in DER form. */
    fun certificate(host: String, port: Int): ByteArray {
        val connection = open(base(host, port) + "/flowkit/ca.cer", Proxy.NO_PROXY)
        try {
            if (connection.responseCode != 200) throw IOException("HTTP ${connection.responseCode}")
            return connection.inputStream.use { it.readBytes() }
        } finally {
            connection.disconnect()
        }
    }

    /**
     * Sends a request the way other apps do (system default proxy) to a host that cannot resolve.
     * Only the Flowkit proxy can answer it, so success proves traffic reaches the Mac.
     */
    fun checkThroughSystemProxy(token: String): Boolean = try {
        val (status, body) = get("http://flowkit.invalid/flowkit/pair?token=" + encode(token), null)
        status == 200 && JSONObject(body).optBoolean("ok")
    } catch (_: Exception) {
        false
    }

    private fun get(url: String, proxy: Proxy?): Pair<Int, String> {
        val connection = open(url, proxy)
        try {
            connection.setRequestProperty("Accept", "application/json")
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val body = stream?.use { it.readBytes().toString(Charsets.UTF_8) } ?: ""
            return status to body
        } finally {
            connection.disconnect()
        }
    }

    private fun open(url: String, proxy: Proxy?): HttpURLConnection {
        val target = URL(url)
        val connection = (if (proxy == null) target.openConnection() else target.openConnection(proxy)) as HttpURLConnection
        connection.connectTimeout = 6_000
        connection.readTimeout = 8_000
        connection.useCaches = false
        return connection
    }

    private fun base(host: String, port: Int) = "http://${if (':' in host) "[$host]" else host}:$port"

    private fun encode(value: String) = URLEncoder.encode(value, "UTF-8").replace("+", "%20")
}
