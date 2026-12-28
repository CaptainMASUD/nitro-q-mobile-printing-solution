package com.universalprint.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PrintAttributes
import android.print.PrinterCapabilitiesInfo
import android.print.PrinterId
import android.print.PrinterInfo
import android.printservice.PrintJob
import android.printservice.PrintService
import android.printservice.PrinterDiscoverySession
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * Android System PrintService allowing Gmail, Chrome, Google Drive, Photos, and
 * File Managers to print directly to Universal Print saved Windows & IPP printers.
 */
class UniversalPrintService : PrintService() {
    companion object {
        const val VIRTUAL_CHOOSE_ID = "__universal_print_choose__"
        private const val CHANNEL_ID = "nitroq_system_print_handoff"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreatePrinterDiscoverySession(): PrinterDiscoverySession {
        return UniversalDiscoverySession(this)
    }

    override fun onRequestCancelPrintJob(printJob: PrintJob) {
        printJob.cancel()
    }

    override fun onPrintJobQueued(printJob: PrintJob) {
        val info = printJob.info
        val started = printJob.start()
        if (!started) {
            printJob.fail("Could not start Universal Print job.")
            return
        }

        val dataFd = printJob.document.data
        if (dataFd == null) {
            printJob.fail("Source application provided an empty document.")
            return
        }

        val rawLabel = info.label?.trim().orEmpty()
        val cleanBase = ShareBridge.sanitizeFileName(
            if (rawLabel.isNotEmpty()) rawLabel else "Print_Document"
        )
        val fileName = if (cleanBase.lowercase().endsWith(".pdf")) cleanBase else "$cleanBase.pdf"
        val printerLocalId = info.printerId?.localId
        val targetPrinterId = if (printerLocalId == null || printerLocalId == VIRTUAL_CHOOSE_ID) {
            ""
        } else {
            printerLocalId
        }
        val copies = info.copies.coerceIn(1, 99)
        val mediaSize = info.attributes.mediaSize
        val paperKey = mapMediaSize(mediaSize)
        val landscape = mediaSize != null && !mediaSize.isPortrait

        Thread {
            try {
                ShareBridge.cleanupStaleSharedFiles(applicationContext)
                val outFile = File(
                    ShareBridge.ensureSharedDir(applicationContext),
                    "${UUID.randomUUID()}_$fileName"
                )
                var totalBytes = 0L
                ParcelFileDescriptor.AutoCloseInputStream(dataFd).use { input ->
                    FileOutputStream(outFile).use { output ->
                        val buffer = ByteArray(16 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            totalBytes += read
                            if (totalBytes > ShareBridge.MAX_SHARED_FILE_BYTES) {
                                outFile.delete()
                                mainHandler.post {
                                    printJob.fail("Document exceeds 35 MB limit.")
                                }
                                return@Thread
                            }
                            output.write(buffer, 0, read)
                        }
                    }
                }

                if (totalBytes <= 0L) {
                    outFile.delete()
                    mainHandler.post {
                        printJob.fail("Document PDF was empty.")
                    }
                    return@Thread
                }

                val payload = mapOf<String, Any>(
                    "name" to fileName,
                    "path" to outFile.absolutePath,
                    "mimeType" to "application/pdf",
                    "isSystemPrint" to true,
                    "targetPrinterId" to targetPrinterId,
                    "copies" to copies,
                    "paperSize" to paperKey,
                    "landscape" to landscape,
                )

                mainHandler.post {
                    ShareBridge.enqueueSystemPrint(payload)
                    postHandoffNotification(fileName, targetPrinterId.isNotEmpty())
                    try {
                        startActivity(ShareBridge.buildLaunchIntent(applicationContext))
                    } catch (_: Exception) {
                        // Notification above allows 1-tap open if OEM restricts background launch
                    }
                    printJob.complete()
                }
            } catch (e: Exception) {
                mainHandler.post {
                    printJob.fail(e.message ?: "Failed to transfer print job to Universal Print.")
                }
            }
        }.start()
    }

    private fun mapMediaSize(mediaSize: PrintAttributes.MediaSize?): String {
        val id = mediaSize?.id?.lowercase().orEmpty()
        return when {
            id.contains("letter") -> "letter"
            id.contains("legal") -> "legal"
            else -> "a4"
        }
    }

    private fun postHandoffNotification(fileName: String, hasTargetPrinter: Boolean) {
        try {
            val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                manager.getNotificationChannel(CHANNEL_ID) == null
            ) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "Direct System Printing",
                        NotificationManager.IMPORTANCE_HIGH
                    )
                )
            }

            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pendingIntent = PendingIntent.getActivity(
                applicationContext,
                2048,
                ShareBridge.buildLaunchIntent(applicationContext),
                pendingFlags
            )
            val iconRes = if (applicationInfo.icon != 0) applicationInfo.icon else android.R.drawable.ic_menu_send
            val body = if (hasTargetPrinter) {
                "Sending $fileName to your selected printer. Tap to track progress."
            } else {
                "Tap to choose a printer for $fileName."
            }

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(applicationContext, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(applicationContext)
            }
            val notification = builder
                .setSmallIcon(iconRes)
                .setContentTitle("NitroQ")
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)
                .build()
            manager.notify(2048, notification)
        } catch (_: Exception) {
        }
    }
}

