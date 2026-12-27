package com.neonvpn.neonvpn

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiInfo
import android.os.Build

/**
 * Auto-connect on unsafe Wi-Fi (v2.2.0, default off).
 *
 * Checks: the user toggle is on, the tunnel is down, and the current network is an *open*
 * (unencrypted) Wi-Fi. Security detection uses WifiInfo#getCurrentSecurityMode (API 33+); on older
 * devices it cannot be determined without a location permission, so nothing is started (fail-open
 * for connectivity: the app behaves exactly as before).
 */
object AutoConnect {

    fun checkAndStart(ctx: Context): Boolean {
        val p = ctx.getSharedPreferences(NeonVpnService.PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("auto_wifi", false)) return false
        if (NeonVpnService.active) return false
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        val caps = cm.activeNetwork?.let { cm.getNetworkCapabilities(it) } ?: return false
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return false
        if (Build.VERSION.SDK_INT >= 33) {
            val wm = ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as? android.net.wifi.WifiManager
            // WifiInfo#getCurrentSecurityMode is a system API — call it reflectively so the public
            // SDK compiles; SECURITY_TYPE_OPEN == 0. Reflection failure = cannot detect (fail-open).
            val mode = try {
                val info = wm?.connectionInfo ?: -1
                if (info is Int) info
                else WifiInfo::class.java.getMethod("getCurrentSecurityMode").invoke(info) as? Int ?: -1
            } catch (_: Exception) {
                -1
            }
            if (mode != 0) return false // 0 = WifiInfo.SECURITY_TYPE_OPEN
        } else {
            return false
        }
        return start(ctx)
    }

    /** Starts the service with the last engine / config (same path as the Quick Settings tile). */
    fun start(ctx: Context): Boolean = try {
        val i = Intent(ctx, NeonVpnService::class.java)
        NeonVpnService.setState("starting")
        NeonVpnService.error = ""
        if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        true
    } catch (_: Exception) {
        false
    }
}
