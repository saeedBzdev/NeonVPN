package com.neonvpn.neonvpn

import android.Manifest
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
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
    private var vpnResult: MethodChannel.Result? = null
    private var notifResult: MethodChannel.Result? = null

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
