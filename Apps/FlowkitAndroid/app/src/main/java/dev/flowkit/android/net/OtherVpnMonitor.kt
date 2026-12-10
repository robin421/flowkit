package dev.flowkit.android.net

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process

/**
 * Watches for a VPN that is not Flowkit's own. Android runs one VPN at a time, so starting capture cuts
 * the other one off, or fails when that one is set to "always on". Calls back on the main thread.
 */
class OtherVpnMonitor(context: Context, private val onChange: (Boolean) -> Unit) {
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private val others = mutableSetOf<Network>()
    private var registered = false

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            if (isOwn(capabilities)) others.remove(network) else others.add(network)
            onChange(others.isNotEmpty())
        }

        override fun onLost(network: Network) {
            others.remove(network)
            onChange(others.isNotEmpty())
        }
    }

    fun start() {
        val manager = connectivity ?: return
        if (registered) return
        val request = NetworkRequest.Builder()
            // The default request skips VPNs.
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
            .build()
        manager.registerNetworkCallback(request, callback, Handler(Looper.getMainLooper()))
        registered = true
    }

    fun stop() {
        if (!registered) return
        connectivity?.unregisterNetworkCallback(callback)
        registered = false
    }

    /** Android 11+ names the owner to the owner itself. Earlier, callers also check whether capture is running. */
    private fun isOwn(capabilities: NetworkCapabilities): Boolean =
        Build.VERSION.SDK_INT >= 30 && capabilities.ownerUid == Process.myUid()
}
