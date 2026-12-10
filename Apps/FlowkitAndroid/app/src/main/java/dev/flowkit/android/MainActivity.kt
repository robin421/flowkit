package dev.flowkit.android

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.net.VpnService
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import dev.flowkit.android.core.PairLink
import dev.flowkit.android.ui.ConnectScreen
import dev.flowkit.android.ui.FlowkitTheme
import dev.flowkit.android.ui.FlowkitViewModel
import dev.flowkit.android.ui.InspectorScreen
import dev.flowkit.android.ui.NoSelection
import dev.flowkit.android.ui.OnboardingDialog
import dev.flowkit.android.ui.OtherVpnDialog
import dev.flowkit.android.ui.ScanScreen
import dev.flowkit.android.ui.SessionScreen

class MainActivity : ComponentActivity() {
    private var model: FlowkitViewModel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Offline sample data, no network: adb shell am start -n dev.flowkit.android/.MainActivity --ez demo true
        val demo = intent?.getBooleanExtra("demo", false) == true
        // With demo: the connect page while another VPN is on (--ez fakeVpn true).
        val fakeVpn = demo && intent?.getBooleanExtra("fakeVpn", false) == true
        val app = application
        val link = if (savedInstanceState == null) pairLink(intent) else null
        setContent {
            FlowkitTheme {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    val model: FlowkitViewModel = viewModel(
                        factory = viewModelFactory { initializer { FlowkitViewModel(app as Application, demo, fakeVpn) } },
                    )
                    LaunchedEffect(model) {
                        this@MainActivity.model = model
                        link?.let(model::pair)
                    }
                    FlowkitApp(model)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        pairLink(intent)?.let { model?.pair(it) }
    }

    override fun onResume() {
        super.onResume()
        // The user may come back from Settings after installing the certificate.
        model?.refreshCertificate()
    }

    /** `flowkit://pair?…` from the Mac's landing page, or the QR URL itself. */
    private fun pairLink(intent: Intent?): PairLink? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        return intent.dataString?.let(PairLink::parse)
    }
}

@Composable
fun FlowkitApp(model: FlowkitViewModel) {
    val vpnConsent = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        if (result.resultCode == Activity.RESULT_OK) model.startCapture()
    }
    val context = LocalContext.current
    LaunchedEffect(model.captureRequested) {
        if (!model.captureRequested) return@LaunchedEffect
        model.captureRequested = false
        val consent = VpnService.prepare(context)
        if (consent == null) model.startCapture() else vpnConsent.launch(consent)
    }
    if (model.showOnboarding) {
        OnboardingDialog(model)
    }
    OtherVpnDialog(model)
    if (model.scanning) {
        ScanScreen(onLink = model::pair, onClose = { model.scanning = false })
        return
    }
    if (!model.connected) {
        ConnectScreen(model)
        return
    }
    // Hoisted so the list keeps its scroll position while a detail page is open on phones.
    val listState = rememberLazyListState()
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val selected = model.selected
        val listWidth = maxOf(340.dp, maxWidth * 0.4f)
        if (maxWidth >= 720.dp) {
            // Tablet / unfolded: list and detail side by side.
            Row(Modifier.fillMaxSize()) {
                Box(Modifier.width(listWidth).fillMaxHeight()) {
                    SessionScreen(model, listState, highlightSelection = true)
                }
                VerticalDivider()
                Box(Modifier.weight(1f).fillMaxHeight()) {
                    if (selected != null) InspectorScreen(model, selected, onBack = null) else NoSelection()
                }
            }
        } else if (selected != null) {
            BackHandler { model.selectedId = null }
            InspectorScreen(model, selected, onBack = { model.selectedId = null })
        } else {
            SessionScreen(model, listState, highlightSelection = false)
        }
    }
}
