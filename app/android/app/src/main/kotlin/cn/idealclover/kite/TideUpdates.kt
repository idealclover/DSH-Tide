package cn.idealclover.kite

import android.Manifest
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Base64
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.security.Signature
import java.security.cert.CertificateFactory
import java.util.concurrent.Executor

/** Android owns the trust root and opens the system UI. Never accepts a
 * file path, install target or signing certificate from the remote feed. */
@Suppress("DEPRECATION")
internal class TideUpdates(private val activity: MainActivity, messenger: BinaryMessenger,
                           private val io: Executor) {
    companion object {
        const val PERMISSION = 0x718
        private const val DOMAIN = "DSH-Tide/Android/v1\n"
    }
    private val bridge = MethodChannel(messenger, "cn.idealclover.tide/updates")
    private val prefs = activity.getSharedPreferences("tide_updates", Context.MODE_PRIVATE)
    private val pm = activity.packageManager
    private val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                        else PackageManager.GET_SIGNATURES
    private val current by lazy { pm.getPackageInfo(activity.packageName, flags or PackageManager.GET_PERMISSIONS) }
    private val enabled get() = current.requestedPermissions?.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES) == true
    // Android user 0 may expose the app sandbox under two different aliases.
    // Resolve the trusted OS root first, then reject links in either child.
    private val folder get() = File(activity.cacheDir.canonicalFile, "tide-updates")
    private var waiting: MethodChannel.Result? = null
    private var closed = false

    init {
        bridge.setMethodCallHandler { call, result ->
            try {
                if (!enabled) {
                    if (call.method == "info") result.success(null) else result.notImplemented()
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "info" -> {
                        result.success(mapOf(
                            "code" to code(current), "version" to current.versionName,
                            "automatic" to prefs.getBoolean("automatic", true),
                            "last" to prefs.getLong("last", 0L), "skip" to prefs.getLong("skip", 0L),
                            "cache" to folder.absolutePath
                        ))
                    }
                    "save" -> {
                        val edit = prefs.edit()
                        call.argument<Boolean>("automatic")?.let { edit.putBoolean("automatic", it) }
                        call.argument<Number>("last")?.let { edit.putLong("last", it.toLong()) }
                        call.argument<Number>("skip")?.let { edit.putLong("skip", it.toLong()) }
                        edit.apply()
                        result.success(null)
                    }
                    "settings" -> {
                        if (canInstall()) result.success(true)
                        else if (waiting != null) result.success(false)
                        else {
                            val page = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}"))
                            activity.startActivityForResult(page, PERMISSION)
                            waiting = result
                        }
                    }
                    "verify", "install" -> {
                        val payload = requireNotNull(call.argument<String>("payload"))
                        val signature = requireNotNull(call.argument<String>("signature"))
                        val install = call.method == "install"
                        io.execute {
                            try {
                                val verified = verify(payload, signature)
                                if (!verified || !install) {
                                    activity.runOnUiThread { if (!closed) result.success(if (install) "invalid" else verified) }
                                } else {
                                    val file = checkFile(JSONObject(payload))
                                    activity.runOnUiThread {
                                        if (!closed) result.success(openInstaller(file))
                                    }
                                }
                            } catch (e: Exception) {
                                val step = (e as? InvalidUpdate)?.step ?: "parse"
                                activity.runOnUiThread { if (!closed) result.success(if (install) "invalid:$step" else false) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("unavailable", "无法打开系统安装设置", null)
            }
        }
    }

    private fun canInstall() = Build.VERSION.SDK_INT < 26 || pm.canRequestPackageInstalls()
    private fun code(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    private fun signer(info: PackageInfo): ByteArray {
        val signatures = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners
                         else info.signatures
        return requireNotNull(signatures?.singleOrNull()).toByteArray()
    }

    private fun verify(payload: String, signature: String): Boolean {
        if (payload.length > 16384 || signature.length > 1024) return false
        val cert = CertificateFactory.getInstance("X.509").generateCertificate(signer(current).inputStream())
        return Signature.getInstance("SHA256withRSA").run {
            initVerify(cert)
            update((DOMAIN + payload).toByteArray(Charsets.UTF_8))
            verify(Base64.decode(signature, Base64.NO_WRAP))
        }
    }

    private class InvalidUpdate(val step: String) : Exception()

    private fun checkFile(release: JSONObject): File {
        val target = release.getLong("versionCode")
        if (target <= code(current) || release.getString("applicationId") != activity.packageName) throw InvalidUpdate("target")
        val parent = folder
        if (parent.canonicalFile != parent) throw InvalidUpdate("path")
        val file = File(parent, "update-$target.apk")
        if (!file.isFile) throw InvalidUpdate("missing")
        if (file.canonicalFile != file) throw InvalidUpdate("path")
        if (file.length() != release.getLong("size")) throw InvalidUpdate("size")
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { stream ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = stream.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        val sha = digest.digest().joinToString("") { "%02x".format(it) }
        if (sha != release.getString("sha256")) throw InvalidUpdate("digest")
        val candidate = pm.getPackageArchiveInfo(file.absolutePath, flags) ?: throw InvalidUpdate("archive")
        if (candidate.packageName != activity.packageName) throw InvalidUpdate("package")
        if (code(candidate) != target || candidate.versionName != release.getString("version")) throw InvalidUpdate("version")
        if (!signer(candidate).contentEquals(signer(current))) throw InvalidUpdate("signer")
        return file
    }

    private fun openInstaller(file: File): String {
        if (activity.isFinishing || activity.isDestroyed || !activity.hasWindowFocus()) return "ready"
        if (!canInstall()) return "permission"
        return try {
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.tidefiles", file)
            activity.startActivity(Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                clipData = ClipData.newRawUri("update", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            })
            "opened"
        } catch (_: Exception) {
            "unsupported"
        }
    }

    fun settingsReturned() {
        waiting?.success(canInstall())
        waiting = null
    }

    fun dispose() {
        closed = true
        waiting?.success(false)
        waiting = null
        bridge.setMethodCallHandler(null)
    }
}
