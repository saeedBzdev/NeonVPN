package com.neonvpn.neonvpn

/**
 * Per-app split tunneling (v2.0.0). The Dart settings page stores the choice in the native prefs
 * ("neon_native": split_mode = off | include | exclude, split_apps = package names, one per line),
 * so the service applies it even when it is started by the Quick Settings tile or always-on VPN.
 *
 *  - off     : every app goes through the VPN (Neon VPN itself is always excluded, so the cores'
 *              own sockets never loop back into the tunnel)
 *  - include : ONLY the selected apps go through the VPN (addAllowedApplication); our own package is
 *              never added, so it stays outside as well
 *  - exclude : the selected apps bypass the VPN (addDisallowedApplication) + our own package
 *
 * Include mode with no (installed) app selected would route nothing, so it falls back to "off".
 * Pure logic, unit-tested in SplitTunnelTest.
 */
data class SplitPlan(val allowed: List<String>, val disallowed: List<String>)

object SplitTunnel {
    const val OFF = "off"
    const val INCLUDE = "include"
    const val EXCLUDE = "exclude"

    fun parseApps(raw: String?): List<String> =
        (raw ?: "").split('\n', ',', ' ', ';').map { it.trim() }
            .filter { it.isNotEmpty() && isPackageName(it) }.distinct().sorted()

    fun isPackageName(s: String): Boolean = Regex("^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z0-9_]+)+$").matches(s)

    /**
     * [installed] filters out packages that were uninstalled since they were picked (Builder throws
     * for unknown packages); null = don't filter.
     */
    fun plan(mode: String?, apps: List<String>, ownPackage: String, installed: ((String) -> Boolean)? = null): SplitPlan {
        val chosen = apps.filter { it != ownPackage && (installed == null || installed(it)) }.distinct()
        return when (mode) {
            INCLUDE -> if (chosen.isEmpty()) SplitPlan(emptyList(), listOf(ownPackage))
            else SplitPlan(chosen, emptyList())
            EXCLUDE -> SplitPlan(emptyList(), listOf(ownPackage) + chosen)
            else -> SplitPlan(emptyList(), listOf(ownPackage))
        }
    }
}
