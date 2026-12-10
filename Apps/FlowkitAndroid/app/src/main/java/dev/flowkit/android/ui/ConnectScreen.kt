package dev.flowkit.android.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.HelpOutline
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import dev.flowkit.android.net.DiscoveredMac

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ConnectScreen(model: FlowkitViewModel) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val context = LocalContext.current
    var manualExpanded by rememberSaveable { mutableStateOf(false) }

    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            LargeTopAppBar(
                title = { Text("Flowkit", fontWeight = FontWeight.Bold) },
                actions = {
                    IconButton(onClick = { model.openOnboarding(0) }) {
                        Icon(Icons.AutoMirrored.Outlined.HelpOutline, "配置向导")
                    }
                },
                colors = TopAppBarDefaults.largeTopAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                    scrolledContainerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                ),
                scrollBehavior = scroll,
            )
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
            LazyColumn(
                modifier = Modifier.widthIn(max = 640.dp).fillMaxWidth().imePadding(),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 36.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                // First thing on the page, same as iOS: with another VPN on, nothing below can work.
                if (model.showsVpnWarning) {
                    item { OtherVpnBanner() }
                }

                // 2x2 Quantumult X Style Control Tiles
                item { ControlTilesGrid(model, onExpandManual = { manualExpanded = true }) }

                // Primary Focal Card: Scan QR to Pair
                item { ScanHeroCard(model) }

                // Inline error banner, same as iOS (hidden while pairing/connecting)
                model.connectError?.takeIf { !model.connecting && !model.pairing }?.let { error ->
                    item { ConnectErrorBanner(error) }
                }

                // Nearby Macs Auto-Discovery
                item { NearbyMacsSection(model, onNeedPassword = { manualExpanded = true }) }

                // Collapsible Manual Connection Card
                item {
                    CollapsibleManualSection(
                        model = model,
                        expanded = manualExpanded,
                        onToggle = { manualExpanded = !manualExpanded },
                    )
                }

                // Compact Quick Settings & Certificate Link
                item { QuickHelpRow(model, context) }
            }
        }
    }
}

@Composable
private fun ControlTilesGrid(model: FlowkitViewModel, onExpandManual: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ControlTile(
                icon = Icons.Outlined.QrCodeScanner,
                color = StatusColors.blue,
                title = "扫码配对 Mac",
                subtitle = if (model.pairing) "正在配对…" else "自动设置系统代理",
                active = true,
                onClick = { model.request(ConnectStep.Scan) },
                modifier = Modifier.weight(1f),
            )
            ControlTile(
                icon = Icons.Outlined.Computer,
                color = StatusColors.green,
                title = "附近的 Mac",
                subtitle = if (model.discovered.isEmpty()) "正在局域网寻找…" else "发现 ${model.discovered.size} 台设备",
                active = model.discovered.isNotEmpty(),
                onClick = {
                    model.discovered.firstOrNull()?.let {
                        if (model.password.isNotEmpty()) {
                            model.request(ConnectStep.UseMac(it))
                        } else {
                            model.use(it)
                            onExpandManual()
                        }
                    }
                },
                modifier = Modifier.weight(1f),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ControlTile(
                icon = Icons.Outlined.Lock,
                color = StatusColors.orange,
                title = "HTTPS 证书",
                subtitle = "安装与生效说明",
                active = model.certInstalled == true,
                onClick = { model.openOnboarding(2) },
                modifier = Modifier.weight(1f),
            )
            ControlTile(
                icon = Icons.Outlined.AutoAwesome,
                color = StatusColors.indigo,
                title = "功能与向导",
                subtitle = "3 步上手 Flowkit",
                active = false,
                onClick = { model.openOnboarding(0) },
                modifier = Modifier.weight(1f),
            )
        }
    }
}

