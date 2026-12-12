package com.neonvpn.neonvpn

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick Settings tile (v2.0.0): one tap connects with the last engine / server list (the service's
 * autostart path, same as always-on VPN) or disconnects. When the VPN permission has not been given
 * yet, or there is no configuration yet (the app was never connected), the app is opened instead.
 */
class NeonTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        refresh()
    }

    override fun onClick() {
        super.onClick()
        if (NeonVpnService.active) {
            try {
                startService(Intent(this, NeonVpnService::class.java).setAction(NeonVpnService.ACTION_STOP))
            } catch (_: Exception) {
            }
            refresh(Tile.STATE_INACTIVE)
            return
        }
        val needsApp = VpnService.prepare(this) != null || !NeonVpnService.configFile(this).exists()
        if (needsApp) {
            openApp()
            return
        }
        val i = Intent(this, NeonVpnService::class.java).setAction(NeonVpnService.ACTION_AUTOSTART)
        try {
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
            refresh(Tile.STATE_ACTIVE)
        } catch (_: Exception) {
            openApp()
        }
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            val pi = PendingIntent.getActivity(this, 3, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    private fun refresh(forced: Int? = null) {
        val tile = qsTile ?: return
        val st = NeonVpnService.state
        tile.state = forced ?: if (NeonVpnService.active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = getString(R.string.app_name)
        tile.icon = Icon.createWithResource(this, R.drawable.ic_stat_neon)
        if (Build.VERSION.SDK_INT >= 29) {
            val p = getSharedPreferences(NeonVpnService.PREFS, MODE_PRIVATE)
            tile.subtitle = when (st) {
                "connected" -> p.getString("text_connected", "Connected")
                "starting", "core" -> p.getString("text_connecting", "Connecting…")
                "reconnecting" -> p.getString("text_reconnecting", "Reconnecting…")
                else -> p.getString("text_disconnected", "Disconnected")
            }
        }
        tile.updateTile()
    }
}
