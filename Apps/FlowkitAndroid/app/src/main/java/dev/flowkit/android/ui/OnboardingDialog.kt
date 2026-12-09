package dev.flowkit.android.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.DataObject
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Sensors
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.flowkit.android.R
import dev.flowkit.android.capture.CertInstaller
import kotlinx.coroutines.launch

@Composable
fun OnboardingDialog(model: FlowkitViewModel) {
    val pagerState = rememberPagerState(initialPage = model.onboardingStep.coerceIn(0, 2), pageCount = { 3 })
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    LaunchedEffect(model.onboardingStep) {
        val target = model.onboardingStep.coerceIn(0, 2)
        if (pagerState.currentPage != target) {
            pagerState.animateScrollToPage(target)
        }
    }

    Dialog(
        onDismissRequest = { model.finishOnboarding() },
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 24.dp),
            shape = RoundedCornerShape(24.dp),
            color = MaterialTheme.colorScheme.background,
            tonalElevation = 2.dp,
        ) {
            Column(modifier = Modifier.fillMaxWidth().padding(20.dp)) {
                // Header row + 3-segment progress rail
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "步骤 ${pagerState.currentPage + 1} / 3",
                        style = MaterialTheme.typography.labelMedium,
                        fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    TextButton(onClick = { model.finishOnboarding() }) {
                        Text("跳过")
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth().padding(bottom = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    repeat(3) { index ->
                        val color = when {
                            index < pagerState.currentPage -> StatusColors.green
                            index == pagerState.currentPage -> MaterialTheme.colorScheme.primary
                            else -> MaterialTheme.colorScheme.surfaceVariant
                        }
                        Box(
                            Modifier
                                .weight(1f)
                                .height(4.dp)
                                .clip(CircleShape)
                                .background(color),
                        )
                    }
                }

                HorizontalPager(
                    state = pagerState,
                    modifier = Modifier.fillMaxWidth().height(390.dp),
                ) { page ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState()),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        when (page) {
                            0 -> WelcomePage()
                            1 -> PairMacPage()
                            else -> CertificatePage(onOpenSecurity = { CertInstaller.openSecuritySettings(context) })
                        }
                    }
                }

                Spacer(Modifier.height(14.dp))

                // Bottom CTA Row
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (pagerState.currentPage > 0) {
                        OutlinedButton(
                            onClick = {
                                scope.launch { pagerState.animateScrollToPage(pagerState.currentPage - 1) }
                            },
                            modifier = Modifier.height(48.dp),
                        ) {
                            Text("上一步")
                        }
                    }
                    Button(
                        onClick = {
                            if (pagerState.currentPage < 2) {
                                scope.launch { pagerState.animateScrollToPage(pagerState.currentPage + 1) }
                            } else {
                                model.finishOnboarding()
                            }
                        },
                        modifier = Modifier.weight(1f).height(48.dp),
                        shape = RoundedCornerShape(14.dp),
                    ) {
                        Text(
                            if (pagerState.currentPage < 2) "下一步" else "开始连接 Mac",
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun WelcomePage() {
    Image(
        painter = painterResource(R.drawable.app_logo),
        contentDescription = null,
        modifier = Modifier.size(58.dp).clip(RoundedCornerShape(14.dp)),
    )
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("欢迎使用 Flowkit", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            "扫码一键把手机流量交给 Mac 抓包，手机端同步查看与分析。",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
    }
    Card {
        Column {
            GuideFeatureRow(
                icon = Icons.Outlined.QrCodeScanner,
                color = StatusColors.blue,
                title = "扫码自动设置代理",
                detail = "无需手动改 Wi-Fi 代理，扫 Mac 二维码立即连入开始抓包。",
            )
            InsetHairline()
            GuideFeatureRow(
                icon = Icons.Outlined.DataObject,
                color = StatusColors.green,
                title = "实时看格式化 JSON",
                detail = "直接浏览响应正文、图片预览、参数、Cookie 与分段耗时。",
            )
            InsetHairline()
            GuideFeatureRow(
                icon = Icons.Outlined.AutoFixHigh,
                color = StatusColors.indigo,
                title = "配合 Mac 改写与 Mock",
                detail = "在 Mac 配置 Rewrite、本地 Mock 与断点，手机流量实时生效。",
            )
        }
    }
}

@Composable
private fun PairMacPage() {
    AppIconSquare(icon = Icons.Outlined.Sensors, color = StatusColors.teal, size = 50.dp)
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("第一步：扫码连上 Mac", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            "确保手机与 Mac 连在同一个 Wi-Fi 下。",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
    Card {
        Column {
            NumberedStepRow(
                index = 1,
                color = StatusColors.blue,
                title = "Mac 端开启手机连接",
                detail = "在 Mac 版 Flowkit 顶栏点击「手机」，开启「允许手机连接」并启动抓包。",
            )
            InsetHairline()
            NumberedStepRow(
                index = 2,
                color = StatusColors.teal,
                title = "本机点击「扫码一键配对」",
                detail = "扫描 Mac 上显示的二维码，自动填入地址与配对凭证。",
            )
            InsetHairline()
            NumberedStepRow(
                index = 3,
                color = StatusColors.green,
                title = "允许创建本地代理 VPN",
                detail = "该 VPN 不转发数据，仅自动将系统代理指向 Mac（Android 10+ 支持）。",
            )
        }
    }
}

@Composable
private fun CertificatePage(onOpenSecurity: () -> Unit) {
    AppIconSquare(icon = Icons.Outlined.Lock, color = StatusColors.orange, size = 50.dp)
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("第二步：安装 CA 证书", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            "安装 Flowkit CA 证书后，才能解密查看 HTTPS 明文内容。",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
    }
    Card {
        Column {
            NumberedStepRow(
                index = 1,
                color = StatusColors.orange,
                title = "配对后按提示下载证书",
                detail = "连上 Mac 后会话页顶部会提示一键安装 Flowkit CA 证书。",
            )
            InsetHairline()
            NumberedStepRow(
                index = 2,
                color = StatusColors.blue,
                title = "在系统安全设置中导入",
                detail = "前往 设置 → 安全 → 加密与凭据 → 安装证书 → CA 证书，选择下载好的证书文件。",
            )
            InsetHairline()
            NumberedStepRow(
                index = 3,
                color = StatusColors.gray,
                title = "关于 Android 7+ 证书范围",
                detail = "用户安装的 CA 证书对 Chrome 等浏览器及声明信任用户证书的调试版 App 生效。",
            )
        }
    }
    OutlinedButton(onClick = onOpenSecurity) {
        androidx.compose.material3.Icon(Icons.Outlined.Security, null, Modifier.size(18.dp))
        Text("打开系统安全设置", Modifier.padding(start = 6.dp))
    }
}

@Composable
private fun GuideFeatureRow(icon: ImageVector, color: Color, title: String, detail: String) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top,
    ) {
        AppIconSquare(icon = icon, color = color, size = 32.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun NumberedStepRow(index: Int, color: Color, title: String, detail: String) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Box(
            Modifier.size(24.dp).background(color, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Text("$index", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Color.White)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun InsetHairline() {
    HorizontalDivider(
        modifier = Modifier.padding(start = 52.dp),
        thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.outlineVariant,
    )
}