/** Opens Android's VPN settings; the page updates by itself when the VPN goes off. */
@Composable
private fun OtherVpnBanner() {
    val tint = StatusColors.orange
    val context = LocalContext.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(tint.copy(alpha = 0.12f))
            .clickable { openVpnSettings(context) }
            .padding(14.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Warning, null, Modifier.size(18.dp), tint = tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("手机 VPN 正在运行，请先关掉", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
            Text(
                "Flowkit 靠本地代理 VPN 抓包，Android 同时只能开一个 VPN。",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Text("去关掉", style = MaterialTheme.typography.labelLarge, color = tint)
    }
}

internal fun openVpnSettings(context: Context) {
    try {
        context.startActivity(Intent(Settings.ACTION_VPN_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    } catch (_: ActivityNotFoundException) {
        context.startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/** Same question as the iOS VPN sheet, asked before scanning, connecting or starting capture. */
@Composable
fun OtherVpnDialog(model: FlowkitViewModel) {
    if (model.vpnPrompt == null) return
    val context = LocalContext.current
    AlertDialog(
        onDismissRequest = { model.vpnPrompt = null },
        icon = { Icon(Icons.Filled.Warning, null, tint = StatusColors.orange) },
        title = { Text("先关掉手机上的 VPN") },
        text = {
            Text(
                "检测到其他 VPN 正在运行。Flowkit 开启本地代理 VPN 时，系统会把它断开；" +
                    "如果它设了「始终开启」，Flowkit 会启动失败。\n\n关掉后回到这里，会自动继续刚才的操作。",
            )
        },
        confirmButton = { TextButton(onClick = { openVpnSettings(context) }) { Text("去关掉") } },
        dismissButton = {
            Row {
                TextButton(onClick = { model.vpnPrompt = null }) { Text("取消") }
                TextButton(onClick = { model.replaceOtherVpn() }) { Text("继续（替换它）") }
            }
        },
    )
}

@Composable
private fun ConnectErrorBanner(error: String) {
    val tint = StatusColors.orange
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(tint.copy(alpha = 0.12f), RoundedCornerShape(14.dp))
            .padding(14.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Warning, null, Modifier.size(18.dp), tint = tint)
        Text(error, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurface)
    }
}

@Composable
private fun ScanHeroCard(model: FlowkitViewModel) {
    Card {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                AppIconSquare(icon = Icons.Outlined.QrCodeScanner, color = StatusColors.teal, size = 38.dp)
                Column(Modifier.weight(1f)) {
                    Text("扫码一键配对 Mac", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(
                        model.status,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                if (model.connecting || model.pairing) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                }
            }
            Text(
                "在 Mac 版 Flowkit 侧栏点「连接手机」，扫二维码即可自动连接并通过本地代理抓取手机流量，无需手改 Wi-Fi。",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Button(
                onClick = { model.request(ConnectStep.Scan) },
                enabled = !model.pairing && !model.connecting,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth().height(46.dp),
            ) {
                Icon(Icons.Outlined.QrCodeScanner, null, Modifier.size(19.dp))
                Text(
                    when {
                        model.pairing -> "正在配对 Mac…"
                        model.connecting -> "正在连接…"
                        else -> "扫描 Mac 二维码连接"
                    },
                    Modifier.padding(start = 8.dp),
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }
    }
}

@Composable
private fun NearbyMacsSection(model: FlowkitViewModel, onNeedPassword: () -> Unit) {
    Section("附近的 Mac") {
        if (model.discovered.isEmpty()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                AppIconSquare(icon = Icons.Outlined.Computer, color = StatusColors.gray, size = 30.dp)
                Column(Modifier.weight(1f)) {
                    Text("等待发现局域网内的 Mac", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Text(
                        "在 Mac 上打开「允许手机连接」后会自动出现在这里",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
            }
        } else {
            model.discovered.forEachIndexed { idx, mac ->
                if (idx > 0) {
                    HorizontalDivider(Modifier.padding(start = 58.dp), thickness = 0.5.dp, color = MaterialTheme.colorScheme.outlineVariant)
                }
                DiscoveredRow(model, mac, onNeedPassword)
            }
        }
    }
}

@Composable
private fun DiscoveredRow(model: FlowkitViewModel, mac: DiscoveredMac, onNeedPassword: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable {
                if (model.password.isNotEmpty()) {
                    model.request(ConnectStep.UseMac(mac))
                } else {
                    model.use(mac)
                    onNeedPassword()
                }
            }
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        AppIconSquare(icon = Icons.Outlined.Computer, color = StatusColors.green, size = 30.dp)
        Column(Modifier.padding(start = 12.dp).weight(1f)) {
            Text(mac.name, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
            Text(
                "${mac.host}:${mac.port}",
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (model.host == mac.host) {
            Icon(Icons.Filled.Check, "已选", tint = MaterialTheme.colorScheme.primary)
        } else {
            Text("连接", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
private fun CollapsibleManualSection(
    model: FlowkitViewModel,
    expanded: Boolean,
    onToggle: () -> Unit,
) {
    var reveal by rememberSaveable { mutableStateOf(false) }
    Card {
        Column {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onToggle)
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                AppIconSquare(icon = Icons.Outlined.Tune, color = StatusColors.gray, size = 28.dp)
                Column(Modifier.weight(1f)) {
                    Text("手动输入 IP、端口与密码", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    if (!expanded && model.host.isNotEmpty()) {
                        Text(
                            "${model.host}:${model.portText}",
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Icon(
                    if (expanded) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore,
                    contentDescription = if (expanded) "收起" else "展开",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (expanded) {
                HorizontalDivider(Modifier.padding(start = 56.dp), thickness = 0.5.dp, color = MaterialTheme.colorScheme.outlineVariant)
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedTextField(
                        value = model.host,
                        onValueChange = { model.host = it },
                        label = { Text("IP 地址") },
                        placeholder = { Text("192.168.1.10") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next, autoCorrectEnabled = false),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = model.portText,
                        onValueChange = { text -> model.portText = text.filter(Char::isDigit).take(5) },
                        label = { Text("端口") },
                        placeholder = { Text("8899") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Next),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = model.password,
                        onValueChange = { model.password = it },
                        label = { Text("配对密码") },
                        placeholder = { Text("Mac 上显示的密码") },
                        singleLine = true,
                        visualTransformation = if (reveal) VisualTransformation.None else PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go, autoCorrectEnabled = false),
                        keyboardActions = KeyboardActions(onGo = { model.request(ConnectStep.Connect) }),
                        trailingIcon = {
                            IconButton(onClick = { reveal = !reveal }) {
                                Icon(
                                    if (reveal) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                                    if (reveal) "隐藏密码" else "显示密码",
                                )
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Button(
                        onClick = { model.request(ConnectStep.Connect) },
                        enabled = !model.connecting,
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth().height(46.dp),
                    ) {
                        Text(if (model.connecting) "正在连接…" else "连接 Mac", fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

@Composable
private fun QuickHelpRow(model: FlowkitViewModel, context: Context) {
    Card {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val certUrl = model.certUrl
            if (certUrl.isNotEmpty()) {
                TextButton(
                    onClick = { open(context, Intent(Intent.ACTION_VIEW, Uri.parse(certUrl))) },
                    contentPadding = PaddingValues(horizontal = 4.dp),
                ) {
                    Icon(Icons.Outlined.Shield, null, Modifier.size(18.dp))
                    Text(
                        "下载证书：$certUrl",
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.padding(start = 6.dp),
                    )
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                    onClick = { open(context, Intent(Settings.ACTION_WIFI_SETTINGS)) },
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Outlined.Wifi, null, Modifier.size(17.dp))
                    Text("WLAN 设置", Modifier.padding(start = 6.dp))
                }
                OutlinedButton(
                    onClick = { open(context, Intent(Settings.ACTION_SECURITY_SETTINGS)) },
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Outlined.Security, null, Modifier.size(17.dp))
                    Text("安全设置", Modifier.padding(start = 6.dp))
                }
            }
        }
    }
}

private fun open(context: Context, intent: Intent) {
    try {
        context.startActivity(intent)
    } catch (_: ActivityNotFoundException) {
    }
}

@Composable
fun Card(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        tonalElevation = 0.dp,
        content = content,
    )
}

@Composable
fun Section(title: String?, footer: String? = null, content: @Composable () -> Unit) {
    Column {
        if (title != null) {
            Text(
                title,
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, bottom = 6.dp),
            )
        }
        Card { Column { content() } }
        if (footer != null) {
            Spacer(Modifier.height(6.dp))
            Text(
                footer,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
    }
}
