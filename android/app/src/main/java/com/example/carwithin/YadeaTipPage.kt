package com.example.carwithin

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.annotation.RequiresApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

private enum class TipCode(val title: String, val filename: String, @get:DrawableRes val image: Int) {
    WECHAT("微信收款码", "YadaFlow-微信收款码.jpg", R.drawable.yadea_tip_wechat),
    ALIPAY("支付宝收款码", "YadaFlow-支付宝收款码.jpg", R.drawable.yadea_tip_alipay),
}

@Composable
internal fun YadeaTipPage() {
    val context = LocalContext.current
    val appContext = context.applicationContext
    val scope = rememberCoroutineScope()
    var enlarged by rememberSaveable { mutableStateOf<TipCode?>(null) }
    var pendingDocument by rememberSaveable { mutableStateOf<TipCode?>(null) }
    var saving by remember { mutableStateOf(false) }

    fun save(code: TipCode, destination: Uri? = null) {
        saving = true
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    if (destination != null) {
                        writeImage(appContext, code, destination)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        saveToGallery(appContext, code)
                    } else {
                        throw IOException("未选择保存位置")
                    }
                }
                val message = if (destination == null) "已保存到相册" else "已保存收款码"
                Toast.makeText(appContext, message, Toast.LENGTH_SHORT).show()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                Toast.makeText(appContext, "无法保存收款码，请重试", Toast.LENGTH_LONG).show()
            } finally {
                saving = false
            }
        }
    }

    val createDocument = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/jpeg")) { uri ->
        val code = pendingDocument
        pendingDocument = null
        if (uri != null && code != null) save(code, uri)
    }

    fun saveCode(code: TipCode) {
        if (saving || pendingDocument != null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            save(code)
        } else {
            pendingDocument = code
            try {
                createDocument.launch(code.filename)
            } catch (_: ActivityNotFoundException) {
                pendingDocument = null
                Toast.makeText(appContext, "无法打开系统文件选择器", Toast.LENGTH_LONG).show()
            }
        }
    }

    fun openAlipay() {
        val opened = YadeaTipLinks.openAlipay { address, app ->
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(address)).addCategory(Intent.CATEGORY_BROWSABLE)
            if (app != null) intent.setPackage(app)
            try {
                context.startActivity(intent)
                true
            } catch (_: ActivityNotFoundException) {
                false
            } catch (_: SecurityException) {
                false
            }
        }
        if (!opened) {
            enlarged = TipCode.ALIPAY
            Toast.makeText(appContext, "无法打开支付宝，可保存收款码后扫码", Toast.LENGTH_LONG).show()
        }
    }

    Group {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("感谢支持 YadaFlow", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Text("打赏完全自愿，点击收款码可放大查看或保存。",
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        TipCard(TipCode.WECHAT, Modifier.weight(1f), "保存收款码", !saving,
            expand = { enlarged = TipCode.WECHAT }, action = { saveCode(TipCode.WECHAT) })
        TipCard(TipCode.ALIPAY, Modifier.weight(1f), "打开支付宝", true,
            expand = { enlarged = TipCode.ALIPAY }, action = ::openAlipay)
    }
    enlarged?.let { code ->
        TipPreview(code, !saving, dismiss = { enlarged = null }, save = { saveCode(code) })
    }
}

@Composable
private fun TipCard(code: TipCode, modifier: Modifier, actionText: String, enabled: Boolean,
                    expand: () -> Unit, action: () -> Unit) {
    val accent = tipAccent(code)
    Surface(modifier, shape = RoundedCornerShape(20.dp), color = MaterialTheme.colorScheme.surface) {
        Column(Modifier.padding(start = 14.dp, end = 14.dp, top = 16.dp, bottom = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(code.title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
            TipImage(code, Modifier.fillMaxWidth().aspectRatio(1f).clip(RoundedCornerShape(12.dp))
                .clickable(onClickLabel = "放大", role = Role.Button, onClick = expand))
            TipButton(actionText, accent, enabled, Modifier.fillMaxWidth(), action,
                if (code == TipCode.WECHAT) R.drawable.ic_yada_download else R.drawable.ic_external_link)
        }
    }
}

@Composable
private fun TipImage(code: TipCode, modifier: Modifier) {
    Image(
        painter = painterResource(code.image),
        contentDescription = code.title,
        modifier = modifier.background(Color.White),
        contentScale = ContentScale.Fit,
    )
}

@Composable
private fun TipButton(label: String, accent: Color, enabled: Boolean, modifier: Modifier, action: () -> Unit,
                      icon: Int = R.drawable.ic_yada_download) {
    FilledTonalButton(onClick = action, modifier = modifier.heightIn(min = 44.dp), enabled = enabled,
        contentPadding = PaddingValues(horizontal = 5.dp, vertical = 6.dp),
        colors = ButtonDefaults.filledTonalButtonColors(containerColor = accent.copy(alpha = 0.13f), contentColor = accent)) {
        Icon(painterResource(icon), null, Modifier.size(14.dp))
        Spacer(Modifier.width(5.dp))
        Text(label, fontSize = 14.sp, lineHeight = 17.sp, textAlign = TextAlign.Center)
    }
}

@Composable
private fun TipPreview(code: TipCode, saveEnabled: Boolean, dismiss: () -> Unit, save: () -> Unit) {
    Dialog(onDismissRequest = dismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 18.dp, vertical = 12.dp)) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically) {
                    Text(code.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                    IconButton(onClick = dismiss) { Icon(Icons.Outlined.Close, contentDescription = "关闭") }
                }
                BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                    val side = minOf(maxWidth, (maxHeight - 12.dp).coerceAtLeast(0.dp), 520.dp)
                    TipImage(code, Modifier.width(side).aspectRatio(1f).clip(RoundedCornerShape(18.dp)))
                }
                TipButton("保存收款码", tipAccent(code), saveEnabled, Modifier.fillMaxWidth(), save)
            }
        }
    }
}

@Composable
private fun tipAccent(code: TipCode): Color {
    val dark = isSystemInDarkTheme()
    return when (code) {
        TipCode.WECHAT -> if (dark) Color(0xFF30D158) else Color(0xFF087F38)
        TipCode.ALIPAY -> if (dark) Color(0xFF0A84FF) else Color(0xFF007AFF)
    }
}

@RequiresApi(Build.VERSION_CODES.Q)
private fun saveToGallery(context: Context, code: TipCode) {
    val resolver = context.contentResolver
    val values = ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME, code.filename)
        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/YadaFlow")
        put(MediaStore.Images.Media.IS_PENDING, 1)
    }
    val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    val uri = resolver.insert(collection, values) ?: throw IOException("无法创建相册条目")
    var published = false
    try {
        writeImage(context, code, uri)
        val visible = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
        if (resolver.update(uri, visible, null, null) != 1) throw IOException("无法公开相册条目")
        published = true
    } finally {
        if (!published) runCatching { resolver.delete(uri, null, null) }
    }
}

// openRawResource supports file-backed drawables and preserves the original JPEG bytes.
@SuppressLint("ResourceType")
private fun writeImage(context: Context, code: TipCode, destination: Uri) {
    context.resources.openRawResource(code.image).use { input ->
        val output = context.contentResolver.openOutputStream(destination, "wt") ?: throw IOException("无法打开图片")
        output.use { input.copyTo(it) }
    }
}
