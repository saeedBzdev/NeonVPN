package com.neonvpn.neonvpn

import android.Manifest
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val reqVpn = 0x4e01
    private val reqNotif = 0x4e02
    private val reqPickFile = 0x4e03
    private val reqPickImage = 0x4e04
    private val reqScanQr = 0x4e05
    private var vpnResult: MethodChannel.Result? = null
    private var notifResult: MethodChannel.Result? = null
    private var pickResult: MethodChannel.Result? = null
    private var scanResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neonvpn/vpn")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepareVpn" -> {
                        val intent = VpnService.prepare(this)
                        if (intent == null) {
                            result.success(true)
                        } else {
                            vpnResult?.success(false)
                            vpnResult = result
                            try {
                                startActivityForResult(intent, reqVpn)
                            } catch (e: Exception) {
                                vpnResult = null
                                result.success(false)
                            }
                        }
                    }
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else {
                            notifResult?.success(false)
                            notifResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), reqNotif)
                        }
                    }
                    "writeConfig" -> {
                        try {
                            val f = NeonVpnService.configFile(this)
                            f.parentFile?.mkdirs()
                            f.writeText(call.argument<String>("config") ?: "")
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("write", e.message, null)
                        }
                    }
                    // OpenVPN engine: the candidate servers (sanitised VPN Gate configs, JSON) for libovpn.so.
                    "writeOpenVpnCandidates" -> {
                        try {
                            val f = Engines.openVpnCandidates(filesDir)
                            f.parentFile?.mkdirs()
                            val tmp = File(f.parentFile, "candidates.json.tmp")
                            tmp.writeText(call.argument<String>("json") ?: "[]")
                            tmp.setReadable(false, false); tmp.setReadable(true, true)
                            if (!tmp.renameTo(f)) { f.delete(); tmp.renameTo(f) }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("write", e.message, null)
                        }
                    }
                    "start" -> {
                        val i = Intent(this, NeonVpnService::class.java)
                            .setAction(NeonVpnService.ACTION_START)
                            .putExtra(NeonVpnService.EXTRA_CORE, NeonVpnService.CORE)
                            .putExtra(NeonVpnService.EXTRA_ENGINE, Engines.normalize(call.argument<String>("engine")))
                            .putExtra(NeonVpnService.EXTRA_NAT64, call.argument<String>("nat64") ?: "auto")
                            .putExtra(NeonVpnService.EXTRA_HANDSHAKE_VIA, call.argument<String>("handshakeVia") ?: "off")
                            .putExtra(NeonVpnService.EXTRA_MASQUE_SNI, call.argument<String>("masqueSni") ?: "")
                            .putExtra(NeonVpnService.EXTRA_TOR_BRIDGES, call.argument<String>("torBridges") ?: "auto")
                            .putExtra(NeonVpnService.EXTRA_TOR_BRIDGE_LINE, call.argument<String>("torBridgeLine") ?: "")
                            // v2.2.1: `aether://` servers pin peer / scan mode / IP family.
                            .putExtra(NeonVpnService.EXTRA_PEER, call.argument<String>("peer") ?: "")
                            .putExtra(NeonVpnService.EXTRA_SCAN, call.argument<String>("scan") ?: "")
                            .putExtra(NeonVpnService.EXTRA_IP, call.argument<String>("ip") ?: "")
                        NeonVpnService.setState("starting")
                        NeonVpnService.error = ""
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    }
                    "establish" -> {
                        startService(Intent(this, NeonVpnService::class.java)
                            .setAction(NeonVpnService.ACTION_ESTABLISH)
                            .putExtra(NeonVpnService.EXTRA_TITLE, call.argument<String>("title") ?: "Neon VPN"))
                        result.success(true)
                    }
                    "stop" -> {
                        if (NeonVpnService.state != "idle") {
                            try {
                                startService(Intent(this, NeonVpnService::class.java)
                                    .setAction(NeonVpnService.ACTION_STOP))
                            } catch (e: Exception) {
                                NeonVpnService.setState("idle")
                            }
                        }
                        result.success(true)
                    }
                    "status" -> result.success(mapOf(
                        "state" to NeonVpnService.state,
                        "error" to NeonVpnService.error,
                        "core" to NeonVpnService.coreName,
                        "engine" to NeonVpnService.engine,
                        "reconnects" to NeonVpnService.reconnects,
                        "auxActive" to NeonVpnService.auxActive,
                        "auxSpeed" to NeonVpnService.auxSpeed,
                    ))
                    // Which engines this build ships (a build without the Aether binaries hides its modes).
                    "engines" -> result.success(Engines.ALL.filter { e ->
                        Engines.requiredBinaries(e).all { File(applicationInfo.nativeLibraryDir, it).isFile }
                    })
                    // ---- split tunneling
                    "getSplit" -> {
                        val p = getSharedPreferences(NeonVpnService.PREFS, MODE_PRIVATE)
                        result.success(mapOf(
                            "mode" to (p.getString("split_mode", SplitTunnel.OFF) ?: SplitTunnel.OFF),
                            "apps" to SplitTunnel.parseApps(p.getString("split_apps", "")),
                        ))
                    }
                    "setSplit" -> {
                        val mode = call.argument<String>("mode") ?: SplitTunnel.OFF
                        val apps = call.argument<List<String>>("apps") ?: emptyList()
                        getSharedPreferences(NeonVpnService.PREFS, MODE_PRIVATE).edit()
                            .putString("split_mode", mode)
                            .putString("split_apps", SplitTunnel.parseApps(apps.joinToString("\n")).joinToString("\n"))
                            .apply()
                        result.success(true)
                    }
                    "listApps" -> background(result) { listApps() }
                    "appIcon" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        background(result) { appIcon(pkg) }
                    }
                    "log" -> result.success(NeonVpnService.recentLog())
                    // Fallback traffic counters: bytes of this uid (the cores run as child processes
                    // under it). Returns -1 when the device doesn't support per-uid stats.
                    "uidTraffic" -> result.success(mapOf(
                        "tx" to TrafficStats.getUidTxBytes(Process.myUid()),
                        "rx" to TrafficStats.getUidRxBytes(Process.myUid()),
                    ))
                    "setTexts" -> {
                        val e = getSharedPreferences("neon_native", MODE_PRIVATE).edit()
                        for (k in listOf("connecting", "connected", "disconnect", "title", "disconnected",
                                "reconnecting", "waitingNetwork")) {
                            call.argument<String>(k)?.let { e.putString("text_" + k, it) }
                        }
                        e.apply()
                        result.success(true)
                    }
                    // v2.2.0 "Add servers": pick a text file, read a QR from a gallery image, or scan one.
                    "pickFile" -> launchPick(result, reqPickFile, call.argument<String>("mime") ?: "*/*")
                    "pickImageQr" -> launchPick(result, reqPickImage, "image/*")
                    "scanQr" -> {
                        scanResult?.success(mapOf("cancelled" to true))
                        scanResult = result
                        try {
                            startActivityForResult(Intent(this, QrScanActivity::class.java), reqScanQr)
                        } catch (e: Exception) {
                            scanResult = null
                            result.error("camera", e.message, null)
                        }
                    }
                    // About page / maker box links (https only), opened in the browser / Telegram app.
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (!url.startsWith("https://")) {
                            result.success(false)
                        } else {
                            try {
                                val i = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                                    .addCategory(Intent.CATEGORY_BROWSABLE)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(i)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Opens the system document picker; the answer arrives in [onActivityResult]. */
    private fun launchPick(result: MethodChannel.Result, req: Int, mime: String) {
        pickResult?.success(null)
        pickResult = result
        try {
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivityForResult(i, req)
        } catch (e: Exception) {
            pickResult = null
            result.error("pick", e.message, null)
        }
    }

    /** Text of a picked document (up to 2 MB, UTF-8, must not look binary); null otherwise. */
    private fun readText(uri: android.net.Uri): String? {
        val input = contentResolver.openInputStream(uri) ?: return null
        input.use { ins ->
            val bos = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            while (true) {
                val n = ins.read(buf)
                if (n < 0) break
                bos.write(buf, 0, n)
                if (bos.size() > 2_000_000) return null
            }
            val bytes = bos.toByteArray()
            for (i in 0 until minOf(bytes.size, 4096)) if (bytes[i].toInt() == 0) return null
            return String(bytes, Charsets.UTF_8)
        }
    }

    private fun displayName(uri: android.net.Uri): String {
        try {
            contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { c -> if (c.moveToFirst()) c.getString(0)?.let { return it } }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: ""
    }

    /** Runs [work] off the UI thread and answers on it. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread({
            val r = try { work() } catch (e: Exception) { null }
            runOnUiThread { result.success(r) }
        }, "neon-bg").start()
    }

    /** Launchable apps (Android 11+ package visibility: the launcher <queries> intent in the manifest). */
    private fun listApps(): List<Map<String, Any>> {
        val pm = packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        val acts = pm.queryIntentActivities(launcher, 0)
        val seen = HashSet<String>()
        val out = ArrayList<Map<String, Any>>()
        for (ri in acts) {
            val ai = ri.activityInfo?.applicationInfo ?: continue
            val pkg = ai.packageName
            if (pkg == packageName || !seen.add(pkg)) continue
            out.add(mapOf(
                "package" to pkg,
                "label" to (ai.loadLabel(pm)?.toString() ?: pkg),
                "system" to ((ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0),
            ))
        }
        return out
    }

    private fun appIcon(pkg: String): ByteArray? {
        val d = packageManager.getApplicationIcon(pkg)
        val px = (40 * resources.displayMetrics.density).toInt().coerceIn(48, 160)
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        d.setBounds(0, 0, px, px)
        d.draw(c)
        val bos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, bos)
        bmp.recycle()
        return bos.toByteArray()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == reqVpn) {
            vpnResult?.success(resultCode == RESULT_OK)
            vpnResult = null
            return
        }
        if (requestCode == reqPickFile || requestCode == reqPickImage) {
            val res = pickResult
            pickResult = null
            if (res == null) return
            val uri = if (resultCode == RESULT_OK) data?.data else null
            if (uri == null) {
                res.success(null)
                return
            }
            val image = requestCode == reqPickImage
            Thread({
                var out: Any? = null
                try {
                    if (image) {
                        val bmp = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) }
                        val qr = if (bmp != null) try { QrUtils.decodeBitmap(bmp) } catch (_: Exception) { null } else null
                        out = mapOf("cancelled" to false, "text" to qr)
                    } else {
                        val text = readText(uri)
                        // null text = picked, but not a readable text file (binary / > 2 MB)
                        out = if (text != null) {
                            mapOf("name" to displayName(uri), "text" to text)
                        } else {
                            mapOf("name" to displayName(uri), "text" to null)
                        }
                    }
                } catch (_: Exception) {
                }
                runOnUiThread { res.success(out) }
            }, "neon-pick").start()
            return
        }
        if (requestCode == reqScanQr) {
            val res = scanResult
            scanResult = null
            if (res != null) {
                if (resultCode == RESULT_OK) {
                    res.success(mapOf("cancelled" to false, "text" to data?.getStringExtra("text")))
                } else {
                    res.success(mapOf(
                        "cancelled" to true,
                        "denied" to (data?.getBooleanExtra("denied", false) ?: false),
                        "error" to data?.getStringExtra("error"),
                    ))
                }
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == reqNotif) {
            notifResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            notifResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
