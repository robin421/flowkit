package dev.flowkit.android.ui

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.AltRoute
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.PauseCircle
import androidx.compose.material.icons.outlined.ManageSearch
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.flowkit.android.core.BodyPresentation
import dev.flowkit.android.core.ByteText
import dev.flowkit.android.core.CodeExport
import dev.flowkit.android.core.Flow
import dev.flowkit.android.core.FlowPhase
import dev.flowkit.android.core.HttpMessage
import dev.flowkit.android.core.Inspect
import dev.flowkit.android.core.KeyValue
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val timeFormat = DateTimeFormatter.ofPattern("HH:mm:ss").withZone(ZoneId.systemDefault())

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InspectorScreen(model: FlowkitViewModel, flow: Flow, onBack: (() -> Unit)?) {
    val context = LocalContext.current
    var section by rememberSaveable(flow.id) {
        val hasResponseBody = (flow.responseFinal ?: flow.responseOriginal)?.body?.isNotEmpty() == true
        mutableIntStateOf(if (hasResponseBody) 2 else 0)
    }
    var showOriginal by rememberSaveable(flow.id) { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var codeDialog by remember { mutableStateOf(false) }
    val pinned = flow.id in model.pinned

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(flow.host, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "返回") }
                    }
                },
                actions = {
                    Box {
                        IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, "更多") }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text("复制 URL") }, onClick = {
                                menu = false
                                copyText(context, flow.urlString)
                            })
                            DropdownMenuItem(text = { Text("复制为代码…") }, onClick = {
                                menu = false
                                codeDialog = true
                            })
                            DropdownMenuItem(text = { Text("复制响应正文") }, onClick = {
                                menu = false
                                copyText(context, Inspect.bodyText(flow.responseFinal ?: flow.responseOriginal) ?: "")
                            })
                            DropdownMenuItem(text = { Text("导出 HAR") }, onClick = {
                                menu = false
                                shareHar(context, listOf(flow))
                            })
                            DropdownMenuItem(text = { Text(if (pinned) "取消收藏" else "收藏") }, onClick = {
                                menu = false
                                model.togglePin(flow.id)
                            })
                        }
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            if (flow.phase == FlowPhase.WAITING_BREAKPOINT) {
                item {
                    Card {
                        Note(Icons.Outlined.PauseCircle, "在 Mac 上等待断点。Mac 放行、丢弃或 120 秒后才会继续。", StatusColors.orange)
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val labels = listOf("概览", "请求", "响应")
                    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                        labels.forEachIndexed { index, label ->
                            SegmentedButton(
                                selected = section == index,
                                onClick = { section = index },
                                shape = SegmentedButtonDefaults.itemShape(index, labels.size),
                                icon = {},
                            ) { Text(label) }
                        }
                    }
                    if (section != 0 && changed(flow, section)) {
                        Card {
                            Row(
                                Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("查看改动前的原始内容", Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                                Switch(showOriginal, { showOriginal = it })
                            }
                        }
                    }
                }
            }
            when (section) {
                0 -> overview(flow)
                1 -> message(flow, response = false, showOriginal = showOriginal)
                else -> message(flow, response = true, showOriginal = showOriginal)
            }
        }
    }

    if (codeDialog) {
        AlertDialog(
            onDismissRequest = { codeDialog = false },
            title = { Text("复制为代码") },
            text = {
                Column {
                    CodeExport.Language.entries.forEach { language ->
                        Text(
                            language.title,
                            style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    codeDialog = false
                                    copyText(context, CodeExport.render(language, flow))
                                }
                                .padding(vertical = 12.dp),
                        )
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { codeDialog = false }) { Text("取消") } },
        )
    }
}

private fun changed(flow: Flow, section: Int): Boolean {
    if (section == 2) {
        val original = flow.responseOriginal ?: return false
        val final = flow.responseFinal ?: return false
        return original != final
    }
    return flow.rewritten && !flow.requestOriginal.body.contentEquals(flow.requestFinal.body)
}

