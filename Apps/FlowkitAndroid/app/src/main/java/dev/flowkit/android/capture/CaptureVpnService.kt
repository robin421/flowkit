package dev.flowkit.android.capture

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.ProxyInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.annotation.RequiresApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import dev.flowkit.android.MainActivity
import java.net.Inet4Address

/** Shared with the UI. */
object CaptureStatus {
    /** Host:port of the Mac the phone's traffic is sent to, null when capture is off. */
    var target by mutableStateOf<String?>(null)
        internal set
    var error by mutableStateOf<String?>(null)
        internal set

    /** `VpnService.Builder.setHttpProxy` needs Android 10. */
    val supported: Boolean get() = Build.VERSION.SDK_INT >= 29
}

/**
 * A "VPN" that carries no packets: it exists only to hand every app a system HTTP proxy that points
 * at Flowkit on the Mac. All traffic keeps flowing over Wi-Fi; apps that honour the system proxy
 * (browsers, WebView, OkHttp, HttpURLConnection, …) send their requests through the Mac.
 */
class CaptureVpnService : VpnService() {
    private var tunnel: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopCapture()
            return START_NOT_STICKY
        }
        val host = intent?.getStringExtra(EXTRA_HOST)
        val port = intent?.getIntExtra(EXTRA_PORT, 0) ?: 0
        if (host == null || port !in 1..65535 || Build.VERSION.SDK_INT < 29) {
            stopCapture()
            return START_NOT_STICKY
        }
        instance = this
        startCapture(host, port)
        return START_NOT_STICKY
    }

    @RequiresApi(29)
    private fun startCapture(host: String, port: Int) {
        tunnel?.close()
        tunnel = null
        try {
            val builder = Builder()
                .setSession("Flowkit → $host:$port")
                // A /32 address and a tiny private route: no app traffic is routed into the tunnel.
                .addAddress(TUN_ADDRESS, 32)
                .addRoute(TUN_ROUTE, 30)
                .setHttpProxy(ProxyInfo.buildDirectProxy(host, port, listOf("localhost", "127.0.0.1", "*.local", host)))
                .setBlocking(false)
                .allowBypass()
                .setMetered(false)
                .setConfigureIntent(
                    PendingIntent.getActivity(
                        this, 0, Intent(this, MainActivity::class.java),
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                    ),
                )
            // The VPN becomes the apps' default network, so give it the Wi-Fi's DNS servers.
            // They are not inside the tunnel's route, so lookups still go out over Wi-Fi.
            underlyingDns().forEach { builder.addDnsServer(it) }
            tunnel = builder.establish() ?: throw IllegalStateException("没有获得 VPN 授权")
            CaptureStatus.target = "$host:$port"
            CaptureStatus.error = null
        } catch (error: Exception) {
            CaptureStatus.error = "无法开启抓包：${error.message ?: error.javaClass.simpleName}"
            stopCapture()
        }
    }

    private fun underlyingDns(): List<java.net.InetAddress> {
        val connectivity = getSystemService(ConnectivityManager::class.java) ?: return emptyList()
        val network = connectivity.activeNetwork ?: return emptyList()
        val caps = connectivity.getNetworkCapabilities(network)
        if (caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN) == true) return emptyList()
        return connectivity.getLinkProperties(network)?.dnsServers.orEmpty().filter { it is Inet4Address }
    }

    fun stopCapture() {
        try {
            tunnel?.close()
        } catch (_: Exception) {
        }
        tunnel = null
        CaptureStatus.target = null
        if (instance === this) instance = null
        stopSelf()
    }

    override fun onRevoke() {
        // The user turned the VPN off in system settings, or another VPN took over.
        stopCapture()
    }

    override fun onDestroy() {
        if (instance === this) {
            tunnel?.close()
            tunnel = null
            CaptureStatus.target = null
            instance = null
        }
        super.onDestroy()
    }

    companion object {
        const val ACTION_START = "dev.flowkit.android.capture.START"
        const val ACTION_STOP = "dev.flowkit.android.capture.STOP"
        const val EXTRA_HOST = "host"
        const val EXTRA_PORT = "port"
        private const val TUN_ADDRESS = "10.215.173.1"
        private const val TUN_ROUTE = "10.215.173.0"

        private var instance: CaptureVpnService? = null

        /** Start after `VpnService.prepare` returned null (consent given). */
        fun start(context: Context, host: String, port: Int) {
            context.startService(
                Intent(context, CaptureVpnService::class.java)
                    .setAction(ACTION_START)
                    .putExtra(EXTRA_HOST, host)
                    .putExtra(EXTRA_PORT, port),
            )
        }

        /** Works from the background too: no service start needed. */
        fun stop() {
            instance?.stopCapture()
        }
    }
}
