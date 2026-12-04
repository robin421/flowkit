package dev.flowkit.android.net

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.net.Inet4Address

data class DiscoveredMac(val host: String, val port: Int, val name: String) {
    val id: String get() = "$host:$port"
}

/** Finds Macs that advertise `_flowkit._tcp` on the local network (Bonjour / mDNS). */
class ServiceBrowser(context: Context, private val onFound: (DiscoveredMac) -> Unit) {
    private val nsd = context.getSystemService(NsdManager::class.java)
    private val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val queue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false
    private var running = false
    private var multicast: WifiManager.MulticastLock? = null

    private val discovery = object : NsdManager.DiscoveryListener {
        override fun onDiscoveryStarted(serviceType: String) = Unit
        override fun onDiscoveryStopped(serviceType: String) = Unit
        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
            main.post { running = false }
        }
        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
        override fun onServiceFound(info: NsdServiceInfo) {
            main.post {
                queue.addLast(info)
                resolveNext()
            }
        }
        override fun onServiceLost(info: NsdServiceInfo) = Unit
    }

    fun start() {
        if (running || nsd == null) return
        running = true
        // Some devices drop mDNS replies unless a multicast lock is held.
        multicast = wifi?.createMulticastLock("flowkit-discovery")?.apply {
            setReferenceCounted(false)
            try {
                acquire()
            } catch (_: SecurityException) {
            }
        }
        try {
            nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discovery)
        } catch (_: RuntimeException) {
            running = false
        }
    }

    fun stop() {
        if (!running) return
        running = false
        try {
            nsd?.stopServiceDiscovery(discovery)
        } catch (_: RuntimeException) {
        }
        multicast?.takeIf { it.isHeld }?.release()
        multicast = null
        queue.clear()
    }

    /** NsdManager resolves one service at a time on older Android versions. */
    @Suppress("DEPRECATION")
    private fun resolveNext() {
        if (resolving || !running) return
        val info = queue.removeFirstOrNull() ?: return
        resolving = true
        nsd?.resolveService(info, object : NsdManager.ResolveListener {
            override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                main.post {
                    resolving = false
                    if (errorCode == NsdManager.FAILURE_ALREADY_ACTIVE) queue.addLast(info)
                    main.postDelayed({ resolveNext() }, 300)
                }
            }

            override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                val host = ipv4(serviceInfo)
                main.post {
                    resolving = false
                    if (host != null) onFound(DiscoveredMac(host, serviceInfo.port, serviceInfo.serviceName))
                    resolveNext()
                }
            }
        })
    }

    @Suppress("DEPRECATION")
    private fun ipv4(info: NsdServiceInfo): String? {
        val addresses = if (Build.VERSION.SDK_INT >= 34) info.hostAddresses else listOfNotNull(info.host)
        return addresses.filterIsInstance<Inet4Address>().firstOrNull()?.hostAddress
    }

    companion object {
        const val SERVICE_TYPE = "_flowkit._tcp"
    }
}
