package com.evergreen

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val DOWNLOADS_CHANNEL = "com.evergreen/downloads"
        private const val DEVICE_CHANNEL = "com.evergreen/device"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getRingerMode" -> {
                        try {
                            result.success(currentRingerMode())
                        } catch (e: Exception) {
                            result.error(
                                "RINGER_MODE_FAILED",
                                e.message ?: "Could not read ringer mode",
                                null,
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOWNLOADS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val filename = call.argument<String>("filename")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (filename.isNullOrBlank() || bytes == null) {
                            result.error("INVALID_ARGS", "Filename and bytes are required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val saved = saveFileToDownloads(filename, mimeType, bytes)
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "Failed to save file", null)
                        }
                    }

                    "openFile" -> {
                        val uriString = call.argument<String>("uri")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        if (uriString.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "File URI is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = if (uriString.startsWith("content://") || uriString.startsWith("file://")) {
                                Uri.parse(uriString)
                            } else {
                                Uri.fromFile(File(uriString))
                            }
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mimeType)
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_ACTIVITY_NEW_TASK,
                                )
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.error(
                                "NO_VIEWER",
                                "No app found to open this QR PDF file. Please install a PDF viewer.",
                                null,
                            )
                        } catch (e: Exception) {
                            result.error(
                                "OPEN_FAILED",
                                e.message ?: "Could not open the downloaded QR file",
                                null,
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /** `normal` | `vibrate` | `silent` — used to suppress in-app notification chimes. */
    private fun currentRingerMode(): String {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return when (am.ringerMode) {
            AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
            AudioManager.RINGER_MODE_SILENT -> "silent"
            else -> "normal"
        }
    }

    private fun saveFileToDownloads(
        filename: String,
        mimeType: String,
        bytes: ByteArray,
    ): Map<String, String> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create Downloads entry")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IllegalStateException("Could not open output stream")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return mapOf(
                "uri" to uri.toString(),
                "displayPath" to "Downloads/$filename",
            )
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS,
            )
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val outFile = File(downloadsDir, filename)
            FileOutputStream(outFile).use { out ->
                out.write(bytes)
                out.flush()
            }
            return mapOf(
                "uri" to outFile.absolutePath,
                "displayPath" to "Downloads/$filename",
            )
        }
    }
}
