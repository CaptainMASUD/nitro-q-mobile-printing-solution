package com.universalprint.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.CancellationSignal
import android.provider.OpenableColumns
import android.provider.Settings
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/system_print")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "syncPrinters" -> {
                            val rawList = call.argument<List<*>>("printers").orEmpty()
                            val parsed = rawList.filterIsInstance<Map<*, *>>()
                            ShareBridge.saveSyncedPrinters(applicationContext, parsed)
                            result.success(true)
                        }
                        "openSystemPrintSettings" -> {
                            val settingsIntent = Intent(Settings.ACTION_PRINT_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("SYSTEM_PRINT", e.message ?: "System print error", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "getInitialSharedFiles") {
                    val sysPending = ShareBridge.drainPendingSystemPrints()
                    val shareIntent = pendingInitialShareIntent
                    pendingInitialShareIntent = null
                    if (shareIntent == null) {
                        result.success(sysPending)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val payload = sysPending + stageSharedFilesFromIntent(shareIntent)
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
                    ShareBridge.activeShareSink = events
                }

                override fun onCancel(arguments: Any?) {
                    shareSink = null
                    ShareBridge.activeShareSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/jobs")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getVaultDir" -> {
                            val dir = File(applicationContext.filesDir, "print_vault")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        }
                        "requestNotificationPermission" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                                    PackageManager.PERMISSION_GRANTED
                                if (!granted) {
                                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1042)
                                }
                                result.success(granted)
                            } else {
                                result.success(true)
                            }
                        }
                        "showNotification" -> {
                            val id = (call.argument<Number>("id")?.toInt()) ?: (System.currentTimeMillis() and 0x7fffffff).toInt()
                            val title = call.argument<String>("title") ?: "NitroQ"
                            val body = call.argument<String>("body") ?: ""
                            val isAlert = call.argument<Boolean>("isAlert") ?: false
                            val posted = postPrintNotification(id, title, body, isAlert)
                            result.success(posted)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("JOBS_CHANNEL", e.message ?: "Notification error", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "universal_print/biometrics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canAuthenticate" -> result.success(canUseBiometrics())
                    "authenticate" -> {
                        val title = call.argument<String>("title") ?: "Unlock NitroQ Files"
                        val subtitle = call.argument<String>("subtitle") ?: "Authenticate to access authorized PC folders"
                        authenticateWithBiometrics(title, subtitle, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun canUseBiometrics(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bm = getSystemService(BiometricManager::class.java)
                val status = bm?.canAuthenticate(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
                status == BiometricManager.BIOMETRIC_SUCCESS
            } else {
                packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun authenticateWithBiometrics(
        title: String,
        subtitle: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success(false)
            return
        }

        try {
            var replied = false
            val builder = BiometricPrompt.Builder(this)
                .setTitle(title)
                .setSubtitle(subtitle)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
            } else if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) {
                @Suppress("DEPRECATION")
                builder.setDeviceCredentialAllowed(true)
            } else {
                builder.setNegativeButton("Use File PIN", mainExecutor) { _, _ ->
                    if (!replied) {
                        replied = true
                        result.success(false)
                    }
                }
            }

            val prompt = builder.build()
            val signal = CancellationSignal()
            prompt.authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    if (!replied) {
                        replied = true
                        result.success(true)
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (!replied) {
                        replied = true
                        result.success(false)
                    }
                }

                override fun onAuthenticationFailed() {
                    // System keeps prompt open until max attempts or cancel.
                }
            })
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun postPrintNotification(id: Int, title: String, body: String, isAlert: Boolean): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }

        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = if (isAlert) "nitroq_print_alerts" else "nitroq_print_updates"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelName = if (isAlert) "Print Job Alerts" else "Print Job Updates"
            val importance = if (isAlert) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT
            if (manager.getNotificationChannel(channelId) == null) {
                manager.createNotificationChannel(NotificationChannel(channelId, channelName, importance))
            }
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)
        val iconRes = if (applicationInfo.icon != 0) applicationInfo.icon else android.R.drawable.ic_dialog_info

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setSmallIcon(iconRes)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(contentIntent)
            .build()

        manager.notify(id, notification)
        return true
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
            if (intent.action == ShareBridge.ACTION_SYSTEM_PRINT) {
                val pending = ShareBridge.drainPendingSystemPrints()
                if (pending.isNotEmpty()) {
                    if (shareSink != null) {
                        runOnUiThread { shareSink?.success(pending) }
                    }
                }
                return
            }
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
        return action == ShareBridge.ACTION_SYSTEM_PRINT ||
            action == Intent.ACTION_SEND ||
            action == Intent.ACTION_SEND_MULTIPLE ||
            (action == Intent.ACTION_VIEW && intent.data != null)
    }

    private fun stageSharedFilesFromIntent(intent: Intent): List<Map<String, Any>> {
        if (intent.action == ShareBridge.ACTION_SYSTEM_PRINT) {
            return ShareBridge.drainPendingSystemPrints()
        }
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
                    val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
                    val htmlText = intent.getStringExtra(Intent.EXTRA_HTML_TEXT)
                    if (!htmlText.isNullOrBlank()) {
                        return listOfNotNull(writeHtmlToTempShare(htmlText, subject))
                    }
                    if (!sharedText.isNullOrBlank()) {
                        return listOfNotNull(writeTextToTempShare(sharedText, subject))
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
            var outFile = File(dir, "${UUID.randomUUID()}_$displayName")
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

            // Browser / Chrome / Telegram content:// downloads often omit extensions and use octet-stream.
            if (!displayName.contains('.')) {
                val sniffedExt = sniffExtensionFromFile(outFile)
                if (!sniffedExt.isNullOrEmpty()) {
                    val renamedName = "$displayName.$sniffedExt"
                    val renamedFile = File(dir, "${UUID.randomUUID()}_$renamedName")
                    if (outFile.renameTo(renamedFile)) {
                        outFile = renamedFile
                    }
                    displayName = renamedName
                }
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

    private fun writeHtmlToTempShare(htmlText: String, subject: String?): Map<String, Any>? {
        return try {
            cleanupStaleSharedFiles()
            val bytes = htmlText.toByteArray(Charsets.UTF_8)
            if (bytes.size > MAX_SHARED_FILE_BYTES) {
                return mapOf("error" to "Shared HTML exceeds 35 MB limit.")
            }
            val dir = ensureSharedDir()
            val safeSubj = sanitizeFileName(subject?.trim().orEmpty())
            val name = if (safeSubj != "shared_document") "$safeSubj.html" else "Shared_Page.html"
            val outFile = File(dir, "${UUID.randomUUID()}_$name")
            outFile.writeBytes(bytes)
            mapOf(
                "name" to name,
                "path" to outFile.absolutePath,
                "mimeType" to "text/html",
                if (!subject.isNullOrBlank()) "subject" to subject.trim() else "subject" to "",
            )
        } catch (e: Exception) {
            mapOf("error" to (e.message ?: "Failed to import shared page."))
        }
    }

    private fun writeTextToTempShare(sharedText: String, subject: String? = null): Map<String, Any>? {
        return try {
            cleanupStaleSharedFiles()
            val urlMatch = Regex("""https?://\S+""", RegexOption.IGNORE_CASE).find(sharedText.trim())
            val trimmed = sharedText.trim()
            val isPureUrl = urlMatch != null && (
                urlMatch.value.length >= trimmed.length - 4 ||
                    trimmed.startsWith("http://", ignoreCase = true) ||
                    trimmed.startsWith("https://", ignoreCase = true)
            )
            val contentText = if (!subject.isNullOrBlank() && !isPureUrl) {
                "Subject: ${subject.trim()}\n\n$sharedText"
            } else {
                sharedText
            }
            val bytes = contentText.toByteArray(Charsets.UTF_8)
            if (bytes.size > MAX_SHARED_FILE_BYTES) {
                return mapOf("error" to "Shared text exceeds 35 MB limit.")
            }
            val dir = ensureSharedDir()
            val safeSubj = sanitizeFileName(subject?.trim().orEmpty())
            val name = if (safeSubj != "shared_document") "$safeSubj.txt" else "Shared_Text.txt"
            val outFile = File(dir, "${UUID.randomUUID()}_$name")
            outFile.writeBytes(bytes)
            val result = mutableMapOf<String, Any>(
                "name" to name,
                "path" to outFile.absolutePath,
                "mimeType" to "text/plain",
            )
            if (!subject.isNullOrBlank()) result["subject"] = subject.trim()
            if (isPureUrl && urlMatch != null) result["sourceUrl"] = urlMatch.value
            result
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
            "text/html", "application/xhtml+xml" -> "html"
            "message/rfc822" -> "eml"
            "text/csv", "text/comma-separated-values" -> "csv"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            "application/msword", "application/vnd.ms-word" -> "doc"
            "application/rtf", "text/rtf" -> "rtf"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
            "application/vnd.ms-excel.sheet.macroenabled.12" -> "xlsm"
            "application/vnd.ms-excel",
            "application/msexcel",
            "application/x-msexcel",
            "application/x-ms-excel",
            "application/x-excel",
            "application/x-dos_ms_excel",
            "application/xls",
            "application/x-xls" -> "xls"
            else -> null
        }
    }

    private fun sniffExtensionFromFile(file: File): String? {
        return try {
            val head = ByteArray(64)
            val count = file.inputStream().use { it.read(head) }
            if (count <= 0) return null
            if (count >= 5 && String(head, 0, 5, Charsets.US_ASCII) == "%PDF-") return "pdf"
            if (count >= 3 && (head[0].toInt() and 0xFF) == 0xFF && (head[1].toInt() and 0xFF) == 0xD8 && (head[2].toInt() and 0xFF) == 0xFF) return "jpg"
            if (count >= 4 && (head[0].toInt() and 0xFF) == 0x89 && head[1] == 0x50.toByte() && head[2] == 0x4E.toByte() && head[3] == 0x47.toByte()) return "png"
            val textHead = String(head, 0, count, Charsets.UTF_8).trimStart().lowercase()
            if (textHead.startsWith("{\\rtf")) return "rtf"
            if (textHead.startsWith("<html") || textHead.startsWith("<!doctype")) return "html"
            null
        } catch (_: Exception) {
            null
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
        if (ShareBridge.activeShareSink === shareSink) {
            ShareBridge.activeShareSink = null
        }
        shareSink = null
        if (multicastLock?.isHeld == true) multicastLock?.release()
        multicastLock = null
        unregisterNetworkCallback()
        super.onDestroy()
    }
}