private class UniversalDiscoverySession(
    private val service: UniversalPrintService,
) : PrinterDiscoverySession() {
    private var prefsListener: android.content.SharedPreferences.OnSharedPreferenceChangeListener? = null

    override fun onStartPrinterDiscovery(priorityList: MutableList<PrinterId>) {
        if (prefsListener == null) {
            val prefs = service.applicationContext.getSharedPreferences(
                ShareBridge.PREFS_PRINTERS,
                Context.MODE_PRIVATE
            )
            val listener = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
                if (key == ShareBridge.KEY_PRINTERS_JSON) {
                    Handler(Looper.getMainLooper()).post { publishPrinters() }
                }
            }
            prefs.registerOnSharedPreferenceChangeListener(listener)
            prefsListener = listener
        }
        publishPrinters()
    }

    override fun onStopPrinterDiscovery() {}

    override fun onValidatePrinters(printerIds: MutableList<PrinterId>) {
        publishPrinters()
    }

    override fun onStartPrinterStateTracking(printerId: PrinterId) {
        publishPrinters()
    }

    override fun onStopPrinterStateTracking(printerId: PrinterId) {}

    override fun onDestroy() {
        val listener = prefsListener ?: return
        prefsListener = null
        try {
            service.applicationContext
                .getSharedPreferences(ShareBridge.PREFS_PRINTERS, Context.MODE_PRIVATE)
                .unregisterOnSharedPreferenceChangeListener(listener)
        } catch (_: Exception) {
        }
    }

    private fun publishPrinters() {
        val saved = ShareBridge.loadSyncedPrinters(service).sortedByDescending { it.isDefault }
        val built = mutableListOf<PrinterInfo>()

        for (spec in saved) {
            val pid = service.generatePrinterId(spec.id)
            val capsBuilder = PrinterCapabilitiesInfo.Builder(pid)
                .addMediaSize(PrintAttributes.MediaSize.ISO_A4, true)
                .addMediaSize(PrintAttributes.MediaSize.NA_LETTER, false)
                .addMediaSize(PrintAttributes.MediaSize.NA_LEGAL, false)
                .addResolution(PrintAttributes.Resolution("300dpi", "300 DPI", 300, 300), true)
                .addResolution(PrintAttributes.Resolution("600dpi", "600 DPI", 600, 600), false)
                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)

            val colorMask = if (spec.supportsColor == false) {
                PrintAttributes.COLOR_MODE_MONOCHROME
            } else {
                PrintAttributes.COLOR_MODE_MONOCHROME or PrintAttributes.COLOR_MODE_COLOR
            }
            val defaultColor = if (spec.supportsColor == false) {
                PrintAttributes.COLOR_MODE_MONOCHROME
            } else {
                PrintAttributes.COLOR_MODE_COLOR
            }
            capsBuilder.setColorModes(colorMask, defaultColor)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val duplexMask = if (spec.supportsDuplex == true) {
                    PrintAttributes.DUPLEX_MODE_NONE or PrintAttributes.DUPLEX_MODE_LONG_EDGE
                } else {
                    PrintAttributes.DUPLEX_MODE_NONE
                }
                capsBuilder.setDuplexModes(duplexMask, PrintAttributes.DUPLEX_MODE_NONE)
            }

            // Keep saved paired printers selectable as STATUS_IDLE so Android/Chrome
            // does not hide temporarily offline printers in collapsed OEM menus.
            val desc = buildString {
                if (spec.isDefault) append("Default • ")
                if (!spec.isOnline) append("Offline • ")
                append(if (spec.type == "ipp") "Wi-Fi IPP" else "Windows Host")
                if (spec.host.isNotEmpty()) {
                    append(" • ")
                    append(spec.host)
                }
            }
            built.add(
                PrinterInfo.Builder(pid, spec.name, PrinterInfo.STATUS_IDLE)
                    .setDescription(desc)
                    .setCapabilities(capsBuilder.build())
                    .build()
            )
        }

        // Always provide an in-app picker entry so Gmail/Chrome/Files can print even before setup
        val choosePid = service.generatePrinterId(UniversalPrintService.VIRTUAL_CHOOSE_ID)
        val chooseCaps = PrinterCapabilitiesInfo.Builder(choosePid)
            .addMediaSize(PrintAttributes.MediaSize.ISO_A4, true)
            .addMediaSize(PrintAttributes.MediaSize.NA_LETTER, false)
            .addMediaSize(PrintAttributes.MediaSize.NA_LEGAL, false)
            .addResolution(PrintAttributes.Resolution("300dpi", "300 DPI", 300, 300), true)
            .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
            .setColorModes(
                PrintAttributes.COLOR_MODE_MONOCHROME or PrintAttributes.COLOR_MODE_COLOR,
                PrintAttributes.COLOR_MODE_COLOR
            )
            .build()

        built.add(
            PrinterInfo.Builder(
                choosePid,
                if (saved.isEmpty()) "NitroQ" else "Choose Printer in App...",
                PrinterInfo.STATUS_IDLE
            )
                .setDescription("Open NitroQ options & printers")
                .setCapabilities(chooseCaps)
                .build()
        )

        addPrinters(built)
    }
}
