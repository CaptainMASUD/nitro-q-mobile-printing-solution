package com.universalprint.app

import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

data class SyncedPrinterSpec(
    val id: String,
    val name: String,
    val host: String,
    val type: String,
    val supportsColor: Boolean?,
    val supportsDuplex: Boolean?,
    val supportedPaperSizes: List<String>,
    val isDefault: Boolean,
    val isOnline: Boolean,
)

object ShareBridge {
    const val PREFS_PRINTERS = "universal_print_spooler_printers"
    const val KEY_PRINTERS_JSON = "printers_json"
    const val ACTION_SYSTEM_PRINT = "com.universalprint.app.ACTION_SYSTEM_PRINT"
    const val MAX_SHARED_FILE_BYTES = 35L * 1024L * 1024L
    private const val STALE_IMPORT_AGE_MS = 2L * 60L * 60L * 1000L

    @Volatile
    var activeShareSink: EventChannel.EventSink? = null

    private val pendingLock = Any()
    private val pendingPayloads = mutableListOf<Map<String, Any>>()

    fun ensureSharedDir(context: Context): File {
        val dir = File(context.applicationContext.cacheDir, "shared_imports")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    fun cleanupStaleSharedFiles(context: Context) {
        try {
            val dir = File(context.applicationContext.cacheDir, "shared_imports")
            if (!dir.exists()) return
            val cutoff = System.currentTimeMillis() - STALE_IMPORT_AGE_MS
            dir.listFiles()?.forEach { f ->
                if (f.isFile && f.lastModified() < cutoff) {
                    f.delete()
                }
            }
        } catch (_: Exception) {
        }
    }

    fun sanitizeFileName(raw: String): String {
        val clean = raw.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
        return if (clean.isEmpty()) "shared_document" else clean
    }

    fun saveSyncedPrinters(context: Context, printers: List<Map<*, *>>) {
        val arr = JSONArray()
        for (p in printers) {
            val obj = JSONObject()
            obj.put("id", (p["id"] as? String) ?: "")
            obj.put("name", (p["name"] as? String) ?: "Printer")
            obj.put("host", (p["host"] as? String) ?: "")
            obj.put("type", (p["type"] as? String) ?: "windowsConnector")
            if (p["supportsColor"] is Boolean) {
                obj.put("supportsColor", p["supportsColor"] as Boolean)
            }
            if (p["supportsDuplex"] is Boolean) {
                obj.put("supportsDuplex", p["supportsDuplex"] as Boolean)
            }
            val papers = (p["supportedPaperSizes"] as? List<*>)?.mapNotNull { it as? String } ?: emptyList()
            obj.put("supportedPaperSizes", JSONArray(papers))
            obj.put("isDefault", (p["isDefault"] as? Boolean) == true)
            obj.put("isOnline", (p["isOnline"] as? Boolean) != false)
            arr.put(obj)
        }
        context.applicationContext
            .getSharedPreferences(PREFS_PRINTERS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_PRINTERS_JSON, arr.toString())
            .apply()
    }

    fun loadSyncedPrinters(context: Context): List<SyncedPrinterSpec> {
        val raw = context.applicationContext
            .getSharedPreferences(PREFS_PRINTERS, Context.MODE_PRIVATE)
            .getString(KEY_PRINTERS_JSON, null)
            ?: return emptyList()

        return try {
            val arr = JSONArray(raw)
            val list = mutableListOf<SyncedPrinterSpec>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id", "").trim()
                val name = obj.optString("name", "").trim()
                if (id.isEmpty() || name.isEmpty()) continue
                val papersArr = obj.optJSONArray("supportedPaperSizes")
                val papers = mutableListOf<String>()
                if (papersArr != null) {
                    for (j in 0 until papersArr.length()) {
                        val s = papersArr.optString(j, "").trim()
                        if (s.isNotEmpty()) papers.add(s)
                    }
                }
                list.add(
                    SyncedPrinterSpec(
                        id = id,
                        name = name,
                        host = obj.optString("host", ""),
                        type = obj.optString("type", "windowsConnector"),
                        supportsColor = if (obj.has("supportsColor")) obj.optBoolean("supportsColor") else null,
                        supportsDuplex = if (obj.has("supportsDuplex")) obj.optBoolean("supportsDuplex") else null,
                        supportedPaperSizes = papers,
                        isDefault = obj.optBoolean("isDefault", false),
                        isOnline = obj.optBoolean("isOnline", true),
                    )
                )
            }
            list
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun enqueueSystemPrint(payload: Map<String, Any>) {
        val sink = activeShareSink
        if (sink != null) {
            sink.success(listOf(payload))
            return
        }
        synchronized(pendingLock) {
            pendingPayloads.add(payload)
        }
    }

    fun drainPendingSystemPrints(): List<Map<String, Any>> {
        synchronized(pendingLock) {
            if (pendingPayloads.isEmpty()) return emptyList()
            val copy = pendingPayloads.toList()
            pendingPayloads.clear()
            return copy
        }
    }

    fun buildLaunchIntent(context: Context): Intent {
        return Intent(context.applicationContext, MainActivity::class.java).apply {
            action = ACTION_SYSTEM_PRINT
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
    }
}
