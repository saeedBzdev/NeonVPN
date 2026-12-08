package com.neonvpn.neonvpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.File
import java.io.FileDescriptor
import java.net.InetSocketAddress
import java.net.Socket
import java.util.ArrayDeque

/**
 * Neon VPN service.
 *
 * Phase 1 (ACTION_START): foreground notification, then the selected core (sing-box or mihomo,
 * shipped as lib*.so executables in nativeLibraryDir) is started as a child process with the
 * config Dart generated. It exposes a mixed SOCKS/HTTP inbound on 127.0.0.1:10808 and a Clash API
 * on 127.0.0.1:19090, which Dart uses to delay-test and pick a server.
 *
 * Phase 2 (ACTION_ESTABLISH): the TUN is created (own package excluded so the core's sockets
 * never loop back into the tunnel) and handed to tun2socks (badvpn, --sock-path fd passing),
 * which forwards everything to the core's SOCKS inbound (UDP via SOCKS5 UDP ASSOCIATE).
 */
class NeonVpnService : VpnService() {

    companion object {
        const val TAG = "NeonVPN"
        const val ACTION_START = "com.neonvpn.START"
        const val ACTION_ESTABLISH = "com.neonvpn.ESTABLISH"
        const val ACTION_STOP = "com.neonvpn.STOP"
        const val EXTRA_CORE = "core"
        const val EXTRA_TITLE = "title"
        const val SOCKS_PORT = 10808
        private const val CHANNEL = "neonvpn_service"
        private const val NOTIF_ID = 7
        private const val TUN_V4 = "26.26.26.1"
        private const val TUN_V4_PEER = "26.26.26.2"
        private const val TUN_V6 = "da26:2626::1"
        private const val TUN_V6_PEER = "da26:2626::2"

        /** idle | starting | core | connected | error */
        @Volatile var state: String = "idle"
        @Volatile var error: String = ""
        @Volatile var coreName: String = ""
        private val logLines = ArrayDeque<String>()

        fun log(line: String) {
            synchronized(logLines) {
                logLines.addLast(line)
                while (logLines.size > 60) logLines.removeFirst()
            }
        }

        fun recentLog(): String = synchronized(logLines) { logLines.joinToString("\n") }

        fun configFile(ctx: Context, core: String): File =
            File(ctx.filesDir, if (core == "mihomo") "mihomo/config.yaml" else "singbox/config.json")
    }

