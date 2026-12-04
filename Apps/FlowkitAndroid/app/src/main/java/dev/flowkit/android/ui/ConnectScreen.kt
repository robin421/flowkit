package dev.flowkit.android.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.Wifi
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import dev.flowkit.android.R
import dev.flowkit.android.net.DiscoveredMac

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ConnectScreen(model: FlowkitViewModel) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val context = LocalContext.current
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = { LargeTopAppBar(title = { Text("Flowkit") }, scrollBehavior = scroll) },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
            LazyColumn(
                modifier = Modifier.widthIn(max = 640.dp).fillMaxWidth().imePadding(),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 32.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                item { HeaderCard(model) }
                item { ScanCard(model) }
                if (model.discovered.isNotEmpty()) {
                    item {
                        Section("附近的 Mac") {
                            model.discovered.forEach { mac -> DiscoveredRow(model, mac) }
                        }
                    }
                }
                item { ConnectionForm(model) }
                item { FirstUse(model, context) }
            }
        }
    }
}

@Composable
private fun HeaderCard(model: FlowkitViewModel) {
    Card {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Image(
                painterResource(R.drawable.app_logo),
                contentDescription = null,
                modifier = Modifier.size(52.dp).clip(RoundedCornerShape(12.dp)),
            )
            Column(Modifier.padding(start = 14.dp).weight(1f)) {
                Text("连接 Mac 上的 Flowkit", style = MaterialTheme.typography.titleMedium)
                Text(
                    model.status,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (model.connecting) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        }
    }
}

@Composable
private fun ScanCard(model: FlowkitViewModel) {
    Card {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("扫码配对", style = MaterialTheme.typography.titleMedium)
            Text(
                "在 Mac 的 Flowkit 里点「手机」，扫面板上的二维码。App 会自动连接 Mac，" +
                    "把这台手机的流量交给 Mac 抓取，并引导你安装证书。",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Button(
                onClick = { model.scanning = true },
                enabled = !model.pairing && !model.connecting,
                modifier = Modifier.fillMaxWidth().height(48.dp),
            ) {
                if (model.pairing) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = MaterialTheme.colorScheme.onPrimary)
                    Text("正在配对…", Modifier.padding(start = 10.dp), fontWeight = FontWeight.SemiBold)
                } else {
                    Icon(Icons.Outlined.QrCodeScanner, null, Modifier.size(20.dp))
                    Text("扫码配对", Modifier.padding(start = 8.dp), fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

@Composable
private fun DiscoveredRow(model: FlowkitViewModel, mac: DiscoveredMac) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable {
                model.use(mac)
                if (model.password.isNotEmpty()) model.connect()
            }
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Outlined.Computer, null, tint = MaterialTheme.colorScheme.primary)
        Column(Modifier.padding(start = 14.dp).weight(1f)) {
            Text(mac.name, style = MaterialTheme.typography.bodyLarge)
            Text(
                "${mac.host}:${mac.port}",
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (model.host == mac.host) Icon(Icons.Filled.Check, "已选", tint = MaterialTheme.colorScheme.primary)
    }
}

@Composable
private fun ConnectionForm(model: FlowkitViewModel) {
    var reveal by rememberSaveable { mutableStateOf(false) }
    Section("手动连接", footer = "在 Mac 的 Flowkit 里点「手机」，打开「允许手机连接」后能看到这些信息。手动连接只查看 Mac 抓到的流量，连上后可以在会话页开启抓这台手机。") {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(
                value = model.host,
                onValueChange = { model.host = it },
                label = { Text("IP") },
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
                label = { Text("密码") },
                placeholder = { Text("Mac 上显示的密码") },
                singleLine = true,
                visualTransformation = if (reveal) VisualTransformation.None else PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go, autoCorrectEnabled = false),
                keyboardActions = KeyboardActions(onGo = { model.connect() }),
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
                onClick = { model.connect() },
                enabled = !model.connecting,
                modifier = Modifier.fillMaxWidth().height(48.dp),
            ) {
                Text(if (model.connecting) "正在连接…" else "连接", fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun FirstUse(model: FlowkitViewModel, context: Context) {
    Section(
        "第一次使用",
        footer = "Android 7 起，App 默认只信任系统证书：手动装的 CA 对 Chrome 等浏览器和声明了信任用户证书的调试版 App 生效。",
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Step(1, "手机和 Mac 连同一个 Wi-Fi，Mac 上的 Flowkit 正在抓包并允许手机连接。")
            Step(2, "点上面的「扫码配对」扫 Mac 上的二维码，允许 Flowkit 创建 VPN。这个 VPN 不转发数据，只把系统代理指向 Mac。")
            Step(3, "按提示安装 Flowkit CA 证书，HTTPS 才能解密。也可以用浏览器打开下面的地址下载，再到 设置 → 安全 → 加密与凭据 → 安装证书 → CA 证书 里选择。")
            if (!dev.flowkit.android.capture.CaptureStatus.supported) {
                Step(4, "这台手机是 Android 9 或更早，不能自动设置代理：请在 设置 → WLAN → 当前网络 → 修改 → 代理 里选「手动」，填 Mac 的 IP 和端口。")
            }
            val certUrl = model.certUrl
            if (certUrl.isNotEmpty()) {
                TextButton(
                    onClick = { open(context, Intent(Intent.ACTION_VIEW, Uri.parse(certUrl))) },
                    contentPadding = PaddingValues(horizontal = 0.dp),
                ) {
                    Icon(Icons.Outlined.Shield, null, Modifier.size(18.dp))
                    Text(
                        certUrl,
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.padding(start = 8.dp),
                    )
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { open(context, Intent(Settings.ACTION_WIFI_SETTINGS)) }) {
                    Icon(Icons.Outlined.Wifi, null, Modifier.size(18.dp))
                    Text("WLAN 设置", Modifier.padding(start = 6.dp))
                }
                OutlinedButton(onClick = { open(context, Intent(Settings.ACTION_SECURITY_SETTINGS)) }) {
                    Icon(Icons.Outlined.Security, null, Modifier.size(18.dp))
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
private fun Step(index: Int, text: String) {
    Row(verticalAlignment = Alignment.Top) {
        Box(
            Modifier.size(22.dp).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.1f), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Text("$index", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
        }
        Text(text, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(start = 10.dp).weight(1f))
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
