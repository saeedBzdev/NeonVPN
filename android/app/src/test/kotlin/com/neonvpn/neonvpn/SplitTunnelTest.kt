package com.neonvpn.neonvpn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SplitTunnelTest {
    private val own = "com.neonvpn.neonvpn"

    @Test
    fun offExcludesOnlyOwnPackage() {
        val p = SplitTunnel.plan(SplitTunnel.OFF, listOf("org.example.chat"), own)
        assertEquals(emptyList<String>(), p.allowed)
        assertEquals(listOf(own), p.disallowed)
    }

    @Test
    fun includeAllowsOnlySelected() {
        val p = SplitTunnel.plan(SplitTunnel.INCLUDE, listOf("org.example.chat", own, "org.example.chat"), own)
        assertEquals(listOf("org.example.chat"), p.allowed)
        assertEquals(emptyList<String>(), p.disallowed)
    }

    @Test
    fun includeWithNothingFallsBackToOff() {
        val p = SplitTunnel.plan(SplitTunnel.INCLUDE, emptyList(), own)
        assertEquals(emptyList<String>(), p.allowed)
        assertEquals(listOf(own), p.disallowed)
    }

    @Test
    fun excludeAddsOwnPackage() {
        val p = SplitTunnel.plan(SplitTunnel.EXCLUDE, listOf("org.example.bank"), own)
        assertEquals(listOf(own, "org.example.bank"), p.disallowed)
    }

    @Test
    fun uninstalledAppsAreDropped() {
        val p = SplitTunnel.plan(SplitTunnel.INCLUDE, listOf("org.gone.app", "org.example.map"), own) { it != "org.gone.app" }
        assertEquals(listOf("org.example.map"), p.allowed)
    }

    @Test
    fun parseAppsCleansInput() {
        assertEquals(listOf("a.b", "org.example.x"), SplitTunnel.parseApps("org.example.x\n a.b ,,bad name;a.b"))
        assertTrue(SplitTunnel.isPackageName("org.example.app_2"))
        assertFalse(SplitTunnel.isPackageName("not a package"))
        assertFalse(SplitTunnel.isPackageName("single"))
    }
}