    private var coreProc: Process? = null
    private var tunProc: Process? = null
    private var tun: ParcelFileDescriptor? = null
    @Volatile private var stopping = false
    private var title = "Neon VPN"

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        when (action) {
            ACTION_STOP -> {
                stopVpn("")
                return START_NOT_STICKY
            }
            ACTION_ESTABLISH -> {
                title = intent.getStringExtra(EXTRA_TITLE) ?: title
                Thread({ establish() }, "neon-establish").start()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                title = text("title", title)
                val core = intent.getStringExtra(EXTRA_CORE) ?: "mihomo"
                goForeground(text("connecting", "Connecting…"))
                Thread({ startCore(core, false) }, "neon-start").start()
            }
            else -> {
                title = text("title", title)
                // Always-on VPN / system restart: reuse the last config, let the core's url-test
                // group pick the server, and bring the tunnel up on its own.
                val core = lastCoreWithMigration()
                goForeground(text("connecting", "Connecting…"))
                Thread({ startCore(core, true) }, "neon-autostart").start()
            }
        }
        return START_NOT_STICKY
    }

    private fun text(key: String, def: String): String =
        getSharedPreferences("neon_native", MODE_PRIVATE).getString("text_$key", null) ?: def

    /** v2.1.0: Mihomo is the default core. A sing-box "last_core" saved by v2.0.0 is switched once
     *  to mihomo (if a mihomo config exists) so always-on restarts use the core that works. */
    private fun lastCoreWithMigration(): String {
        val prefs = getSharedPreferences("neon_native", MODE_PRIVATE)
        if (!prefs.getBoolean("core_default_v21", false)) {
            val e = prefs.edit().putBoolean("core_default_v21", true)
            if (prefs.getString("last_core", null) != "mihomo" && configFile(this, "mihomo").exists()) {
                e.putString("last_core", "mihomo")
            }
            e.apply()
        }
        val c = prefs.getString("last_core", null)
        return if (c == "singbox" && configFile(this, "singbox").exists()) "singbox"
        else if (configFile(this, "mihomo").exists()) "mihomo" else c ?: "mihomo"
    }

    private fun goForeground(text: String) {
        val n = buildNotification(text)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun buildNotification(text: String): Notification {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            val ch = NotificationChannel(CHANNEL, "VPN status", NotificationManager.IMPORTANCE_LOW)
            ch.setShowBadge(false)
            nm.createNotificationChannel(ch)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), piFlags)
        val stop = PendingIntent.getService(this, 1,
            Intent(this, NeonVpnService::class.java).setAction(ACTION_STOP), piFlags)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
        else @Suppress("DEPRECATION") Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_neon)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .setShowWhen(false)
        if (Build.VERSION.SDK_INT >= 23) {
            b.addAction(Notification.Action.Builder(null, text("disconnect", "Disconnect"), stop).build())
        }
        if (Build.VERSION.SDK_INT >= 31) {
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return b.build()
    }

    private fun updateNotification(text: String) {
        try {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, buildNotification(text))
        } catch (e: Exception) {
            Log.w(TAG, "notify failed", e)
        }
    }

    // ------------------------------------------------------------------ core

    private fun binary(name: String): File = File(applicationInfo.nativeLibraryDir, name)

    @Synchronized
    private fun startCore(core: String, autoEstablish: Boolean) {
        stopping = false
        killChildren()
        killStale()
        state = "starting"
        error = ""
        coreName = core
        getSharedPreferences("neon_native", MODE_PRIVATE).edit().putString("last_core", core).apply()
        val cfg = configFile(this, core)
        if (!cfg.exists()) {
            fail("No configuration yet - open the app once")
            return
        }
        val exe = binary(if (core == "mihomo") "libmihomo.so" else "libsingbox.so")
        if (!exe.isFile) {
            fail("Core binary missing: ${exe.name}")
            return
        }
        val workDir = cfg.parentFile!!
        val cmd = if (core == "mihomo") {
            listOf(exe.absolutePath, "-d", workDir.absolutePath, "-f", cfg.absolutePath)
        } else {
            listOf(exe.absolutePath, "run", "-c", cfg.absolutePath, "-D", workDir.absolutePath, "--disable-color")
        }
        try {
            val pb = ProcessBuilder(cmd).directory(workDir).redirectErrorStream(true)
            pb.environment()["HOME"] = workDir.absolutePath
            pb.environment()["TMPDIR"] = cacheDir.absolutePath
            val p = pb.start()
            coreProc = p
            savePid("core.pid", p)
            pump(p, core)
            watch(p, core)
        } catch (e: Exception) {
            fail("Could not start $core: ${e.message}")
            return
        }
        // Wait until the mixed inbound accepts connections.
        val deadline = System.currentTimeMillis() + 15000
        while (System.currentTimeMillis() < deadline && !stopping) {
            val cp = coreProc ?: return
            if (!cp.isAliveCompat()) {
                fail("$core exited: " + recentLog().lines().takeLast(3).joinToString(" | "))
                return
            }
            if (portOpen(SOCKS_PORT)) {
                state = "core"
                log("$core ready on 127.0.0.1:$SOCKS_PORT")
                if (autoEstablish) establish()
                return
            }
            Thread.sleep(150)
        }
        if (!stopping) fail("$core did not start in time")
    }

    private fun Process.isAliveCompat(): Boolean = try {
        exitValue(); false
    } catch (e: IllegalThreadStateException) {
        true
    }

    private fun portOpen(port: Int): Boolean = try {
        Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 300) }
        true
    } catch (e: Exception) {
        false
    }

    private fun pump(p: Process, tag: String) {
        Thread({
            try {
                p.inputStream.bufferedReader().forEachLine { line ->
                    log("$tag: $line")
                    Log.i(TAG, "$tag: $line")
                }
            } catch (_: Exception) {
            }
        }, "neon-log-$tag").start()
    }

    private fun watch(p: Process, tag: String) {
        Thread({
            val code = try { p.waitFor() } catch (e: InterruptedException) { -1 }
            log("$tag exited ($code)")
            if (!stopping && (coreProc === p || tunProc === p)) {
                stopVpn("$tag stopped unexpectedly (exit $code)")
            }
        }, "neon-wait-$tag").start()
    }

    private fun savePid(name: String, p: Process) {
        try {
            val f = p.javaClass.getDeclaredField("pid")
            f.isAccessible = true
            File(filesDir, name).writeText(f.getInt(p).toString())
        } catch (_: Exception) {
        }
    }

    /** Kill core / tun2socks processes left over from a crashed app process (same uid). */
    private fun killStale() {
        for (name in listOf("core.pid", "tun.pid")) {
            val f = File(filesDir, name)
            try {
                val pid = f.readText().trim().toInt()
                val cmdline = File("/proc/$pid/cmdline").takeIf { it.exists() }?.readText() ?: ""
                if (cmdline.contains(applicationInfo.nativeLibraryDir)) {
                    android.os.Process.killProcess(pid)
                    Log.i(TAG, "killed stale pid $pid")
                    Thread.sleep(200)
                }
            } catch (_: Exception) {
            }
            f.delete()
        }
    }

    // ------------------------------------------------------------------ tunnel

    @Synchronized
    private fun establish() {
        if (state != "core" || coreProc == null) {
            if (state != "connected") fail("Core is not running")
            return
        }
        try {
            val b = Builder()
                .setSession("Neon VPN")
                .setMtu(1500)
                .addAddress(TUN_V4, 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("1.1.1.1")
                .addDnsServer("8.8.8.8")
            var v6 = false
            try {
                b.addAddress(TUN_V6, 126)
                b.addRoute("::", 0)
                v6 = true
            } catch (e: Exception) {
                Log.w(TAG, "IPv6 capture unavailable", e)
            }
            try {
                b.addDisallowedApplication(packageName)
            } catch (e: Exception) {
                Log.e(TAG, "cannot exclude own package", e)
            }
            if (Build.VERSION.SDK_INT >= 29) b.setMetered(false)
            val pfd = b.establish()
            if (pfd == null) {
                fail("VPN permission was revoked")
                return
            }
            tun = pfd
            startTun2socks(pfd, v6)
            state = "connected"
            updateNotification(text("connected", "Connected"))
        } catch (e: Exception) {
            fail("Could not create the VPN interface: ${e.message}")
        }
    }

    private fun startTun2socks(pfd: ParcelFileDescriptor, v6: Boolean) {
        val exe = binary("libtun2socks.so")
        val sock = File(filesDir, "tun2socks.sock")
        sock.delete()
        val cmd = arrayListOf(exe.absolutePath,
            "--netif-ipaddr", TUN_V4_PEER,
            "--netif-netmask", "255.255.255.252",
            "--socks-server-addr", "127.0.0.1:$SOCKS_PORT",
            "--tunmtu", "1500",
            "--sock-path", sock.absolutePath,
            "--loglevel", "warning")
        // UDP (incl. all DNS from the phone):
        //  * --enable-udprelay (shadowsocks-android style) sends SOCKS5-UDP datagrams straight to
        //    UDP 127.0.0.1:10808 without a UDP ASSOCIATE. mihomo's mixed inbound listens for UDP
        //    on that port, so this is what v2.0.0 used and it works with mihomo on the phone.
        //  * sing-box's mixed inbound only relays UDP on the per-association port returned by
        //    UDP ASSOCIATE - with --enable-udprelay every UDP packet (all DNS!) was dropped, which
        //    is why sing-box "connected" but nothing loaded in v2.0.0. For sing-box use the
        //    standard SOCKS5 UDP ASSOCIATE client (--socks5-udp) instead.
        if (coreName == "singbox") cmd.add("--socks5-udp") else cmd.add("--enable-udprelay")
        if (v6) {
            cmd.add("--netif-ip6addr"); cmd.add(TUN_V6_PEER)
        }
        val p = ProcessBuilder(cmd).directory(filesDir).redirectErrorStream(true).start()
        tunProc = p
        savePid("tun.pid", p)
        pump(p, "tun2socks")
        watch(p, "tun2socks")
        // hand the TUN fd over the unix socket tun2socks listens on
        val fd: FileDescriptor = pfd.fileDescriptor
        for (attempt in 0 until 50) {
            try {
                LocalSocket().use { s ->
                    s.connect(LocalSocketAddress(sock.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
                    s.setFileDescriptorsForSend(arrayOf(fd))
                    s.outputStream.write(42)
                    s.outputStream.flush()
                }
                log("tun fd delivered to tun2socks")
                return
            } catch (e: Exception) {
                Thread.sleep(100)
            }
        }
        throw IllegalStateException("tun2socks did not accept the TUN fd")
    }

    // ------------------------------------------------------------------ stop

    private fun fail(msg: String) {
        if (stopping) return
        Log.e(TAG, msg)
        log("error: $msg")
        stopVpn(msg)
    }

    private fun killChildren() {
        tunProc?.destroy(); tunProc = null
        try { tun?.close() } catch (_: Exception) {}
        tun = null
        coreProc?.destroy(); coreProc = null
    }

    private fun stopVpn(err: String) {
        stopping = true // lets a running startCore() loop bail out before we take the lock
        synchronized(this) { stopLocked(err) }
    }

    private fun stopLocked(err: String) {
        stopping = true
        killChildren()
        File(filesDir, "core.pid").delete()
        File(filesDir, "tun.pid").delete()
        error = err
        state = if (err.isEmpty()) "idle" else "error"
        try {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
            else @Suppress("DEPRECATION") stopForeground(true)
        } catch (_: Exception) {}
        stopSelf()
    }

    override fun onRevoke() {
        stopVpn("")
    }

    override fun onDestroy() {
        if (!stopping) stopVpn("")
        super.onDestroy()
    }
}
