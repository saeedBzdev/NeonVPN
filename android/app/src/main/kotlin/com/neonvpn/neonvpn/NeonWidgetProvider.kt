package com.neonvpn.neonvpn

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Home-screen widget (v2.2.0): status dot + status text and a connect / disconnect action.
 * State comes from [NeonVpnService.state] (updated on every state change via [updateAll]); the
 * button sends a broadcast that starts (autostart path: last engine / config) or stops the service.
 */
class NeonWidgetProvider : AppWidgetProvider() {

    companion object {
        const val ACTION_TOGGLE = "com.neonvpn.WIDGET_TOGGLE"

        private val midStates = setOf("starting", "core", "reconnecting", "disconnecting")

        fun updateAll(ctx: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(ctx) ?: return
                val ids = mgr.getAppWidgetIds(ComponentName(ctx, NeonWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val views = buildViews(ctx)
                for (id in ids) mgr.updateAppWidget(id, views)
            } catch (_: Exception) {
            }
        }

        fun buildViews(ctx: Context): RemoteViews {
            val views = RemoteViews(ctx.packageName, R.layout.neon_widget)
            val state = NeonVpnService.state
            val (textRes, dotRes, actionRes) = when {
                state == "connected" ->
                    Triple(R.string.widget_connected, R.drawable.neon_dot_on, R.string.widget_disconnect)
                midStates.contains(state) ->
                    Triple(R.string.widget_connecting, R.drawable.neon_dot_mid, R.string.widget_disconnect)
                else ->
                    Triple(R.string.widget_disconnected, R.drawable.neon_dot_off, R.string.widget_connect)
            }
            views.setTextViewText(R.id.widget_status, ctx.getString(textRes))
            views.setTextViewText(R.id.widget_action, ctx.getString(actionRes))
            views.setInt(R.id.widget_dot, "setBackgroundResource", dotRes)
            val pi = PendingIntent.getBroadcast(
                ctx, 0,
                Intent(ctx, NeonWidgetProvider::class.java).setAction(ACTION_TOGGLE),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pi)
            return views
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val views = buildViews(context)
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TOGGLE) {
            if (NeonVpnService.active) {
                try {
                    context.startService(
                        Intent(context, NeonVpnService::class.java).setAction(NeonVpnService.ACTION_STOP))
                } catch (_: Exception) {
                }
            } else {
                AutoConnect.start(context)
            }
        }
        updateAll(context)
    }
}
