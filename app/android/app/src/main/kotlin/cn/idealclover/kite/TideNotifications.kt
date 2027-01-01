package cn.idealclover.kite

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class TideNotifications(private val activity: MainActivity, messenger: BinaryMessenger) {
    private val bridge = MethodChannel(messenger, "cn.idealclover.tide/notifications")
    private val manager = activity.getSystemService(NotificationManager::class.java)
    private var asking: MethodChannel.Result? = null
    private var pending: String? = null

    companion object {
        const val REQUEST = 0x717
        private const val CHANNEL = "tide_messages"
        private const val ACTION = "cn.idealclover.kite.OPEN_MESSAGE"
        private val key = Regex("[0-9a-f]{64}")
    }

    init {
        bridge.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "take" -> {
                        result.success(pending)
                        pending = null
                    }
                    "allowed" -> result.success(allowed())
                    "request" -> {
                        if (Build.VERSION.SDK_INT >= 26) {
                            manager.createNotificationChannel(NotificationChannel(CHANNEL, "会话消息", NotificationManager.IMPORTANCE_DEFAULT))
                        }
                        if (asking != null) {
                            result.success(false)
                        } else if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            asking = result
                            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
                        } else {
                            result.success(allowed())
                        }
                    }
                    "show" -> {
                        val tag = requireNotNull(call.argument<String>("tag"))
                        require(key.matches(tag))
                        if (allowed()) post(tag, requireNotNull(call.argument<String>("title")))
                        result.success(null)
                    }
                    "cancel" -> {
                        manager.cancel(call.arguments as String, 1)
                        result.success(null)
                    }
                    "clear" -> {
                        manager.cancelAll()
                        pending = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                if (asking === result) asking = null
                result.error("NOTIFICATIONS", "无法访问系统通知", null)
            }
        }
        receive(activity.intent, false)
    }

    fun receive(intent: Intent, signal: Boolean = true) {
        if (intent.action != ACTION) return
        val tag = intent.data?.lastPathSegment ?: return
        if (!key.matches(tag)) return
        pending = tag
        intent.data = null
        if (signal) bridge.invokeMethod("tap", null)
    }

    fun answered() {
        asking?.success(allowed())
        asking = null
    }

    private fun allowed(): Boolean = manager.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)

    private fun post(tag: String, title: String) {
        val target = Intent(activity, MainActivity::class.java).apply {
            action = ACTION
            data = Uri.parse("tide-internal://message/$tag")
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val tap = PendingIntent.getActivity(activity, 0, target, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notice = NotificationCompat.Builder(activity, CHANNEL)
            .setSmallIcon(R.drawable.ic_tide_notice)
            .setColor(0xff286e69.toInt())
            .setContentTitle(title)
            .setContentText("打开潮信查看会话")
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setContentIntent(tap)
            .build()
        manager.notify(tag, 1, notice)
    }
}
