package com.neonvpn.neonvpn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class EnginesTest {
    private val files = File("/data/files")
    private val lib = "/data/lib"
    private val def = Engines.Options()

    private fun args(e: String, o: Engines.Options = def, quick: Boolean = false) =
        Engines.auxArgs(e, o, files, lib, quick)

    private fun List<String>.valueOf(flag: String): String? = indexOf(flag).let { if (it < 0) null else getOrNull(it + 1) }

    @Test
    fun migratesOldIds() {
        assertEquals(Engines.WARP_H3, Engines.normalize("aether"))
        assertEquals(Engines.TOR_ONLY, Engines.normalize("tor"))
        assertEquals(Engines.MIHOMO, Engines.normalize("no_such_engine"))
        assertEquals(Engines.MIHOMO, Engines.normalize(null))
        assertEquals(Engines.GOOL, Engines.normalize("gool"))
    }

    @Test
    fun mihomoHasNoSecondCore() {
        assertEquals(null, Engines.auxBinary(Engines.MIHOMO))
        assertTrue(args(Engines.MIHOMO).isEmpty())
        assertTrue(Engines.requiredBinaries(Engines.MIHOMO).isEmpty())
    }

    @Test
    fun warpNamesMasqueExplicitly() {
        val a = args(Engines.WARP_H3)
        assertEquals("$lib/libaether.so", a[0])
        assertTrue(a.containsAll(listOf("--masque", "--h3")))
        assertFalse(a.contains("--protocol"))
        assertEquals("127.0.0.1:10818", a.valueOf("--bind"))
        assertEquals(lib, a.valueOf("--native-lib-dir"))
        assertTrue(a.contains("--no-quick-reconnect"))
        assertTrue(args(Engines.WARP_H3, quick = true).contains("--quick-reconnect"))
        val h2 = args(Engines.WARP_H2)
        assertTrue(h2.containsAll(listOf("--masque", "--h2")))
        assertTrue(args(Engines.WIREGUARD).contains("--wg"))
    }

    @Test
    fun psiphonBinaryIsPassedExplicitly() {
        for (e in listOf(Engines.PSIPHON_INSIDE, Engines.PSIPHON_REVERSE, Engines.PSIPHON_ONLY)) {
            val a = args(e)
            assertEquals("$lib/libpsiphon.so", a.valueOf("--psiphon-bin"))
            assertEquals(File(files, "aether/psiphon").path, a.valueOf("--psiphon-dir"))
            assertEquals(listOf("libaether.so", "libpsiphon.so"), Engines.requiredBinaries(e))
        }
        // inside: mihomo uses the psiphon exit
        val inside = args(Engines.PSIPHON_INSIDE)
        assertTrue(inside.contains("--psiphon"))
        assertEquals("127.0.0.1:10818", inside.valueOf("--psiphon-bind"))
        assertEquals("127.0.0.1:10819", inside.valueOf("--bind"))
        // reverse: warp exit via h2
        val rev = args(Engines.PSIPHON_REVERSE)
        assertTrue(rev.containsAll(listOf("--masque", "--h2", "--psiphon-reverse")))
        assertEquals("127.0.0.1:10818", rev.valueOf("--bind"))
        assertEquals("127.0.0.1:10819", rev.valueOf("--psiphon-bind"))
        val only = args(Engines.PSIPHON_ONLY)
        assertTrue(only.contains("--psiphon-only"))
        assertFalse(only.contains("--no-quick-reconnect"))
    }

    @Test
    fun torBridgesUseLyrebird() {
        val a = args(Engines.TOR_ONLY)
        assertTrue(a.contains("--tor-only"))
        assertTrue(a.contains("obfs4=$lib/liblyrebird.so"))
        assertTrue(a.contains("webtunnel=$lib/liblyrebird.so"))
        assertTrue(a.contains("snowflake=$lib/liblyrebird.so"))
        assertFalse(a.contains("--tor-bridges"))
        assertTrue(args(Engines.TOR_ONLY, def.copy(torBridges = "now")).contains("--tor-bridges"))
        assertTrue(args(Engines.TOR_ONLY, def.copy(torBridges = "off")).contains("--no-tor-bridges"))
        val custom = args(Engines.TOR_REVERSE, def.copy(torBridges = "off", torBridgeLine = "webtunnel 192.0.2.1:443 X url=https://e.example/p"))
        assertEquals("webtunnel 192.0.2.1:443 X url=https://e.example/p", custom.valueOf("--tor-bridge"))
        assertFalse(custom.contains("--no-tor-bridges"))
        // tor inside the tunnel needs no bridges
        val inside = args(Engines.TOR_INSIDE)
        assertFalse(inside.contains("--tor-pt"))
        assertEquals("127.0.0.1:10818", inside.valueOf("--tor-bind"))
        assertEquals(listOf("libaether.so"), Engines.requiredBinaries(Engines.TOR_INSIDE))
        assertEquals(listOf("libaether.so", "liblyrebird.so"), Engines.requiredBinaries(Engines.TOR_ONLY))
    }

    @Test
    fun v25Options() {
        val o = Engines.Options(nat64 = "gb", handshakeVia = "de", masqueSni = "www.cloudflare.com, bad sni!, a.example")
        val g = args(Engines.GOOL, o)
        assertEquals("GB", g.valueOf("--nat64"))
        assertEquals("DE", g.valueOf("--handshake-via"))
        assertEquals("www.cloudflare.com,a.example", g.valueOf("--masque-sni"))
        assertEquals("$lib/libpsiphon.so", g.valueOf("--psiphon-bin"))
        assertEquals("off", args(Engines.GOOL, def.copy(nat64 = "OFF")).valueOf("--nat64"))
        assertEquals("auto", args(Engines.GOOL, def.copy(nat64 = "XX")).valueOf("--nat64"))
        // handshake-via is HTTP/3 only
        assertEquals(null, args(Engines.WARP_H2, o).valueOf("--handshake-via"))
        assertEquals(null, args(Engines.WIREGUARD, o).valueOf("--masque-sni"))
        assertEquals(null, args(Engines.WARP_H3).valueOf("--handshake-via"))
        assertEquals(null, args(Engines.WARP_H3).valueOf("--psiphon-bin"))
        assertEquals(null, args(Engines.WARP_H3).valueOf("--nat64"))
    }

    @Test
    fun readyLines() {
        assertTrue(Engines.auxReadyLine(Engines.WARP_H2, "[h2] tunnel validated (end-to-end data confirmed); exposing socks5"))
        assertTrue(Engines.auxReadyLine(Engines.PSIPHON_ONLY, "[+] psiphon is ready; 127.0.0.1:10818 leaves through psiphon"))
        assertFalse(Engines.auxReadyLine(Engines.PSIPHON_INSIDE, "masque tunnel validated"))
        assertTrue(Engines.auxReadyLine(Engines.TOR_INSIDE, "tor is ready"))
        assertFalse(Engines.auxReadyLine(Engines.MIHOMO, "tunnel validated"))
    }
}
