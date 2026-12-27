package com.neonvpn.neonvpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelFileDescriptor
import android.service.quicksettings.TileService
import android.util.Log
import java.io.File
import java.io.FileDescriptor
import java.net.InetSocketAddress
import java.net.Socket
import java.util.ArrayDeque

/**
 * Neon VPN service.
 *
 * Phase 1 (ACTION_START): foreground notification, then the cores are started as child processes
 * (shipped as lib*.so executables in nativeLibraryDir): for the Aether modes (WARP, gool, Psiphon,
 * Tor) the second core first (local SOCKS5 on 127.0.0.1:[Engines.AUX_PORT]), then mihomo with the config Dart
 * generated. Mihomo exposes a mixed SOCKS/HTTP inbound on 127.0.0.1:10808 and a Clash API on
 * 127.0.0.1:19090, which Dart uses to delay-test and pick a server.
 *
 * Phase 2 (ACTION_ESTABLISH): the TUN is created (split tunneling applied, own package always
 * excluded so the cores' sockets never loop back into the tunnel) and handed to tun2socks (badvpn,
 * --sock-path fd passing), which forwards everything to mihomo's inbound.
 *
 * v2.0.0: smart reconnect (the cores are restarted on the new network after a Wi-Fi <-> mobile
 * change or when the network comes back; the TUN stays up so nothing leaks meanwhile), Quick
 * Settings tile (ACTION_AUTOSTART), engines and per-app split tunneling.
 */
class NeonVpnService : VpnService() {

    companion object {
        const val TAG = "NeonVPN"

        // Credential-shaped output from the cores is redacted before logging:
        // UUIDs (VLESS/VMess ids), key=... / password=... / token / private key values.
        private val REDACT_RES = listOf(
            Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"),
            Regex("(?i)(password|passwd|secret|token|api[_-]?secret|private[_-]?key|uuid|id)\\s*[=:\\]]\\s*\\S+"),
        )
        const val ACTION_START = "com.neonvpn.START"
        const val ACTION_AUTOSTART = "com.neonvpn.AUTOSTART"
        const val ACTION_ESTABLISH = "com.neonvpn.ESTABLISH"
        const val ACTION_STOP = "com.neonvpn.STOP"
        const val EXTRA_CORE = "core"
        const val EXTRA_ENGINE = "engine"
        const val EXTRA_TITLE = "title"
        const val EXTRA_NAT64 = "nat64"
        const val EXTRA_HANDSHAKE_VIA = "handshakeVia"
        const val EXTRA_MASQUE_SNI = "masqueSni"
        const val EXTRA_TOR_BRIDGES = "torBridges"
        const val EXTRA_TOR_BRIDGE_LINE = "torBridgeLine"
        const val SOCKS_PORT = 10808

        /** Mixed inbound port of the running session (from ports.json; falls back to [SOCKS_PORT]). */
        @Volatile var socksPort: Int = SOCKS_PORT
            private set
        const val PREFS = "neon_native"
        private const val CHANNEL = "neonvpn_service"
        private const val NOTIF_ID = 7
        private const val TUN_V4 = "26.26.26.1"
        private const val TUN_V4_PEER = "26.26.26.2"
        private const val TUN_V6 = "da26:2626::1"
        private const val TUN_V6_PEER = "da26:2626::2"
        private const val NET_DEBOUNCE_MS = 1500L

        /** idle | starting | core | connected | reconnecting | error */
        @Volatile var state: String = "idle"
            private set
        @Volatile var error: String = ""
        @Volatile var coreName: String = ""
        @Volatile var engine: String = Engines.MIHOMO
        @Volatile var reconnects: Int = 0
        /** OpenVPN engine: id of the server in use (from the engine's "active=" log line). */
        @Volatile var auxActive: String = ""
        /** OpenVPN engine: measured speed (bytes/s) of that server, 0 = not measured yet. */
        @Volatile var auxSpeed: Long = 0
        private val logLines = ArrayDeque<String>()
        @Volatile private var appCtx: Context? = null

        fun setState(s: String) {
            if (state == s) return
            state = s
            // Last state for the boot auto-connect: only a clean disconnect clears it.
            appCtx?.getSharedPreferences(PREFS, MODE_PRIVATE)?.edit()?.let { e ->
                when (s) {
                    "connected" -> e.putBoolean("last_connected", true)
                    "idle", "error" -> e.putBoolean("last_connected", false)
                }
                e.apply()
            }
            // The Quick Settings tile and the home-screen widget follow the connection state.
            appCtx?.let { c ->
                try {
                    TileService.requestListeningState(c, ComponentName(c, NeonTileService::class.java))
                } catch (_: Exception) {
                }
                NeonWidgetProvider.updateAll(c)
            }
        }

        fun log(line: String) {
            synchronized(logLines) {
                logLines.addLast(line)
                while (logLines.size > 80) logLines.removeFirst()
            }
        }

        fun recentLog(): String = synchronized(logLines) { logLines.joinToString("\n") }

        /** Mihomo is always the front core. */
        const val CORE = "mihomo"

        fun configFile(ctx: Context): File = File(ctx.filesDir, "mihomo/config.yaml")

        /** (mixedPort, apiPort) of the last written config, or null when there is none yet. */
        fun readPorts(ctx: Context): Pair<Int, Int>? = try {
            val s = File(configFile(ctx).parentFile, "ports.json").readText()
            val mixed = Regex("\"mixedPort\"\\s*:\\s*(\\d+)").find(s)?.groupValues?.get(1)?.toInt()
            val api = Regex("\"apiPort\"\\s*:\\s*(\\d+)").find(s)?.groupValues?.get(1)?.toInt()
            if (mixed != null && api != null) mixed to api else null
        } catch (_: Exception) {
            null
        }

        /** Applies the ports of the last written config (fail-open: keeps the previous ones). */
        private fun applyPorts(ctx: Context) {
            readPorts(ctx)?.let { socksPort = it.first }
        }

        val active: Boolean get() = state == "starting" || state == "core" || state == "connected" || state == "reconnecting"
    }

