package dev.flowkit.android.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.InsertDriveFile
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Brush
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.DataObject
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.SyncAlt
import androidx.compose.material.icons.outlined.TextFields
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import dev.flowkit.android.core.Flow
import dev.flowkit.android.core.FlowKind
import dev.flowkit.android.core.FlowPhase
import dev.flowkit.android.core.Har
import java.io.File

val FlowKind.icon: ImageVector
    get() = when (this) {
        FlowKind.JSON -> Icons.Outlined.DataObject
        FlowKind.DOCUMENT -> Icons.Outlined.Description
        FlowKind.SCRIPT -> Icons.Outlined.Code
        FlowKind.STYLE -> Icons.Outlined.Brush
        FlowKind.IMAGE -> Icons.Outlined.Image
        FlowKind.MEDIA -> Icons.Outlined.Movie
        FlowKind.FONT -> Icons.Outlined.TextFields
        FlowKind.WEBSOCKET -> Icons.Outlined.SyncAlt
        FlowKind.TUNNEL -> Icons.Outlined.Lock
        FlowKind.OTHER -> Icons.AutoMirrored.Outlined.InsertDriveFile
    }

@Composable
fun statusColor(flow: Flow): Color = when (flow.phase) {
    FlowPhase.FAILED, FlowPhase.DROPPED -> StatusColors.red
    FlowPhase.WAITING_BREAKPOINT, FlowPhase.ACTIVE -> StatusColors.orange
    FlowPhase.COMPLETE -> when (flow.statusCode ?: 0) {
        in 200..299 -> StatusColors.green
        in 300..399 -> StatusColors.blue
        in 400..499 -> StatusColors.orange
        in 500..599 -> StatusColors.red
        else -> MaterialTheme.colorScheme.onSurfaceVariant
    }
}

@Composable
fun methodColor(method: String): Color = when (method.uppercase()) {
    "GET" -> StatusColors.blue
    "POST" -> StatusColors.green
    "PUT", "PATCH" -> StatusColors.orange
    "DELETE" -> StatusColors.red
    "CONNECT" -> MaterialTheme.colorScheme.onSurfaceVariant
    else -> StatusColors.indigo
}

fun phaseText(flow: Flow): String = when (flow.phase) {
    FlowPhase.WAITING_BREAKPOINT -> "断点"
    FlowPhase.FAILED -> "失败"
    FlowPhase.DROPPED -> "丢弃"
    FlowPhase.ACTIVE -> "…"
    FlowPhase.COMPLETE -> "—"
}

@Composable
fun Tag(text: String, color: Color) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        color = color,
        maxLines = 1,
        modifier = Modifier
            .background(color.copy(alpha = 0.14f), RoundedCornerShape(50))
            .padding(horizontal = 6.dp, vertical = 1.dp),
    )
}

/** Same badge vocabulary and colors as the Mac `FlowBadges` and iOS `IOSFlowBadges`. */
@Composable
fun FlowBadges(flow: Flow) {
    if (flow.phase == FlowPhase.WAITING_BREAKPOINT) Tag("在 Mac 上等待断点", StatusColors.orange)
    if (flow.mappedNote?.startsWith("Map Local") == true) Tag("本地 Mock", StatusColors.teal)
    if (flow.mappedNote?.startsWith("Map Remote") == true) Tag("转发", StatusColors.indigo)
    if (flow.rewritten && flow.mappedNote == null) Tag("改写", StatusColors.indigo)
    if (flow.isReplay) Tag("重放", StatusColors.blue)
    if (flow.breakpointNote == "旁路，未解密") Tag("未解密", MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
fun FlowRow(flow: Flow, pinned: Boolean, modifier: Modifier = Modifier) {
    val status = statusColor(flow)
    val methodTint = methodColor(flow.method)
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Column(modifier.padding(horizontal = 16.dp, vertical = 11.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                flow.method,
                style = MaterialTheme.typography.labelSmall,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Bold,
                color = methodTint,
                modifier = Modifier
                    .background(methodTint.copy(alpha = 0.13f), RoundedCornerShape(5.dp))
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            )
            Text(
                flow.statusCode?.toString() ?: phaseText(flow),
                style = MaterialTheme.typography.labelSmall,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.SemiBold,
                color = status,
                modifier = Modifier
                    .background(status.copy(alpha = 0.13f), RoundedCornerShape(50))
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            )
            if (pinned) Icon(Icons.Filled.Star, "已收藏", Modifier.size(13.dp), tint = StatusColors.orange)
            Spacer(Modifier.weight(1f))
            Text(flow.durationText, style = MaterialTheme.typography.labelSmall, fontFamily = FontFamily.Monospace, color = muted)
        }
        Text(flow.host, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
            flow.path.ifEmpty { "/" },
            style = MaterialTheme.typography.bodySmall,
            color = muted,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Icon(flow.kind.icon, null, Modifier.size(13.dp), tint = muted)
            Text(flow.kind.title, style = MaterialTheme.typography.labelSmall, color = muted)
            Spacer(Modifier.width(2.dp))
            FlowBadges(flow)
            Spacer(Modifier.weight(1f))
            Text(flow.sizeText, style = MaterialTheme.typography.labelSmall, fontFamily = FontFamily.Monospace, color = muted)
        }
    }
}

fun copyText(context: Context, text: String, label: String = "Flowkit") {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText(label, text))
    // Android 13+ shows its own confirmation.
    if (Build.VERSION.SDK_INT < 33) Toast.makeText(context, "已复制", Toast.LENGTH_SHORT).show()
}

/** Writes a HAR file to the cache and opens the system share sheet. */
fun shareHar(context: Context, flows: List<Flow>) {
    if (flows.isEmpty()) return
    val directory = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(directory, "flowkit.har")
    file.writeText(Har.export(flows))
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "application/json"
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_SUBJECT, "flowkit.har")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(intent, "导出 HAR"))
}
