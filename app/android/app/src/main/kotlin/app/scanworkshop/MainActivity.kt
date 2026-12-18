package app.scanworkshop

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID

/** Only individual read grants are issued, never a directory grant. */
class ExportProvider : FileProvider()

/** Record a chooser selection, not the recipient's identity or a delivery receipt. */
class ExportChosen : BroadcastReceiver() {
    companion object {
        var token: String? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        token = intent.action
    }
}

/** Save and share user-selected exports without broad storage access. */
class MainActivity : FlutterActivity() {
    private val saveRequest = 0x5357
    private val shareRequest = 0x5358
    private var pending: MethodChannel.Result? = null
    private var destination: Uri? = null
    private var sharing: MethodChannel.Result? = null
    private var choice: PendingIntent? = null
    private var shareToken: String? = null

    private fun exportFiles(paths: List<String>): List<File> {
        val root = File(cacheDir.canonicalFile, "sw_exports")
        val batch = requireNotNull(File(paths.first()).absoluteFile.parentFile)
        val dir = batch.canonicalFile
        require(dir.parentFile == root && dir.name.startsWith("scanworkshop_export_"))
        val manifest = File(dir, ".sw-export-v1")
        require(manifest.canonicalFile == manifest)
        val allowed = manifest.readLines().toSet()
        return paths.map { path ->
            val file = File(path)
            require(file.parentFile == batch && file.name in allowed && file.isFile)
            require(file.canonicalFile == File(dir, file.name))
            file
        }
    }

    private fun share(paths: List<String>, mime: String, title: String) {
        val uris = exportFiles(paths).mapTo(ArrayList<Uri>()) {
            FileProvider.getUriForFile(this, "$packageName.exports", it)
        }
        val send = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).apply {
            type = mime
            putExtra(Intent.EXTRA_TITLE, title)
            if (uris.size == 1) putExtra(Intent.EXTRA_STREAM, uris.first())
            else putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            clipData = ClipData.newRawUri(title, uris.first()).also { clip ->
                for (i in 1 until uris.size) clip.addItem(ClipData.Item(uris[i]))
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val token = UUID.randomUUID().toString()
        shareToken = token
        val callback = PendingIntent.getBroadcast(
            this, shareRequest, Intent(this, ExportChosen::class.java).setAction(token),
            PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
        )
        choice = callback
        startActivityForResult(Intent.createChooser(send, title, callback.intentSender), shareRequest)
    }

    private fun finishShare(): MethodChannel.Result? {
        choice?.cancel()
        choice = null
        shareToken = null
        ExportChosen.token = null
        val reply = sharing
        sharing = null
        return reply
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scanworkshop/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareExports" -> {
                        if (sharing != null) {
                            result.error("busy", "Share sheet already open", null)
                            return@setMethodCallHandler
                        }
                        sharing = result
                        try {
                            share(
                                call.argument<List<String>>("paths").orEmpty(),
                                requireNotNull(call.argument<String>("mime")),
                                call.argument<String>("title").orEmpty()
                            )
                        } catch (e: Exception) {
                            finishShare()?.error("share", "Cannot open share sheet", null)
                        }
                    }
                    "pickDestination" -> {
                        if (pending != null) {
                            result.error("busy", "A file picker is open", null)
                            return@setMethodCallHandler
                        }
                        pending = result
                        destination = null
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime")
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                        }
                        try {
                            startActivityForResult(intent, saveRequest)
                        } catch (e: RuntimeException) {
                            pending = null
                            result.error("picker", "Cannot open the file picker", null)
                        }
                    }
                    "writeDestination" -> {
                        // Dart rechecks the page versions after the picker closes.
                        val uri = destination
                        val path = call.argument<String>("path")
                        if (uri == null || uri.toString() != call.argument<String>("uri") || path == null) {
                            result.error("destination", "No selected destination", null)
                            return@setMethodCallHandler
                        }
                        destination = null
                        Thread {
                            try {
                                val file = exportFiles(listOf(path)).single()
                                file.inputStream().use { input ->
                                    val out = contentResolver.openOutputStream(uri, "wt")
                                        ?: throw IOException("Cannot open destination")
                                    out.use { input.copyTo(it) }
                                }
                                // Providers may rename a duplicate. Metadata is
                                // optional and cannot undo a successful write.
                                val name = try {
                                    val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
                                    contentResolver.query(uri, columns, null, null, null)?.use {
                                        if (it.moveToFirst()) it.getString(it.getColumnIndexOrThrow(columns[0]))
                                        else null
                                    }
                                } catch (_: Exception) {
                                    null
                                }
                                runOnUiThread { result.success(name) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("write", "Cannot write file", null) }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Legacy activity callback used by FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == shareRequest) {
            // Some hosts report RESULT_CANCELED even after handing off a URI.
            val chosen = shareToken != null && ExportChosen.token == shareToken
            finishShare()?.success(chosen)
            return
        }
        if (requestCode != saveRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val reply = pending ?: return
        pending = null
        destination = if (resultCode == Activity.RESULT_OK) data?.data else null
        reply.success(destination?.toString())
    }
}
