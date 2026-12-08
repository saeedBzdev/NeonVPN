package com.neonvpn.neonvpn

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                            val core = call.argument<String>("core") ?: "mihomo"
                            val f = NeonVpnService.configFile(this, core)
                            f.parentFile?.mkdirs()
                            f.writeText(call.argument<String>("config") ?: "")
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("write", e.message, null)
                        }
                    }
                    "start" -> {
                        val i = Intent(this, NeonVpnService::class.java)
                            .setAction(NeonVpnService.ACTION_START)
                            .putExtra(NeonVpnService.EXTRA_CORE, call.argument<String>("core") ?: "mihomo")
                        NeonVpnService.state = "starting"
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
                                NeonVpnService.state = "idle"
                            }
                        }
                        result.success(true)
                    }
                    "status" -> result.success(mapOf(
                        "state" to NeonVpnService.state,
                        "error" to NeonVpnService.error,
                        "core" to NeonVpnService.coreName,
                    ))
                    "log" -> result.success(NeonVpnService.recentLog())
                    // Resolvers of the current underlying network (this app is excluded from its own
                    // VPN, so activeNetwork is the real Wi-Fi/mobile network). Used by the sing-box
                    // config: its "local" DNS can't work on Android (no /etc/resolv.conf).
                    "systemDns" -> {
                        val out = ArrayList<String>()
                        try {
                            val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
                            val nets = if (Build.VERSION.SDK_INT >= 23) listOfNotNull(cm.activeNetwork) else emptyList()
                            for (n in nets) {
                                val lp = cm.getLinkProperties(n) ?: continue
                                for (a in lp.dnsServers) a.hostAddress?.let { if (!out.contains(it)) out.add(it) }
                            }
                        } catch (_: Exception) {
                        }
                        result.success(out)
                    }
                    // Fallback traffic counters: bytes of this uid (the cores run as child processes
                    // under it). Returns -1 when the device doesn't support per-uid stats.
                    "uidTraffic" -> result.success(mapOf(
                        "tx" to TrafficStats.getUidTxBytes(Process.myUid()),
                        "rx" to TrafficStats.getUidRxBytes(Process.myUid()),
                    ))
                    "setTexts" -> {
                        val e = getSharedPreferences("neon_native", MODE_PRIVATE).edit()
                        for (k in listOf("connecting", "connected", "disconnect", "title")) {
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
