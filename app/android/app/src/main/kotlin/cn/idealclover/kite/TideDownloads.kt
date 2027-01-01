package cn.idealclover.kite

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import org.json.JSONObject
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

/** App-owned Downloads entries only. All calls run on the serial file executor. */
@RequiresApi(Build.VERSION_CODES.Q)
internal class TideDownloads(context: Context) {
    private val resolver = context.contentResolver
    private val records = context.getSharedPreferences("tide_downloads", Context.MODE_PRIVATE)
    private val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    private val folder = Environment.DIRECTORY_DOWNLOADS + "/潮信/"

    private data class Saved(val uri: Uri, val name: String, val hash: String, val size: Long)

    // A locally edited file is the user's copy. Never replace or reopen it as
    // the original attachment just because its name and size still match.
    private fun digest(input: InputStream, output: OutputStream? = null): String {
        val hash = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(128 * 1024)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            hash.update(buffer, 0, n)
            output?.write(buffer, 0, n)
        }
        return hash.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
    }

    private fun nameAt(uri: Uri, size: Long): String? {
        val columns = arrayOf(MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.RELATIVE_PATH, MediaStore.MediaColumns.IS_PENDING)
        return resolver.query(uri, columns, null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst() || cursor.getLong(1) != size ||
                cursor.getString(2) != folder || cursor.getInt(3) != 0) null
            else cursor.getString(0)
        }
    }

    private fun saved(key: String): Saved? {
        val data = records.getString(key, null) ?: return null
        return try {
            val record = JSONObject(data)
            val uri = ContentUris.withAppendedId(collection, record.getLong("id"))
            val size = record.getLong("size")
            val name = nameAt(uri, size) ?: return null
            if (name != record.getString("name")) return null
            Saved(uri, name, record.getString("hash"), size)
        } catch (_: Exception) {
            null
        }
    }

    fun restore(key: String, destination: File): Boolean {
        val previous = saved(key) ?: return false
        if (!destination.createNewFile()) return false
        var complete = false
        try {
            val actual = resolver.openInputStream(previous.uri)?.use { input ->
                destination.outputStream().use { digest(input, it) }
            }
            complete = actual == previous.hash && destination.length() == previous.size
            return complete
        } catch (_: Exception) {
            return false
        } finally {
            if (!complete) destination.delete()
        }
    }

    fun save(key: String?, file: File, mime: String): Map<String, Any> {
        val previous = key?.let { saved(it) }
        if (previous != null && previous.size == file.length()) {
            val unchanged = runCatching {
                resolver.openInputStream(previous.uri)?.use { digest(it) } == previous.hash &&
                    file.inputStream().use { digest(it) } == previous.hash
            }.getOrDefault(false)
            if (unchanged) return mapOf("name" to previous.name, "existing" to true)
        }
        // Always request a new row on a miss. MediaStore resolves name
        // conflicts and the app cannot truncate an unrelated download.
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = requireNotNull(resolver.insert(collection, values))
        val hash: String
        try {
            hash = file.inputStream().use { input ->
                requireNotNull(resolver.openOutputStream(uri, "w")).use { digest(input, it) }
            }
            resolver.openFileDescriptor(uri, "r")!!.use { check(it.statSize == file.length()) }
            val publish = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            check(resolver.update(uri, publish, null, null) == 1)
        } catch (e: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw e
        }
        val name = runCatching { nameAt(uri, file.length()) }.getOrNull() ?: file.name
        if (key != null) {
            val data = JSONObject().put("id", ContentUris.parseId(uri)).put("hash", hash)
                .put("name", name).put("size", file.length())
            records.edit().putString(key, data.toString()).apply()
        }
        return mapOf("name" to name, "existing" to false)
    }
}
