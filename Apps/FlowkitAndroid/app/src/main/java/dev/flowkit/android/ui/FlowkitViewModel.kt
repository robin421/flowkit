package dev.flowkit.android.ui

import android.app.Application
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import dev.flowkit.android.capture.CaptureStatus
import dev.flowkit.android.capture.CaptureVpnService
import dev.flowkit.android.capture.CertInstaller
import dev.flowkit.android.core.DemoSession
import dev.flowkit.android.core.Flow
import dev.flowkit.android.core.FlowKind
import dev.flowkit.android.core.LiveCoding
import dev.flowkit.android.core.LiveEnvelope
import dev.flowkit.android.core.PairLink
import dev.flowkit.android.net.DiscoveredMac
import dev.flowkit.android.net.LiveSocket
import dev.flowkit.android.net.MacApi
import dev.flowkit.android.net.OtherVpnMonitor
import dev.flowkit.android.net.ServiceBrowser

/** A step that waits while another VPN is on. */
sealed interface ConnectStep {
    data object Scan : ConnectStep
    data object Connect : ConnectStep
    data class UseMac(val mac: DiscoveredMac) : ConnectStep
    /** Start sending this phone's traffic to the Mac. */
    data object Capture : ConnectStep
}

/** [fakeVpn] only works with [demoMode]: the connect page as it looks while another VPN is on. */
class FlowkitViewModel(
    application: Application,
    val demoMode: Boolean,
    fakeVpn: Boolean = false,
) : AndroidViewModel(application) {
    var flows by mutableStateOf<List<Flow>>(emptyList())
        private set
    var selectedId by mutableStateOf<String?>(null)
    var host by mutableStateOf("")
    var portText by mutableStateOf("8899")
    var password by mutableStateOf("")
    var status by mutableStateOf("正在寻找 Mac…")
    /** Why the last pairing or connection failed; shown as a banner like iOS `connectError`. */
    var connectError by mutableStateOf<String?>(null)
        private set
    var connected by mutableStateOf(false)
        private set
    var connecting by mutableStateOf(false)
        private set
    var search by mutableStateOf("")
    var discovered by mutableStateOf<List<DiscoveredMac>>(emptyList())
        private set
    var kindFilter by mutableStateOf<FlowKind?>(null)
    var pinned by mutableStateOf<Set<String>>(emptySet())
        private set
    var onlyPinned by mutableStateOf(false)
    var onlyErrors by mutableStateOf(false)

    // Pairing and capturing this phone's own traffic.
    var scanning by mutableStateOf(false)
    var pairing by mutableStateOf(false)
        private set
    var macName by mutableStateOf<String?>(null)
        private set
    /** Set when the UI should ask for VPN consent and start capture; the UI clears it. */
    var captureRequested by mutableStateOf(false)
    private var otherVpn by mutableStateOf(demoMode && fakeVpn)
    /** The user chose to let Flowkit replace the other VPN: stop asking until the app restarts. */
    private var replaceVpn by mutableStateOf(false)
    /** Another VPN is on and Flowkit's own capture is not: connecting now would cut it off or fail. */
    val showsVpnWarning: Boolean get() = otherVpn && !replaceVpn && CaptureStatus.target == null
    /** Shown as the 先关掉其他 VPN dialog; the step continues by itself once the VPN is off. */
    var vpnPrompt by mutableStateOf<ConnectStep?>(null)
    /** null: not checked yet / checking. */
    var captureVerified by mutableStateOf<Boolean?>(null)
        private set
    var certificate by mutableStateOf<ByteArray?>(null)
        private set
    var certInstalled by mutableStateOf<Boolean?>(null)
        private set
    /** Set after the CA was saved to Downloads and the user must finish in Settings. */
    var certNeedsSettings by mutableStateOf(false)
    var showOnboarding by mutableStateOf(false)
    var onboardingStep by mutableStateOf(0)

    private val prefs = application.getSharedPreferences("flowkit", Context.MODE_PRIVATE)
    private val main = Handler(Looper.getMainLooper())
    private val browser = ServiceBrowser(application) { note(it) }
    private val vpnMonitor = OtherVpnMonitor(application) { onOtherVpn(it) }
    private var socket: LiveSocket? = null

    val selected: Flow? by derivedStateOf { selectedId?.let { id -> flows.firstOrNull { it.id == id } } }

    val filtered: List<Flow> by derivedStateOf {
        val kind = kindFilter
        val query = search.trim()
        flows.filter { flow ->
            if (flow.method == "CONNECT" && kind != FlowKind.TUNNEL) return@filter false
            if (kind != null && flow.kind != kind) return@filter false
            if (onlyPinned && flow.id !in pinned) return@filter false
            if (onlyErrors && !flow.isError) return@filter false
            if (query.isEmpty()) return@filter true
            "${flow.method} ${flow.urlString} ${flow.statusCode ?: 0}".contains(query, ignoreCase = true)
        }
    }

    val certUrl: String
        get() {
            val host = host.trim()
            val port = portText.trim()
            if (host.isEmpty() || port.isEmpty()) return ""
            return "http://${hostForUrl(host)}:$port/flowkit/ca.cer"
        }

    init {
        host = prefs.getString("host", "") ?: ""
        portText = prefs.getString("port", "8899") ?: "8899"
        password = prefs.getString("password", "") ?: ""
        if (demoMode) {
            flows = DemoSession.flows()
            connected = !fakeVpn
            status = "演示数据"
        } else {
            vpnMonitor.start()
            if (!prefs.getBoolean("onboarded", false)) {
                showOnboarding = true
            }
            browser.start()
        }
    }

    fun openOnboarding(step: Int = 0) {
        onboardingStep = step.coerceIn(0, 2)
        showOnboarding = true
    }

    fun finishOnboarding() {
        prefs.edit().putBoolean("onboarded", true).apply()
        showOnboarding = false
    }

    // Another VPN on this phone

    /** Runs a step, or first asks the user to turn off the other VPN. */
    fun request(step: ConnectStep) {
        if (showsVpnWarning) vpnPrompt = step else perform(step)
    }

    /** Let Flowkit's local VPN replace the other one; Android disconnects it. */
    fun replaceOtherVpn() {
        replaceVpn = true
        val step = vpnPrompt
        vpnPrompt = null
        step?.let(::perform)
    }

    private fun onOtherVpn(active: Boolean) {
        otherVpn = active
        if (active) return
        val step = vpnPrompt ?: return
        vpnPrompt = null
        perform(step)
    }

    private fun perform(step: ConnectStep) {
        when (step) {
            ConnectStep.Scan -> scanning = true
            ConnectStep.Connect -> connect()
            is ConnectStep.UseMac -> {
                use(step.mac)
                connect()
            }
            ConnectStep.Capture -> captureRequested = true
        }
    }

    val captureTarget: String? get() = CaptureStatus.target
    val captureError: String? get() = CaptureStatus.error

    /** From the QR code or the Mac's "open in Flowkit" link. */
    fun pair(link: PairLink) {
        if (demoMode) return
        scanning = false
        host = link.host
        portText = link.port.toString()
        password = link.token
        pairing = true
        connectError = null
        status = "正在和 ${link.host}:${link.port} 配对…"
        Thread({
            val result = MacApi.pair(link.host, link.port, link.token)
            main.post {
                pairing = false
                when (result) {
                    is MacApi.PairResult.Paired -> {
                        macName = result.name
                        connect()
                        if (CaptureStatus.supported) request(ConnectStep.Capture)
                    }
                    MacApi.PairResult.Rejected -> {
                        status = "配对失败"
                        connectError = "配对口令不对或已经换过，请在 Mac 上重新扫码。"
                    }
                    is MacApi.PairResult.Unreachable -> {
                        status = "配对失败"
                        connectError = "连不上 ${link.host}:${link.port}。确认手机和 Mac 在同一个 Wi-Fi，且 Mac 正在抓包。"
                    }
                }
            }
        }, "flowkit-pair").start()
    }

    /** Called once VPN consent is granted. */
    fun startCapture() {
        val port = portText.trim().toIntOrNull() ?: return
        CaptureVpnService.start(getApplication(), host.trim(), port)
        verifyCapture()
    }

    fun stopCapture() {
        CaptureVpnService.stop()
        captureVerified = null
    }

    /** Confirms that requests using the system proxy really reach the Mac. */
    fun verifyCapture() {
        captureVerified = null
        val token = password
        Thread({
            var ok = false
            for (attempt in 0 until 4) {
                Thread.sleep(if (attempt == 0) 800L else 1500L)
                if (CaptureStatus.target == null) break
                ok = MacApi.checkThroughSystemProxy(token)
                if (ok) break
            }
            main.post { captureVerified = if (CaptureStatus.target == null) null else ok }
        }, "flowkit-verify").start()
    }

    fun loadCertificate() {
        val host = host.trim()
        val port = portText.trim().toIntOrNull() ?: return
        Thread({
            val der = try {
                MacApi.certificate(host, port)
            } catch (_: Exception) {
                null
            }
            val installed = der?.let(CertInstaller::isInstalled)
            main.post {
                certificate = der
                certInstalled = installed
                if (installed == true) certNeedsSettings = false
            }
        }, "flowkit-cert").start()
    }

    fun refreshCertificate() {
        val der = certificate ?: return
        Thread({
            val installed = CertInstaller.isInstalled(der)
            main.post {
                certInstalled = installed
                if (installed) certNeedsSettings = false
            }
        }, "flowkit-cert-check").start()
    }

    fun installCertificate() {
        val der = certificate ?: return loadCertificate()
        certNeedsSettings = CertInstaller.install(getApplication(), der)
    }

    fun togglePin(id: String) {
        pinned = if (id in pinned) pinned - id else pinned + id
    }

    /** Clears the phone's copy only; the Mac keeps its history. */
    fun clearLocal() {
        flows = emptyList()
        selectedId = null
        pinned = emptySet()
    }

    fun use(found: DiscoveredMac) {
        connectError = null
        host = found.host
        portText = found.port.toString()
    }

    private fun note(found: DiscoveredMac) {
        val index = discovered.indexOfFirst { it.id == found.id }
        discovered = if (index >= 0) discovered.toMutableList().also { it[index] = found } else discovered + found
        if (host.isEmpty()) {
            host = found.host
            portText = found.port.toString()
        }
        if (!connected && !connecting) status = "找到 ${found.name}"
    }

    fun connect() {
        val host = host.trim()
        val port = portText.trim().toIntOrNull()
        if (host.isEmpty() || port == null || port !in 1..65535) {
            connectError = "请填写 Mac 的 IP 和端口，或直接扫码连接。"
            return
        }
        if (password.isEmpty()) {
            connectError = "请填写 Mac 上显示的配对密码，或直接扫码免填密码。"
            return
        }
        prefs.edit()
            .putString("host", host)
            .putString("port", port.toString())
            .putString("password", password)
            .apply()
        disconnect(quiet = true)
        connectError = null
        status = "正在连接 $host:$port"
        connecting = true
        lateinit var created: LiveSocket
        created = LiveSocket(host, port, password, object : LiveSocket.Listener {
            override fun onOpen() = Unit

            // Runs on the socket thread: decode there, then hop to the main thread.
            override fun onText(text: String) {
                val envelope = LiveCoding.decode(text) ?: return
                main.post { if (socket === created) apply(envelope) }
            }

            override fun onClosed(failure: LiveSocket.Failure?) {
                main.post {
                    if (socket !== created) return@post
                    socket = null
                    connecting = false
                    connected = false
                    // Without the Mac the phone's proxied requests would fail, so stop capturing.
                    val wasCapturing = CaptureStatus.target != null
                    stopCapture()
                    status = if (failure == null) "已断开" else "连接失败"
                    connectError = if (wasCapturing && failure != null) "与 Mac 的连接断开，已停止抓这台手机的流量。" else when (failure) {
                        null -> null
                        LiveSocket.Failure.UNREACHABLE -> "连不上 $host:$port。确认手机和 Mac 在同一个 Wi-Fi，且 Mac 已允许手机连接。"
                        LiveSocket.Failure.UNAUTHORIZED -> "Mac 拒绝了连接，请核对配对密码。"
                        else -> "连接断开。请核对 IP、端口和 Mac 上的配对密码。"
                    }
                }
            }
        })
        socket = created
        created.start()
    }

    fun disconnect(quiet: Boolean = false) {
        if (demoMode) {
            connected = false
            return
        }
        val current = socket
        socket = null
        current?.close()
        if (!quiet) stopCapture()
        connecting = false
        connected = false
        if (!quiet) status = "已断开"
    }

    private fun apply(envelope: LiveEnvelope) {
        if (!connected) {
            connected = true
            connecting = false
            status = "已连接"
            if (certificate == null) loadCertificate() // also covers pairing
        }
        flows = LiveCoding.apply(envelope, flows)
        val id = selectedId
        if (id != null && flows.none { it.id == id }) selectedId = null
    }

    override fun onCleared() {
        vpnMonitor.stop()
        browser.stop()
        socket?.close()
        socket = null
    }

    private fun hostForUrl(host: String) = if (':' in host && !host.startsWith("[")) "[$host]" else host
}
