package com.neonvpn.neonvpn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Auto-connect on boot (v2.2.0, default off): when the user enabled the toggle and the last state
 * was connected, the VPN service is started with the last engine / config (mihomo reads its ports
 * from ports.json next to the config, so a boot start uses the same session surface as the UI).
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val p = context.getSharedPreferences(NeonVpnService.PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("auto_boot", false) || !p.getBoolean("last_connected", false)) return
        val pending = goAsync()
        Thread({
            try {
                AutoConnect.start(context)
            } finally {
                pending.finish()
            }
        }, "neon-boot").start()
    }
}
