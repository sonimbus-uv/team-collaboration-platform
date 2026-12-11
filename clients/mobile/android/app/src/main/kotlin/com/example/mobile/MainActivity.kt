package com.example.mobile

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val transfers = Executors.newSingleThreadExecutor()
    private var pendingResult: MethodChannel.Result? = null
    private var pendingDownload: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonimbus/files")
            .setMethodCallHandler { call, result ->
                when {
                    pendingResult != null -> result.error("busy", "A file dialog is already open", null)
                    call.method == "pick" -> openDialog(
                        Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            type = "*/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        },
                        PICK_FILE,
                        result
                    )
                    call.method == "save" -> {
                        val filename = call.argument<String>("filename")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (filename.isNullOrBlank() || bytes == null || bytes.isEmpty() || bytes.size > MAX_BYTES) {
                            result.error("invalid-file", "Invalid file data", null)
                        } else {
                            pendingDownload = bytes
                            openDialog(
                                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                    type = call.argument<String>("mimeType") ?: "application/octet-stream"
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    putExtra(Intent.EXTRA_TITLE, filename)
                                },
                                SAVE_FILE,
                                result
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun openDialog(intent: Intent, request: Int, result: MethodChannel.Result) {
        pendingResult = result
        try {
            startActivityForResult(intent, request)
        } catch (error: android.content.ActivityNotFoundException) {
            pendingResult = null
            pendingDownload = null
            sendFailure(result, "no-file-picker", error)
        } catch (error: SecurityException) {
            pendingResult = null
            pendingDownload = null
            sendFailure(result, "file-permission", error)
        }
    }

    private fun sendFailure(result: MethodChannel.Result, code: String, error: Throwable) {
        // Send the origin frames only. Exception messages may contain a URI or filename.
        val diagnostics = mapOf(
            "type" to error.javaClass.simpleName,
            "frames" to error.stackTrace.take(30).map { "# Android $it" },
        )
        runOnUiThread { result.error(code, null, diagnostics) }
    }

    @Deprecated("FlutterActivity delivers document picker results through this callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FILE && requestCode != SAVE_FILE) return

        val result = pendingResult ?: return
        val download = pendingDownload
        pendingResult = null
        pendingDownload = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
            return
        }

        transfers.execute {
            try {
                val value = if (requestCode == PICK_FILE) {
                    val filename = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
                        ?: throw IOException("Missing filename")

                    val bytes = contentResolver.openInputStream(uri)?.use { input ->
                        val output = ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            if (output.size() + count > MAX_BYTES) {
                                runOnUiThread { result.error("file-too-large", "Maximum file size is 25 MB", null) }
                                return@execute
                            }
                            output.write(buffer, 0, count)
                        }
                        output.toByteArray()
                    } ?: throw IOException("Cannot open the selected file")

                    mapOf("filename" to filename, "bytes" to bytes)
                } else {
                    val bytes = download ?: throw IllegalStateException("Missing download")
                    contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                        ?: throw IOException("Cannot open the selected destination")
                    true
                }
                runOnUiThread { result.success(value) }
            } catch (error: IOException) {
                sendFailure(result, "file-io", error)
            } catch (error: SecurityException) {
                sendFailure(result, "file-permission", error)
            } catch (error: RuntimeException) {
                // Android document providers may throw provider-specific runtime errors.
                sendFailure(result, "file-io", error)
            }
        }
    }

    override fun onDestroy() {
        transfers.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val PICK_FILE = 1501
        private const val SAVE_FILE = 1502
        private const val MAX_BYTES = 25_000_000
    }
}
