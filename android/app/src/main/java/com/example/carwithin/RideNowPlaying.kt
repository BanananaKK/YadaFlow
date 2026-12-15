package com.example.carwithin

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.service.notification.NotificationListenerService
import androidx.core.app.NotificationManagerCompat

class RideMediaAccessService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: android.service.notification.StatusBarNotification) {
        if (sbn.packageName != AMAP || !enabled(this)) return
        val e = sbn.notification.extras
        val text = listOf("android.title", "android.text", "android.bigText")
            .mapNotNull { e.getCharSequence(it)?.take(256)?.toString() }.distinct().joinToString(" ")
        val cue = AmapNotice.parse(text)
        if (cue != null) latest = Hint(sbn.key, SystemClock.elapsedRealtime(), cue)
        else if (latest?.key == sbn.key) latest = null
    }

    override fun onNotificationRemoved(sbn: android.service.notification.StatusBarNotification) {
        if (latest?.key == sbn.key) latest = null
    }

    override fun onListenerDisconnected() { latest = null }

    companion object {
        const val AMAP = "com.autonavi.minimap"
        private data class Hint(val key: String, val time: Long, val cue: RideNavigationCue)
        @Volatile private var latest: Hint? = null
        private fun prefs(c: Context) = c.getSharedPreferences("rideHints", Context.MODE_PRIVATE)
        fun enabled(c: Context) = prefs(c).getBoolean("amap", false)
        fun enable(c: Context, value: Boolean) {
            prefs(c).edit().putBoolean("amap", value).apply()
            latest = null
        }
        internal fun hint(): RideNavigationCue? =
            latest?.takeIf { rideDataFresh(it.time, SystemClock.elapsedRealtime(), AMAP_NOTICE_TTL_MS) }?.cue
        internal fun noticeAgeSeconds(now: Long = SystemClock.elapsedRealtime()): Int? =
            latest?.takeIf { rideDataFresh(it.time, now, AMAP_NOTICE_TTL_MS) }
                ?.let { ((now - it.time).coerceAtLeast(0L) / 1000L).toInt() }
    }
}

internal data class RideTrack(
    val title: String,
    val artist: String,
    val artwork: Bitmap?,
    val positionMillis: Long? = null,
    val durationMillis: Long? = null,
)

internal class RideNowPlaying(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private val sessions = context.getSystemService(MediaSessionManager::class.java)
    private val component = ComponentName(context, RideMediaAccessService::class.java)
    @Volatile var track: RideTrack? = null
        private set
    private var running = false
    private val refresh = object : Runnable {
        override fun run() {
            if (!running) return
            val controller = runCatching {
                if (!hasAccess(context)) return@runCatching null
                sessions?.getActiveSessions(component)?.firstOrNull {
                    it.playbackState?.state == PlaybackState.STATE_PLAYING && it.metadata != null
                }
            }.getOrNull()
            val metadata = controller?.metadata
            val title = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
                ?: metadata?.description?.title?.toString()
            track = if (title.isNullOrBlank() || metadata == null) null else {
                val artist = metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)
                    ?: metadata.description.subtitle?.toString().orEmpty()
                val artwork = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                    ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
                val available = artwork?.takeUnless { it.isRecycled }
                val software = if (available?.config == Bitmap.Config.HARDWARE) {
                    runCatching { available.copy(Bitmap.Config.ARGB_8888, false) }.getOrNull()
                } else available
                val duration = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION).takeIf { it > 0 }
                val position = controller.playbackState?.takeIf { it.position >= 0 }?.let {
                    val delta = (SystemClock.elapsedRealtime() - it.lastPositionUpdateTime).coerceAtLeast(0)
                    val advanced = if (it.lastPositionUpdateTime > 0) (delta * it.playbackSpeed).toLong() else 0L
                    (it.position + advanced).coerceIn(0L, duration ?: Long.MAX_VALUE)
                }
                RideTrack(title, artist, software, position, duration)
            }
            handler.postDelayed(this, 1800L)
        }
    }

    fun setEnabled(enabled: Boolean) {
        if (running == enabled) return
        running = enabled
        if (enabled) handler.post(refresh) else {
            handler.removeCallbacks(refresh)
            track = null
        }
    }

    companion object {
        fun hasAccess(context: Context): Boolean =
            context.packageName in NotificationManagerCompat.getEnabledListenerPackages(context)
    }
}
