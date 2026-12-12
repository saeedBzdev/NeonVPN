package com.neonvpn.neonvpn

import com.neonvpn.neonvpn.ReconnectPolicy.Action
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ReconnectPolicyTest {
    @Test
    fun firstNetworkSeedsWithoutReconnect() {
        val p = ReconnectPolicy()
        assertEquals(Action.NONE, p.decide("wifi:100", 0))
        assertEquals("wifi:100", p.active)
        assertEquals(Action.NONE, p.decide("wifi:100", 10_000))
    }

    @Test
    fun wifiToMobileReconnects() {
        val p = ReconnectPolicy()
        p.decide("wifi:100", 0)
        assertEquals(Action.RECONNECT, p.decide("cellular:101", 20_000))
        p.reconnected("cellular:101", 20_000)
        assertEquals(1, p.count)
        assertEquals(Action.NONE, p.decide("cellular:101", 30_000))
        assertEquals(Action.RECONNECT, p.decide("wifi:102", 40_000))
    }

    @Test
    fun lostThenRestoredSameNetworkReconnects() {
        val p = ReconnectPolicy()
        p.decide("wifi:100", 0)
        assertEquals(Action.WAIT, p.decide(null, 1_000))
        assertEquals(Action.RECONNECT, p.decide("wifi:100", 30_000))
    }

    @Test
    fun noNetworkBeforeSeedJustWaits() {
        val p = ReconnectPolicy()
        assertEquals(Action.WAIT, p.decide(null, 0))
        assertEquals(Action.NONE, p.decide("wifi:1", 100))
    }

    @Test
    fun rateLimited() {
        val p = ReconnectPolicy(minGapMs = 5_000)
        p.decide("wifi:1", 0)
        p.reconnected("cellular:2", 10_000)
        assertEquals(Action.LATER, p.decide("wifi:3", 12_000))
        assertTrue(p.retryInMs in 1..3_000)
        assertEquals(Action.RECONNECT, p.decide("wifi:3", 15_001))
    }

    @Test
    fun resetForgetsHistory() {
        val p = ReconnectPolicy()
        p.decide("wifi:1", 0)
        p.reconnected("cellular:2", 10_000)
        p.reset("wifi:9")
        assertEquals(0, p.count)
        assertEquals(Action.NONE, p.decide("wifi:9", 11_000))
    }

    @Test
    fun bestPrefersValidatedThenWifi() {
        val nets = listOf(
            Triple("cellular:1", "cellular", true),
            Triple("wifi:2", "wifi", false),
        )
        assertEquals("cellular:1", ReconnectPolicy.best(nets))
        assertEquals("wifi:3", ReconnectPolicy.best(nets + Triple("wifi:3", "wifi", true)))
        assertEquals(null, ReconnectPolicy.best(emptyList()))
    }
}
