package com.relay.bridge.core.network

import com.relay.bridge.core.util.LogBus
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.SocketException
import java.util.Collections

/**
 * Helpers for resolving the phone's LAN-facing IPv4 address, which the
 * hotspot clients (iPhone) use to reach the embedded server.
 */
object HotspotHelper {

    private const val TAG = "HotspotHelper"
    private const val HOTSPOT_PREFIX = "192.168."

    /**
     * Returns the best local IPv4 address for advertising to hotspot clients:
     * prefers a 192.168.x.x address (classic Android hotspot subnet),
     * falls back to any site-local IPv4 address.
     * Returns null when no usable address exists (hotspot most likely off).
     */
    fun getLocalIpv4(): String? {
        LogBus.d(TAG, "Scanning network interfaces for a usable IPv4 address…")
        val candidates = getAllIpv4()
        if (candidates.isEmpty()) {
            LogBus.e(TAG, "No site-local IPv4 address found — is the WiFi hotspot enabled?")
            return null
        }
        val preferred = candidates.firstOrNull { it.startsWith(HOTSPOT_PREFIX) }
        val chosen = preferred ?: candidates.first()
        if (preferred != null) {
            LogBus.d(TAG, "Selected hotspot-range IPv4: $chosen")
        } else {
            LogBus.d(TAG, "No $HOTSPOT_PREFIX* address found; falling back to site-local IPv4: $chosen")
        }
        return chosen
    }

    /**
     * All site-local IPv4 addresses across usable interfaces (loopback and
     * down interfaces are skipped). Used for diagnostics and UI display.
     */
    fun getAllIpv4(): List<String> {
        val result = mutableListOf<String>()
        val interfaces = activeInterfaces()
        LogBus.d(TAG, "Usable network interfaces: ${interfaces.map { it.name }}")
        for (ni in interfaces) {
            val addresses = ipv4AddressesOf(ni)
            if (addresses.isNotEmpty()) {
                LogBus.d(TAG, "Interface '${ni.name}' (${ni.displayName}) → $addresses")
            }
            result.addAll(addresses)
        }
        LogBus.d(TAG, "Site-local IPv4 addresses: ${if (result.isEmpty()) "none" else result.joinToString()}")
        return result
    }

    private fun activeInterfaces(): List<NetworkInterface> = try {
        val enumeration = NetworkInterface.getNetworkInterfaces()
        if (enumeration == null) {
            LogBus.e(TAG, "NetworkInterface.getNetworkInterfaces() returned null")
            emptyList()
        } else {
            Collections.list(enumeration).filter { ni -> isUsable(ni) }
        }
    } catch (e: SocketException) {
        LogBus.e(TAG, "Failed to enumerate network interfaces: ${e.message}")
        emptyList()
    }

    private fun isUsable(ni: NetworkInterface): Boolean = try {
        !ni.isLoopback && ni.isUp
    } catch (e: SocketException) {
        LogBus.e(TAG, "Cannot inspect interface '${ni.name}': ${e.message}")
        false
    }

    private fun ipv4AddressesOf(ni: NetworkInterface): List<String> = try {
        Collections.list(ni.inetAddresses)
            .filterIsInstance<Inet4Address>()
            .filter { !it.isLoopbackAddress && it.isSiteLocalAddress }
            .mapNotNull { it.hostAddress }
    } catch (e: SocketException) {
        LogBus.e(TAG, "Failed to read addresses of interface '${ni.name}': ${e.message}")
        emptyList()
    }
}