package com.neonvpn.neonvpn

/**
 * Smart reconnect (v2.0.0): decides what the VPN service does when the phone's real (non-VPN)
 * network changes while the tunnel is up. Pure logic, no Android types, so it is unit-tested
 * (android/app/src/test/.../ReconnectPolicyTest.kt).
 *
 * Network events are debounced by the service (a Wi-Fi -> mobile hand-over fires several callbacks);
 * after the quiet period it calls [decide] with the best physical network now, as a key such as
 * "wifi:101" (transport + network id), or null when there is none.
 *
 *  - first network seen after the tunnel came up        -> NONE (it is the one the cores started on)
 *  - same network as the cores run on                     -> NONE
 *  - no network at all                                    -> WAIT (keep the TUN, so apps don't leak;
 *                                                            reconnect once a network is back)
 *  - another network, or the network is back after a loss -> RECONNECT (restart the cores on it)
 *  - a reconnect less than [minGapMs] ago                 -> LATER (try again after [retryInMs])
 */
class ReconnectPolicy(private val minGapMs: Long = 5_000) {

    enum class Action { NONE, WAIT, RECONNECT, LATER }

    /** Network the cores were (re)started on; null until the first network is seen. */
    var active: String? = null
        private set
    private var seeded = false
    private var lost = false
    private var lastReconnectAt = Long.MIN_VALUE / 2

    /** Reconnects done since the tunnel came up (shown in the log). */
    var count = 0
        private set

    /** Milliseconds until a LATER decision may be retried. */
    var retryInMs = 0L
        private set

    /** The tunnel (re)started from scratch on [network] (may be null when unknown yet). */
    fun reset(network: String?) {
        active = network
        seeded = network != null
        lost = false
        count = 0
        retryInMs = 0
        lastReconnectAt = Long.MIN_VALUE / 2
    }

    fun decide(network: String?, now: Long): Action {
        if (network == null) {
            if (seeded) lost = true
            return Action.WAIT
        }
        if (!seeded) {
            seeded = true
            active = network
            return Action.NONE
        }
        if (network == active && !lost) return Action.NONE
        val since = now - lastReconnectAt
        if (since < minGapMs) {
            retryInMs = minGapMs - since
            return Action.LATER
        }
        return Action.RECONNECT
    }

    /** Called after the cores were restarted on [network]. */
    fun reconnected(network: String, now: Long) {
        active = network
        lost = false
        lastReconnectAt = now
        count++
    }

    companion object {
        /** Transport preference when several physical networks are up (Wi-Fi first, as Android does). */
        fun rank(transport: String): Int = when (transport) {
            "ethernet" -> 0
            "wifi" -> 1
            "cellular" -> 2
            else -> 3
        }

        /** Best of several (key, transport, validated) networks; validated ones win, then [rank]. */
        fun best(nets: List<Triple<String, String, Boolean>>): String? =
            nets.sortedWith(compareBy<Triple<String, String, Boolean>>({ if (it.third) 0 else 1 }, { rank(it.second) }, { it.first }))
                .firstOrNull()?.first
    }
}