    private var coreProc: Process? = null
    private var auxProc: Process? = null
    private var tunProc: Process? = null
    private var tun: ParcelFileDescriptor? = null
    @Volatile private var stopping = false
    @Volatile private var auxReady = false
    private var title = "Neon VPN"

    // network monitoring (smart reconnect)
    private val policy = ReconnectPolicy()
    private var netThread: HandlerThread? = null
    private var netHandler: Handler? = null
    private var netCallback: ConnectivityManager.NetworkCallback? = null
    private val nets = LinkedHashMap<Network, Pair<String, Boolean>>() // network -> (transport, validated)
    private val evaluate = Runnable { evaluateNetwork() }

    override fun onCreate() {
        super.onCreate()
        appCtx = applicationContext
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        appCtx = applicationContext
        when (intent?.action) {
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
                val eng = Engines.normalize(intent.getStringExtra(EXTRA_ENGINE))
                saveOptions(intent)
                goForeground(text("connecting", "Connecting…"))
                Thread({ startCore(eng, autoEstablish = false) }, "neon-start").start()
            }
            else -> {
                // Quick Settings tile (ACTION_AUTOSTART), always-on VPN or a system restart: reuse the
                // last config and engine, let the core's url-test group pick the server, and bring
                // the tunnel up on its own.
                title = text("title", title)
                val eng = lastEngineWithMigration()
                goForeground(text("connecting", "Connecting…"))
                Thread({ startCore(eng, autoEstablish = true) }, "neon-autostart").start()
            }
        }
        return START_NOT_STICKY
    }

    private fun prefs() = getSharedPreferences(PREFS, MODE_PRIVATE)

    private fun text(key: String, def: String): String = prefs().getString("text_$key", null) ?: def

    /** sing-box was removed in v2.3.1+10: its leftover config dir is deleted. */
    private fun lastEngineWithMigration(): String {
        val p = prefs()
        if (p.getString("last_core", null) != CORE) {
            p.edit().putString("last_core", CORE).putBoolean("core_default_v21", true).apply()
        }
        try {
            File(filesDir, "singbox").deleteRecursively()
        } catch (_: Exception) {
        }
        return Engines.normalize(p.getString("engine", Engines.MIHOMO))
    }

    /** Aether options from the app (kept for the Quick Settings tile / always-on restarts). */
    private fun saveOptions(i: Intent) {
        val o = Engines.Options(
            nat64 = i.getStringExtra(EXTRA_NAT64) ?: "auto",
            handshakeVia = i.getStringExtra(EXTRA_HANDSHAKE_VIA) ?: "off",
            masqueSni = i.getStringExtra(EXTRA_MASQUE_SNI) ?: "",
            torBridges = i.getStringExtra(EXTRA_TOR_BRIDGES) ?: "auto",
            torBridgeLine = i.getStringExtra(EXTRA_TOR_BRIDGE_LINE) ?: "",
        ).normalized()
        prefs().edit()
            .putString("aether_nat64", o.nat64)
            .putString("aether_handshake_via", o.handshakeVia)
            .putString("aether_masque_sni", o.masqueSni)
            .putString("aether_tor_bridges", o.torBridges)
            .putString("aether_tor_bridge_line", o.torBridgeLine)
            .apply()
    }

    private fun options(): Engines.Options {
        val p = prefs()
        return Engines.Options(
            nat64 = p.getString("aether_nat64", "auto") ?: "auto",
            handshakeVia = p.getString("aether_handshake_via", "off") ?: "off",
            masqueSni = p.getString("aether_masque_sni", "") ?: "",
            torBridges = p.getString("aether_tor_bridges", "auto") ?: "auto",
            torBridgeLine = p.getString("aether_tor_bridge_line", "") ?: "",
        ).normalized()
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

    // ------------------------------------------------------------------ cores

    private fun binary(name: String): File = File(applicationInfo.nativeLibraryDir, name)

    @Synchronized
    private fun startCore(eng: String, autoEstablish: Boolean) {
        stopping = false
        killChildren(keepTunnel = false)
        killStale()
        setState("starting")
        error = ""
        engine = eng
        reconnects = 0
        auxActive = ""
        auxSpeed = 0
        coreName = if (eng == Engines.MIHOMO) CORE else "$eng+$CORE"
        prefs().edit().putString("last_core", CORE).putString("engine", eng).apply()
        applyPorts(this)
        if (!configFile(this).exists()) {
            fail("No configuration yet - open the app once")
            return
        }
        if (!launchCores(eng, quick = false)) return
        setState("core")
        if (autoEstablish) establish()
    }

    /**
     * Starts the second core (if the engine has one) and mihomo, and waits until mihomo's inbound
     * accepts connections. False when it failed (fail() was called) or the service is stopping.
     */
    private fun launchCores(eng: String, quick: Boolean): Boolean {
        if (Engines.auxBinary(eng) != null) {
            if (!startAux(eng, quick)) return false
        }
        val cfg = configFile(this)
        val exe = binary("libmihomo.so")
        if (!exe.isFile) {
            fail("Core binary missing: ${exe.name}")
            return false
        }
        val workDir = cfg.parentFile!!
        val cmd = listOf(exe.absolutePath, "-d", workDir.absolutePath, "-f", cfg.absolutePath)
        try {
            val pb = ProcessBuilder(cmd).directory(workDir).redirectErrorStream(true)
            pb.environment()["HOME"] = workDir.absolutePath
            pb.environment()["TMPDIR"] = cacheDir.absolutePath
            val p = pb.start()
            coreProc = p
            savePid("core.pid", p)
            pump(p, CORE)
            watch(p, CORE)
        } catch (e: Exception) {
            fail("Could not start $CORE: ${e.message}")
            return false
        }
        val deadline = System.currentTimeMillis() + 15000
        while (System.currentTimeMillis() < deadline && !stopping) {
            val cp = coreProc ?: return false
            if (!cp.isAliveCompat()) {
                fail("$CORE exited: " + recentLog().lines().takeLast(3).joinToString(" | "))
                return false
            }
            if (portOpen(socksPort)) {
                log("$CORE ready on 127.0.0.1:$socksPort")
                return true
            }
            Thread.sleep(150)
        }
        if (!stopping) fail("$CORE did not start in time")
        return false
    }

    private fun startAux(eng: String, quick: Boolean): Boolean {
        for (b in Engines.requiredBinaries(eng)) {
            if (!binary(b).isFile) {
                fail("Core binary missing: $b")
                return false
            }
        }
        val workDir = Engines.auxWorkDir(eng, filesDir).apply { mkdirs() }
        if (Engines.isOpenVpn(eng) && !Engines.openVpnCandidates(filesDir).isFile) {
            fail("No OpenVPN server list yet - open the app once")
            return false
        }
        // OpenVPN: after a network change the server that worked last is tried first.
        val cmd = if (Engines.isOpenVpn(eng) && quick) {
            Engines.openVpnArgs(filesDir, applicationInfo.nativeLibraryDir, auxActive)
        } else {
            Engines.auxArgs(eng, options(), filesDir, applicationInfo.nativeLibraryDir, quick)
        }
        auxReady = false
        try {
            val pb = ProcessBuilder(cmd).directory(workDir).redirectErrorStream(true)
            pb.environment()["HOME"] = workDir.absolutePath
            pb.environment()["TMPDIR"] = cacheDir.absolutePath
            pb.environment()["AETHER_LOG_LEVEL"] = "info"
            val p = pb.start()
            auxProc = p
            savePid("aux.pid", p)
            Thread({
                try {
                    p.inputStream.bufferedReader().forEachLine { line ->
                        if (Engines.auxReadyLine(eng, line)) auxReady = true
                        Engines.openVpnActive(line)?.let { if (it != auxActive) auxSpeed = 0; auxActive = it }
                        Engines.openVpnSpeed(line)?.let { auxSpeed = it }
                        log("$eng: ${stripAnsi(line)}")
                    }
                } catch (_: Exception) {
                }
            }, "neon-log-$eng").start()
            watch(p, eng)
        } catch (e: Exception) {
            fail("Could not start $eng: ${e.message}")
            return false
        }
        val deadline = System.currentTimeMillis() + Engines.auxStartTimeoutMs(eng)
        while (System.currentTimeMillis() < deadline && !stopping) {
            val ap = auxProc ?: return false
            if (!ap.isAliveCompat()) {
                fail("$eng exited: " + recentLog().lines().takeLast(3).joinToString(" | "))
                return false
            }
            if (auxReady && portOpen(Engines.AUX_PORT)) {
                log("$eng ready on 127.0.0.1:${Engines.AUX_PORT}")
                return true
            }
            Thread.sleep(250)
        }
        if (!stopping) fail("$eng did not start in time")
        return false
    }

    private fun stripAnsi(s: String) = s.replace(Regex("\u001B\\[[0-9;]*[A-Za-z]"), "")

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

    /** Redacts credentials from core output before it reaches any log sink. */
    private fun redact(s: String): String {
        var out = s
        for (re in REDACT_RES) out = re.replace(out, "[REDACTED]")
        return out
    }

    private fun pump(p: Process, tag: String) {
        Thread({
            try {
                p.inputStream.bufferedReader().forEachLine { line ->
                    val red = redact(line)
                    log("$tag: $red")
                    Log.w(TAG, "$tag: $red")
                }
            } catch (_: Exception) {
            }
        }, "neon-log-$tag").start()
    }

    private fun watch(p: Process, tag: String) {
        Thread({
            val code = try { p.waitFor() } catch (e: InterruptedException) { -1 }
            log("$tag exited ($code)")
            if (!stopping && (coreProc === p || tunProc === p || auxProc === p)) {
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
        for (name in listOf("core.pid", "tun.pid", "aux.pid")) {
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
            applySplit(b)
            if (Build.VERSION.SDK_INT >= 29) b.setMetered(false)
            val pfd = b.establish()
            if (pfd == null) {
                fail("VPN permission was revoked")
                return
            }
            tun = pfd
            startTun2socks(pfd, v6)
            setState("connected")
            updateNotification(text("connected", "Connected"))
            startNetworkMonitor()
        } catch (e: Exception) {
            fail("Could not create the VPN interface: ${e.message}")
        }
    }

    private fun applySplit(b: Builder) {
        val p = prefs()
        val mode = p.getString("split_mode", SplitTunnel.OFF)
        val apps = SplitTunnel.parseApps(p.getString("split_apps", ""))
        val pm = packageManager
        val plan = SplitTunnel.plan(mode, apps, packageName) { pkg ->
            try {
                pm.getApplicationInfo(pkg, 0); true
            } catch (_: PackageManager.NameNotFoundException) {
                false
            }
        }
        for (pkg in plan.allowed) {
            try { b.addAllowedApplication(pkg) } catch (e: Exception) { Log.w(TAG, "allow $pkg", e) }
        }
        for (pkg in plan.disallowed) {
            try { b.addDisallowedApplication(pkg) } catch (e: Exception) { Log.w(TAG, "disallow $pkg", e) }
        }
        log("split tunneling: ${if (plan.allowed.isNotEmpty()) "only ${plan.allowed.size} app(s)" else "${plan.disallowed.size - 1} app(s) bypass"}")
    }

    private fun startTun2socks(pfd: ParcelFileDescriptor, v6: Boolean) {
        val exe = binary("libtun2socks.so")
        val sock = File(filesDir, "tun2socks.sock")
        sock.delete()
        val cmd = arrayListOf(exe.absolutePath,
            "--netif-ipaddr", TUN_V4_PEER,
            "--netif-netmask", "255.255.255.252",
            "--socks-server-addr", "127.0.0.1:$socksPort",
            "--tunmtu", "1500",
            "--sock-path", sock.absolutePath,
            "--loglevel", "warning")
        // UDP (incl. all DNS from the phone): --enable-udprelay (shadowsocks-android style) sends
        // SOCKS5-UDP datagrams straight to UDP 127.0.0.1:10808 without a UDP ASSOCIATE; mihomo's mixed
        // inbound listens for UDP on that port.
        cmd.add("--enable-udprelay")
        if (v6) {
            cmd.add("--netif-ip6addr"); cmd.add(TUN_V6_PEER)
        }
        val p = ProcessBuilder(cmd).directory(filesDir).redirectErrorStream(true).start()
        tunProc = p
        savePid("tun.pid", p)
        pump(p, "tun2socks")
        watch(p, "tun2socks")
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

    // ------------------------------------------------------------------ smart reconnect

    private fun transportOf(caps: NetworkCapabilities?): String = when {
        caps == null -> "other"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
        else -> "other"
    }

    private fun keyOf(n: Network, transport: String) = "$transport:$n"

    private fun startNetworkMonitor() {
        if (netCallback != null) return
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        val t = HandlerThread("neon-net").also { it.start() }
        val h = Handler(t.looper)
        netThread = t
        netHandler = h
        synchronized(nets) { nets.clear() }
        policy.reset(null)
        val req = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                synchronized(nets) { nets[network] = (nets[network]?.first ?: "other") to (nets[network]?.second ?: false) }
                schedule()
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val v = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                synchronized(nets) { nets[network] = transportOf(caps) to v }
                schedule()
            }

            override fun onLost(network: Network) {
                synchronized(nets) { nets.remove(network) }
                schedule()
            }
        }
        try {
            cm.registerNetworkCallback(req, cb, h)
            netCallback = cb
        } catch (e: Exception) {
            Log.w(TAG, "network callback", e)
            t.quitSafely()
            netThread = null
            netHandler = null
        }
    }

    private fun stopNetworkMonitor() {
        val cb = netCallback
        netCallback = null
        if (cb != null) {
            try { getSystemService(ConnectivityManager::class.java)?.unregisterNetworkCallback(cb) } catch (_: Exception) {}
        }
        netHandler?.removeCallbacksAndMessages(null)
        netThread?.quitSafely()
        netThread = null
        netHandler = null
    }

    private fun schedule(delay: Long = NET_DEBOUNCE_MS) {
        val h = netHandler ?: return
        h.removeCallbacks(evaluate)
        h.postDelayed(evaluate, delay)
    }

    private fun bestNetwork(): Pair<String, Network>? {
        val snap = synchronized(nets) { nets.entries.map { Triple(it.key, it.value.first, it.value.second) } }
        val key = ReconnectPolicy.best(snap.map { Triple(keyOf(it.first, it.second), it.second, it.third) }) ?: return null
        val n = snap.first { keyOf(it.first, it.second) == key }.first
        return key to n
    }

    /** Runs on the network thread after the debounce. */
    private fun evaluateNetwork() {
        if (stopping || (state != "connected" && state != "reconnecting")) return
        val best = bestNetwork()
        when (policy.decide(best?.first, System.currentTimeMillis())) {
            ReconnectPolicy.Action.NONE -> {
                if (best != null) setUnderlying(best.second)
            }
            ReconnectPolicy.Action.WAIT -> {
                log("network lost - waiting for a network (tunnel kept up)")
                updateNotification(text("waitingNetwork", "Waiting for network…"))
            }
            ReconnectPolicy.Action.LATER -> schedule(policy.retryInMs + 100)
            ReconnectPolicy.Action.RECONNECT -> {
                val (key, net) = best!!
                setUnderlying(net)
                reconnect(key)
            }
        }
    }

    private fun setUnderlying(n: Network) {
        try { setUnderlyingNetworks(arrayOf(n)) } catch (_: Exception) {}
    }

    /** Restarts the cores on the new network; the TUN and tun2socks stay up. */
    private fun reconnect(key: String) {
        synchronized(this) {
            if (stopping || state == "idle" || state == "error") return
            log("network changed (${key.substringBefore(':')}) - reconnecting")
            setState("reconnecting")
            updateNotification(text("reconnecting", "Reconnecting…"))
            val old = listOfNotNull(coreProc, auxProc)
            coreProc = null
            auxProc = null
            for (p in old) {
                p.destroy()
                try {
                    if (!p.waitFor(1500, java.util.concurrent.TimeUnit.MILLISECONDS)) p.destroyForcibly()
                } catch (_: InterruptedException) {
                }
            }
            if (!launchCores(engine, quick = true)) return
            policy.reconnected(key, System.currentTimeMillis())
            reconnects = policy.count
            setState("connected")
            updateNotification(text("connected", "Connected"))
            log("reconnected (#${policy.count})")
        }
    }

    // ------------------------------------------------------------------ stop

    private fun fail(msg: String) {
        if (stopping) return
        Log.e(TAG, msg)
        log("error: $msg")
        stopVpn(msg)
    }

    private fun killChildren(keepTunnel: Boolean) {
        if (!keepTunnel) {
            tunProc?.destroy(); tunProc = null
            try { tun?.close() } catch (_: Exception) {}
            tun = null
        }
        coreProc?.destroy(); coreProc = null
        auxProc?.destroy(); auxProc = null
    }

    private fun stopVpn(err: String) {
        stopping = true // lets a running startCore() loop bail out before we take the lock
        stopNetworkMonitor()
        synchronized(this) { stopLocked(err) }
    }

    private fun stopLocked(err: String) {
        stopping = true
        killChildren(keepTunnel = false)
        for (n in listOf("core.pid", "tun.pid", "aux.pid")) File(filesDir, n).delete()
        error = err
        setState(if (err.isEmpty()) "idle" else "error")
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
