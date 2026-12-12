package com.universalprint.app

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val MAX_SHARED_FILE_BYTES = 35L * 1024L * 1024L
        private const val STALE_IMPORT_AGE_MS = 2L * 60L * 60L * 1000L
    }

    private var multicastLock: WifiManager.MulticastLock? = null
    private var networkSink: EventChannel.EventSink? = null
    private var deepLinkSink: EventChannel.EventSink? = null
    private var shareSink: EventChannel.EventSink? = null
    private var pendingInitialLink: String? = null
    private var pendingInitialShareIntent: Intent? = null
    private lateinit var connectivityManager: ConnectivityManager
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityManager = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        pendingInitialLink = extractDeepLink(intent)
        if (isShareableIntent(intent)) {
            pendingInitialShareIntent = Intent(intent)
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/multicast")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "acquire" -> {
                            if (multicastLock == null) {
                                val manager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                                multicastLock = manager.createMulticastLock("UniversalPrintDiscovery").apply {
                                    setReferenceCounted(false)
                                }
                            }
                            if (multicastLock?.isHeld == false) multicastLock?.acquire()
                            result.success(null)
                        }
                        "release" -> {
                            if (multicastLock?.isHeld == true) multicastLock?.release()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("MULTICAST", e.message ?: "Wi-Fi multicast error", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/network")
            .setMethodCallHandler { call, result ->
                if (call.method == "getState") result.success(currentNetworkState()) else result.notImplemented()
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/network_changes")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    networkSink = events
                    registerNetworkCallback()
                    events?.success(currentNetworkState())
                }

                override fun onCancel(arguments: Any?) {
                    networkSink = null
                    unregisterNetworkCallback()
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/deeplink")
            .setMethodCallHandler { call, result ->
                if (call.method == "getInitialLink") {
                    val link = pendingInitialLink
                    pendingInitialLink = null
                    result.success(link)
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/deeplink_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    deepLinkSink = events
                }

                override fun onCancel(arguments: Any?) {
                    deepLinkSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "getInitialSharedFiles") {
                    val shareIntent = pendingInitialShareIntent
                    pendingInitialShareIntent = null
                    if (shareIntent == null) {
                        result.success(emptyList<Map<String, Any>>())
                        return@setMethodCallHandler
                    }
                    Thread {
                        val payload = stageSharedFilesFromIntent(shareIntent)
                        runOnUiThread { result.success(payload) }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/share_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    shareSink = events
                }

                override fun onCancel(arguments: Any?) {
                    shareSink = null
                }
            })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractDeepLink(intent)
        if (link != null) {
            if (deepLinkSink != null) {
                runOnUiThread { deepLinkSink?.success(link) }
            } else {
                pendingInitialLink = link
            }
            return
        }

        if (isShareableIntent(intent)) {
            val captured = Intent(intent)
            if (shareSink != null) {
                Thread {
                    val payload = stageSharedFilesFromIntent(captured)
                    if (payload.isNotEmpty()) {
                        runOnUiThread { shareSink?.success(payload) }
                    }
                }.start()
            } else {
                pendingInitialShareIntent = captured
            }
        }
    }

    private fun extractDeepLink(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val data = intent.dataString ?: return null
        return if (data.startsWith("universalprint://", ignoreCase = true)) data else null
    }

    private fun isShareableIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        if (extractDeepLink(intent) != null) return false
        return action == Intent.ACTION_SEND ||
            action == Intent.ACTION_SEND_MULTIPLE ||
            (action == Intent.ACTION_VIEW && intent.data != null)
    }

    private fun stageSharedFilesFromIntent(intent: Intent): List<Map<String, Any>> {
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                getParcelableUri(intent, Intent.EXTRA_STREAM)?.let { uris.add(it) }
                if (uris.isEmpty()) {
                    val clip = intent.clipData
                    if (clip != null && clip.itemCount > 0) {
                        clip.getItemAt(0).uri?.let { uris.add(it) }
                    }
                }
                if (uris.isEmpty()) {
                    val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
                    if (!sharedText.isNullOrBlank()) {
                        return listOfNotNull(writeTextToTempShare(sharedText))
                    }
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                getParcelableUriList(intent, Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
                if (uris.isEmpty()) {
                    val clip = intent.clipData
                    if (clip != null) {
                        for (i in 0 until clip.itemCount) {
                            clip.getItemAt(i).uri?.let { uris.add(it) }
                        }
                    }
                }
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { uris.add(it) }
            }
        }

        if (uris.isEmpty()) return emptyList()
        cleanupStaleSharedFiles()

        val staged = mutableListOf<Map<String, Any>>()
        for (uri in uris.take(20)) {
            staged.add(copyUriToTempShare(uri, intent.type))
        }
        return staged
    }

    private fun getParcelableUri(intent: Intent, key: String): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(key)
        }
    }

    private fun getParcelableUriList(intent: Intent, key: String): ArrayList<Uri>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra(key)
        }
    }

    private fun ensureSharedDir(): File {
        val dir = File(applicationContext.cacheDir, "shared_imports")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun cleanupStaleSharedFiles() {
        try {
            val dir = File(applicationContext.cacheDir, "shared_imports")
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

    private fun copyUriToTempShare(uri: Uri, fallbackMime: String?): Map<String, Any> {
        return try {
            val mimeType = contentResolver.getType(uri) ?: fallbackMime ?: ""
            var displayName = queryDisplayName(uri) ?: uri.lastPathSegment ?: "shared_document"
            displayName = sanitizeFileName(displayName)
            if (!displayName.contains('.')) {
                val ext = resolveExtension(mimeType)
                if (!ext.isNullOrEmpty()) {
                    displayName = "$displayName.$ext"
                }
            }

            val dir = ensureSharedDir()
            val outFile = File(dir, "${UUID.randomUUID()}_$displayName")
            var totalBytes = 0L

            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        totalBytes += read
                        if (totalBytes > MAX_SHARED_FILE_BYTES) {
                            outFile.delete()
                            return mapOf("error" to "Shared file '$displayName' exceeds the 35 MB limit.")
                        }
                        output.write(buffer, 0, read)
                    }
                }
            } ?: return mapOf("error" to "Cannot read shared file '$displayName'.")

            if (totalBytes == 0L) {
                outFile.delete()
                return mapOf("error" to "Shared file '$displayName' is empty.")
            }

            mapOf(
                "name" to displayName,
                "path" to outFile.absolutePath,
                "mimeType" to mimeType
            )
        } catch (e: Exception) {
            mapOf("error" to (e.message ?: "Failed to import shared document."))
        }
    }

    private fun writeTextToTempShare(sharedText: String): Map<String, Any>? {
        return try {
            cleanupStaleSharedFiles()
            val bytes = sharedText.toByteArray(Charsets.UTF_8)
            if (bytes.size > MAX_SHARED_FILE_BYTES) {
                return mapOf("error" to "Shared text exceeds 35 MB limit.")
            }
            val dir = ensureSharedDir()
            val name = "Shared_Text.txt"
            val outFile = File(dir, "${UUID.randomUUID()}_$name")
            outFile.writeBytes(bytes)
            mapOf(
                "name" to name,
                "path" to outFile.absolutePath,
                "mimeType" to "text/plain"
            )
        } catch (e: Exception) {
            mapOf("error" to (e.message ?: "Failed to import shared text."))
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveExtension(mimeType: String): String? {
        val mapped = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType.lowercase())
        if (!mapped.isNullOrEmpty()) return mapped
        return when (mimeType.lowercase()) {
            "application/pdf" -> "pdf"
            "image/jpeg" -> "jpg"
            "image/png" -> "png"
            "text/plain" -> "txt"
            "text/csv", "text/comma-separated-values" -> "csv"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            else -> null
        }
    }

    private fun sanitizeFileName(raw: String): String {
        val clean = raw.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
        return if (clean.isEmpty()) "shared_document" else clean
    }

    private fun currentNetworkState(): Map<String, Any> {
        val networks = connectivityManager.allNetworks
        val selected = networks
            .mapNotNull { network -> connectivityManager.getNetworkCapabilities(network)?.let { network to it } }
            .sortedBy { (_, caps) ->
                when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> 0
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> 1
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> 2
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> 3
                    else -> 4
                }
            }
            .firstOrNull()

        val capabilities = selected?.second
        val transport = when {
            capabilities == null -> "none"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            else -> "unknown"
        }
        return mapOf(
            "connected" to (capabilities != null),
            "transport" to transport,
            "metered" to connectivityManager.isActiveNetworkMetered,
        )
    }

    private fun registerNetworkCallback() {
        if (networkCallback != null) return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = emitNetworkState()
            override fun onLost(network: Network) = emitNetworkState()
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) = emitNetworkState()
        }
        connectivityManager.registerNetworkCallback(NetworkRequest.Builder().build(), callback)
        networkCallback = callback
    }

    private fun emitNetworkState() {
        runOnUiThread { networkSink?.success(currentNetworkState()) }
    }

    private fun unregisterNetworkCallback() {
        val callback = networkCallback ?: return
        try { connectivityManager.unregisterNetworkCallback(callback) } catch (_: Exception) {}
        networkCallback = null
    }

    override fun onDestroy() {
        if (multicastLock?.isHeld == true) multicastLock?.release()
        multicastLock = null
        unregisterNetworkCallback()
        super.onDestroy()
    }
}
