package dev.flowkit.android.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FilterList
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Sensors
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.flowkit.android.core.CodeExport
import dev.flowkit.android.core.Flow
import dev.flowkit.android.core.FlowKind

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SessionScreen(model: FlowkitViewModel, listState: LazyListState, highlightSelection: Boolean) {
    val context = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    // Clearing would also drop favorites, so it asks first (same rule as Mac and iOS).
    var confirmClear by remember { mutableStateOf(false) }
    val filtering = model.onlyPinned || model.onlyErrors
    if (confirmClear) {
        AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text("清空本机列表？") },
            text = { Text("其中 ${model.pinned.size} 条收藏也会一起清除。只清空手机上的列表，Mac 上的记录不受影响。") },
            confirmButton = {
                TextButton(onClick = {
                    confirmClear = false
                    model.clearLocal()
                }) { Text("清空", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { confirmClear = false }) { Text("取消") } },
        )
    }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("网络活动") },
                navigationIcon = {
                    Box {
                        IconButton(onClick = { menu = true }) {
                            Icon(if (filtering) Icons.Filled.FilterList else Icons.Outlined.FilterList, "筛选")
                        }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(
                                text = { Text("只看收藏") },
                                onClick = { model.onlyPinned = !model.onlyPinned },
                                trailingIcon = { Checkbox(model.onlyPinned, null) },
                            )
                            DropdownMenuItem(
                                text = { Text("只看错误") },
                                onClick = { model.onlyErrors = !model.onlyErrors },
                                trailingIcon = { Checkbox(model.onlyErrors, null) },
                            )
                            HorizontalDivider()
                            DropdownMenuItem(
                                text = { Text("清空本机列表", color = MaterialTheme.colorScheme.error) },
                                onClick = {
                                    menu = false
                                    if (model.pinned.isEmpty()) model.clearLocal() else confirmClear = true
                                },
                            )
                            if (model.filtered.isNotEmpty()) {
                                DropdownMenuItem(
                                    text = { Text("导出 HAR") },
                                    onClick = {
                                        menu = false
                                        shareHar(context, model.filtered)
                                    },
                                )
                            }
                        }
                    }
                },
                actions = {
                    IconButton(onClick = { model.openOnboarding(0) }) {
                        Icon(Icons.Outlined.Sensors, "抓包指引")
                    }
                    TextButton(onClick = { model.disconnect() }) { Text("断开") }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (!model.demoMode) CaptureCard(model)
            SearchField(model)
            KindChips(model)
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            val items = model.filtered
            if (items.isEmpty()) {
                EmptyState(waiting = model.flows.isEmpty())
            } else {
                LazyColumn(Modifier.fillMaxSize(), state = listState) {
                    items(items, key = { it.id }) { flow ->
                        FlowListItem(model, flow, highlightSelection && model.selectedId == flow.id)
                        HorizontalDivider(Modifier.padding(start = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
                    }
                }
            }
        }
    }
}

@Composable
private fun CaptureCard(model: FlowkitViewModel) {
    val context = LocalContext.current
    val target = model.captureTarget
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    androidx.compose.material3.Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
    ) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            androidx.compose.foundation.layout.Row(verticalAlignment = Alignment.CenterVertically) {
                AppIconSquare(
                    icon = Icons.Outlined.Sensors,
                    color = when {
                        target == null -> StatusColors.gray
                        model.captureVerified == false -> StatusColors.orange
                        else -> StatusColors.green
                    },
                    size = 30.dp,
                )
                Column(Modifier.padding(start = 12.dp).weight(1f)) {
                    Text(
                        if (target != null) "正在抓这台手机的流量" else "没有抓这台手机",
                        style = MaterialTheme.typography.titleSmall,
                    )
                    Text(
                        when {
                            target == null -> model.captureError
                                ?: if (dev.flowkit.android.capture.CaptureStatus.supported) "列表只显示 Mac 抓到的其他设备流量" else "Android 9 及更早需要手动设置 Wi-Fi 代理"
                            model.captureVerified == null -> "正在确认流量是否经过 Mac…"
                            model.captureVerified == true -> "已确认经过 ${model.macName ?: target}"
                            else -> "没检测到流量经过 Mac，确认 Mac 仍在抓包"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = muted,
                    )
                }
                if (target != null) {
                    TextButton(onClick = { model.stopCapture() }) { Text("停止") }
                } else if (dev.flowkit.android.capture.CaptureStatus.supported) {
                    TextButton(onClick = { model.request(ConnectStep.Capture) }) { Text("开始") }
                }
            }
            when {
                model.certInstalled == true -> androidx.compose.foundation.layout.Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(Icons.Outlined.CheckCircle, null, Modifier.size(14.dp), tint = StatusColors.green)
                    Text("Flowkit 证书已安装", style = MaterialTheme.typography.bodySmall, color = StatusColors.green)
                }
                model.certNeedsSettings -> androidx.compose.foundation.layout.Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "证书已存到「下载/${dev.flowkit.android.capture.CertInstaller.FILE_NAME}」。到 设置 → 安全 → 加密与凭据 → 安装证书 → CA 证书 里选择它。",
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = { dev.flowkit.android.capture.CertInstaller.openSecuritySettings(context) }) { Text("打开设置") }
                }
                model.certInstalled == false -> androidx.compose.foundation.layout.Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "还没装 Flowkit 证书，HTTPS 内容无法解密",
                        style = MaterialTheme.typography.bodySmall,
                        color = StatusColors.orange,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = { model.installCertificate() }) { Text("安装证书") }
                }
            }
        }
    }
}