private fun androidx.compose.foundation.lazy.LazyListScope.overview(flow: Flow) {
    item {
        Section(null) {
            SelectionContainer {
                Text(
                    flow.urlString,
                    style = MaterialTheme.typography.bodySmall,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.padding(16.dp),
                )
            }
            Divider()
            Labeled("方法", flow.method)
            Labeled("状态", flow.statusCode?.toString() ?: "—")
            Labeled("类型", flow.contentType.ifEmpty { flow.kind.title })
            Labeled("耗时", flow.durationText)
            Labeled("响应大小", flow.sizeText)
            if (flow.requestSize > 0) Labeled("请求大小", ByteText.format(flow.requestSize))
            Labeled("时间", timeFormat.format(flow.startedAt), last = true)
        }
    }
    flow.timing?.let { timing ->
        item {
            Section("耗时分段") {
                Labeled("连接", "${Math.round(timing.connectMs)} ms")
                Labeled("等待首字节", "${Math.round(timing.waitMs)} ms")
                Labeled("下载", "${Math.round(timing.receiveMs)} ms", last = true)
            }
        }
    }
    if (flow.rewritten || flow.mappedNote != null || flow.breakpointNote != null || flow.error != null) {
        item {
            Section("备注") {
                flow.mappedNote?.let { Note(Icons.Outlined.AltRoute, it) }
                if (flow.rewritten) Note(Icons.Outlined.AutoFixHigh, "规则或断点改过这条请求")
                flow.breakpointNote?.takeIf { it.isNotEmpty() }?.let { Note(Icons.Outlined.PauseCircle, it) }
                flow.error?.takeIf { it.isNotEmpty() }?.let { Note(Icons.Outlined.ErrorOutline, it, StatusColors.red) }
            }
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.message(flow: Flow, response: Boolean, showOriginal: Boolean) {
    val message: HttpMessage? = if (response) {
        if (showOriginal) flow.responseOriginal else flow.responseFinal ?: flow.responseOriginal
    } else {
        if (showOriginal) flow.requestOriginal else flow.requestFinal
    }
    if (response && message == null) {
        item {
            Card {
                Text(
                    "还没有响应",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(16.dp),
                )
            }
        }
        return
    }
    // Show formatted body first so users immediately inspect JSON/image payloads without scrolling past headers.
    body(message)
    if (!response) table("URL 参数", Inspect.query(flow.path))
    if (!response) table("表单", Inspect.form(message))
    table("头部", Inspect.headers(message))
    table("Cookie", if (response) Inspect.responseCookies(message) else Inspect.requestCookies(message))
}

private fun androidx.compose.foundation.lazy.LazyListScope.table(title: String, rows: List<KeyValue>) {
    if (rows.isEmpty()) return
    item(key = "table-$title") {
        Section("$title ${rows.size}") {
            rows.forEachIndexed { index, row ->
                KeyValueRow(row)
                if (index < rows.lastIndex) Divider()
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun KeyValueRow(row: KeyValue) {
    val context = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    Box {
        Column(
            Modifier
                .fillMaxWidth()
                .combinedClickable(onClick = {}, onLongClick = { menu = true })
                .padding(horizontal = 16.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                row.name,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(row.value, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace)
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text("复制值") }, onClick = {
                menu = false
                copyText(context, row.value)
            })
            DropdownMenuItem(text = { Text("复制 Name: Value") }, onClick = {
                menu = false
                copyText(context, "${row.name}: ${row.value}")
            })
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.body(message: HttpMessage?) {
    val presentation = BodyPresentation.make(message)
    if (presentation.kind == BodyPresentation.Kind.EMPTY && presentation.text.isEmpty()) return
    item(key = "body") {
        Section("正文 · ${ByteText.format(message?.body?.size ?: 0)}") {
            val data = presentation.imageData
            if (presentation.kind == BodyPresentation.Kind.IMAGE && data != null) {
                val bitmap = remember(data) { BitmapFactory.decodeByteArray(data, 0, data.size)?.asImageBitmap() }
                if (bitmap != null) {
                    Image(
                        bitmap,
                        contentDescription = "图片预览",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxWidth().heightIn(max = 260.dp).padding(16.dp),
                    )
                }
            }
            if (presentation.text.isNotEmpty()) {
                SelectionContainer {
                    Text(
                        presentation.text.take(60_000),
                        fontFamily = FontFamily.Monospace,
                        fontSize = 12.sp,
                        lineHeight = 17.sp,
                        softWrap = false,
                        modifier = Modifier
                            .horizontalScroll(rememberScrollState())
                            .widthIn(min = 300.dp)
                            .padding(16.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun Labeled(label: String, value: String, last: Boolean = false) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium)
        SelectionContainer(Modifier.weight(1f)) {
            Text(
                value,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = androidx.compose.ui.text.style.TextAlign.End,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
    if (!last) Divider()
}

@Composable
private fun Note(icon: ImageVector, text: String, color: Color = Color.Unspecified) {
    Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.Top) {
        Icon(icon, null, Modifier.size(20.dp), tint = if (color == Color.Unspecified) MaterialTheme.colorScheme.onSurfaceVariant else color)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = color, modifier = Modifier.padding(start = 12.dp))
    }
}

@Composable
private fun Divider() {
    HorizontalDivider(Modifier.padding(start = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
}

/** Shown in the detail pane on wide screens when nothing is selected. */
@Composable
fun NoSelection() {
    Column(
        Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Icon(Icons.Outlined.ManageSearch, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text("选择一条记录", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 12.dp))
    }
}
