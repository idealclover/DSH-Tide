package cn.idealclover.kite

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.os.Build
import android.net.ConnectivityManager
import android.net.Network
import android.provider.OpenableColumns
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var notices: TideNotifications? = null
    private var updates: TideUpdates? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        notices?.receive(intent)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == TideNotifications.REQUEST) notices?.answered()
        else super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private val io = Executors.newSingleThreadExecutor()
    private val saveRequest = 0x715
    private val pickRequest = 0x716
    private var picking: MethodChannel.Result? = null
    private var watcher: ConnectivityManager.NetworkCallback? = null
    private var pending: Pair<File, MethodChannel.Result>? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        notices = TideNotifications(this, engine.dartExecutor.binaryMessenger)
        updates = TideUpdates(this, engine.dartExecutor.binaryMessenger, io)
        val network = MethodChannel(engine.dartExecutor.binaryMessenger, "cn.idealclover.tide/network")
        watcher = object : ConnectivityManager.NetworkCallback() {
            private var previous: Network? = null
            override fun onAvailable(current: Network) {
                if (previous != null && previous != current) {
                    runOnUiThread { network.invokeMethod("changed", null) }
                }
                previous = current
            }
            override fun onLost(current: Network) {
                if (previous == current) runOnUiThread { network.invokeMethod("changed", null) }
            }
        }
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(watcher!!)
        MethodChannel(engine.dartExecutor.binaryMessenger, "cn.idealclover.tide/files")
            .setMethodCallHandler { call, result ->
                try {
                    if (call.method == "pick") {
                        if (picking != null || pending != null) {
                            result.error("busy", null, null)
                            return@setMethodCallHandler
                        }
                        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            type = "*/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        }
                        startActivityForResult(picker, pickRequest)
                        picking = result
                        return@setMethodCallHandler
                    }
                    val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                    require(file.parentFile?.parentFile == File(cacheDir, "tide-files").canonicalFile)
                    val key = call.argument<String>("key")
                    require(key == null || key.matches(Regex("[a-f0-9]{64}")))
                    if (call.method == "restoreDownload") {
                        require(key != null && file.parentFile!!.name.startsWith("read-") && !file.exists())
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) result.success(false)
                        else background(result) { TideDownloads(applicationContext).restore(key, file) }
                        return@setMethodCallHandler
                    }
                    require(file.isFile)
                    val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
                        ?: when (file.extension.lowercase()) {
                            "md", "log", "yaml", "dart" -> "text/plain"
                            else -> "application/octet-stream"
                        }
                    when (call.method) {
                        "download" -> {
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) result.success(null)
                            else background(result) { TideDownloads(applicationContext).save(key, file, mime) }
                        }
                        "save" -> {
                            if (pending != null) {
                                result.error("busy", null, null)
                                return@setMethodCallHandler
                            }
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = mime
                                putExtra(Intent.EXTRA_TITLE, file.name)
                            }
                            startActivityForResult(intent, saveRequest)
                            pending = file to result
                        }
                        "open" -> {
                            val uri = FileProvider.getUriForFile(this, "$packageName.tidefiles", file)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mime)
                                clipData = ClipData.newRawUri(file.name, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success(true)
                        }
                        "pdf" -> {
                            val index = call.argument<Int>("page") ?: 0
                            background(result) { renderPage(file, index) }
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: ActivityNotFoundException) {
                    result.error("no_viewer", null, null)
                } catch (_: Exception) {
                    result.error("unavailable", null, null)
                }
            }
    }

    private fun background(result: MethodChannel.Result, task: () -> Any) {
        io.execute {
            try {
                val value = task()
                runOnUiThread { result.success(value) }
            } catch (_: Exception) {
                runOnUiThread { result.error("read_failed", null, null) }
            }
        }
    }

    // Only the page currently on screen is rasterized. Bound both dimensions
    // even when the source is a poster, a scan or an unusually long page.
    private fun renderPage(file: File, index: Int): Map<String, Any> {
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use { pdf ->
                pdf.openPage(index).use { page ->
                    val scale = 2000.0 / maxOf(page.width, page.height)
                    val bitmap = Bitmap.createBitmap(
                        (scale * page.width).toInt().coerceIn(1, 2000),
                        (scale * page.height).toInt().coerceIn(1, 2000),
                        Bitmap.Config.ARGB_8888
                    )
                    try {
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val bytes = ByteArrayOutputStream()
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
                        return mapOf("data" to bytes.toByteArray(), "count" to pdf.pageCount)
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }
    }

    @Deprecated("FlutterActivity dispatches plugin results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == TideUpdates.PERMISSION) {
            updates?.settingsReturned()
            return
        }
        if (requestCode == pickRequest) {
            val result = picking ?: return
            picking = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                result.success(emptyList<Any>())
                return
            }
            val clip = data.clipData
            val uris = if (clip != null) (0 until clip.itemCount).map { clip.getItemAt(it).uri }
                else listOfNotNull(data.data)
            background(result) {
                val root = File(cacheDir, "tide-files").apply { mkdirs() }
                val created = mutableListOf<File>()
                try {
                    uris.distinct().map { uri ->
                        require(uri.scheme == "content")
                        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME),
                            null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
                        val dir = File(root, "draft-" + java.util.UUID.randomUUID()).apply { check(mkdir()) }
                        created.add(dir)
                        val target = File(dir, "attachment")
                        requireNotNull(contentResolver.openInputStream(uri)).use { src ->
                            target.outputStream().use { out -> src.copyTo(out) }
                        }
                        mapOf("name" to (name ?: "附件"), "path" to target.path)
                    }
                } catch (e: Exception) {
                    created.forEach { it.deleteRecursively() }
                    throw e
                }
            }
            return
        }
        if (requestCode != saveRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (file, result) = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return
        }
        background(result) {
            require(uri.scheme == "content")
            requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { out ->
                file.inputStream().use { input -> input.copyTo(out) }
            }
            true
        }
    }

    override fun onDestroy() {
        watcher?.let { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        watcher = null
        picking?.success(emptyList<Any>())
        picking = null
        pending?.second?.success(false)
        pending = null
        updates?.dispose()
        io.shutdown()
        super.onDestroy()
    }
}
