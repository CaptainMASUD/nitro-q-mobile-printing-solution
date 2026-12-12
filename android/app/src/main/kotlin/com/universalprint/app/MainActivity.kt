package com.universalprint.app

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var networkSink: EventChannel.EventSink? = null
    private var deepLinkSink: EventChannel.EventSink? = null
    private var pendingInitialLink: String? = null
    private lateinit var connectivityManager: ConnectivityManager
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityManager = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        pendingInitialLink = extractDeepLink(intent)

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
        }
    }

    private fun extractDeepLink(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val data = intent.dataString ?: return null
        return if (data.startsWith("universalprint://", ignoreCase = true)) data else null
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