@Composable
private fun SearchField(model: FlowkitViewModel) {
    TextField(
        value = model.search,
        onValueChange = { model.search = it },
        placeholder = { Text("搜索 URL、状态码") },
        leadingIcon = { Icon(Icons.Outlined.Search, null) },
        trailingIcon = {
            if (model.search.isNotEmpty()) {
                IconButton(onClick = { model.search = "" }) { Icon(Icons.Outlined.Close, "清除") }
            }
        },
        singleLine = true,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false),
        shape = RoundedCornerShape(28.dp),
        colors = TextFieldDefaults.colors(
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
            disabledIndicatorColor = Color.Transparent,
            focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
            unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        ),
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
    )
}

private val chipKinds = listOf(
    // Same order as the Mac sidebar and iOS chips.
    FlowKind.JSON, FlowKind.DOCUMENT, FlowKind.IMAGE, FlowKind.SCRIPT, FlowKind.STYLE, FlowKind.WEBSOCKET, FlowKind.MEDIA, FlowKind.OTHER,
)

@Composable
private fun KindChips(model: FlowkitViewModel) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item { Chip("全部", model.kindFilter == null) { model.kindFilter = null } }
        items(chipKinds) { kind ->
            val selected = model.kindFilter == kind
            val label = when (kind) {
                FlowKind.JSON -> "接口 JSON"
                FlowKind.DOCUMENT -> "网页"
                else -> kind.title
            }
            Chip(label, selected) { model.kindFilter = if (selected) null else kind }
        }
    }
}

@Composable
private fun Chip(title: String, selected: Boolean, onClick: () -> Unit) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        label = { Text(title) },
        shape = RoundedCornerShape(50),
        colors = FilterChipDefaults.filterChipColors(
            selectedContainerColor = MaterialTheme.colorScheme.primary,
            selectedLabelColor = MaterialTheme.colorScheme.onPrimary,
        ),
    )
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
private fun FlowListItem(model: FlowkitViewModel, flow: Flow, selected: Boolean) {
    val context = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    val pinned = flow.id in model.pinned
    val swipe = rememberSwipeToDismissBoxState(
        confirmValueChange = { value ->
            if (value == SwipeToDismissBoxValue.StartToEnd) model.togglePin(flow.id)
            false // Never dismiss: swiping only toggles the star.
        },
        positionalThreshold = { it * 0.35f },
    )
    SwipeToDismissBox(
        state = swipe,
        enableDismissFromEndToStart = false,
        backgroundContent = {
            Box(
                Modifier.fillMaxSize().background(StatusColors.orange).padding(start = 20.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Icon(if (pinned) Icons.Outlined.StarOutline else Icons.Filled.Star, if (pinned) "取消收藏" else "收藏", tint = Color.White)
            }
        },
    ) {
        Box {
            FlowRow(
                flow = flow,
                pinned = pinned,
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        // Same selection tint as the Mac `FlowColors.rowHighlight`.
                        if (selected) {
                            MaterialTheme.colorScheme.primary.copy(alpha = if (isSystemInDarkTheme()) 0.18f else 0.10f)
                                .compositeOver(MaterialTheme.colorScheme.surface)
                        } else {
                            MaterialTheme.colorScheme.surface
                        },
                    )
                    .combinedClickable(
                        onClick = { model.selectedId = flow.id },
                        onLongClick = { menu = true },
                    ),
            )
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text("复制 URL") }, onClick = {
                    menu = false
                    copyText(context, flow.urlString)
                })
                DropdownMenuItem(text = { Text("复制为 cURL") }, onClick = {
                    menu = false
                    copyText(context, CodeExport.render(CodeExport.Language.CURL, flow))
                })
                DropdownMenuItem(text = { Text(if (pinned) "取消收藏" else "收藏") }, onClick = {
                    menu = false
                    model.togglePin(flow.id)
                })
            }
        }
    }
}

@Composable
private fun EmptyState(waiting: Boolean) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Icon(if (waiting) Icons.Outlined.Sensors else Icons.Outlined.Search, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(
            if (waiting) "等待流量…" else "没有符合条件的记录",
            style = MaterialTheme.typography.titleMedium,
            modifier = Modifier.padding(top = 12.dp),
        )
        Text(
            if (waiting) "在手机上打开网页或 App，经过 Mac 的请求会实时出现在这里。" else "换个分类或清除搜索。",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 6.dp),
        )
    }
}
