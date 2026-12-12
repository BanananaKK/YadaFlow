package com.example.carwithin

import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Handler
import java.net.Inet4Address
import java.net.InetAddress

/** Resolves a configured IPv4, or the gateway of a recognized or explicitly selected Wi-Fi link. */
internal class YadeaWifi(
    private val connectivity: ConnectivityManager,
    private val wifi: WifiManager,
    private val main: Handler,
    private val onChanged: () -> Unit,
) {
    private val links = linkedMapOf<Network, LinkProperties>()
    private var confirmedNetwork: Network? = null
    private var active = false
    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
            main.post {
                if (active) {
                    links[network] = properties
                    onChanged()
                }
            }
        }

        override fun onLost(network: Network) {
            main.post {
                if (active) {
                    links.remove(network)
                    if (confirmedNetwork == network) confirmedNetwork = null
                    onChanged()
                }
            }
        }
    }

    fun start() {
        active = true
        connectivity.registerNetworkCallback(NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build(), callback)
    }

    fun close() {
        active = false
        connectivity.unregisterNetworkCallback(callback)
        links.clear()
        confirmedNetwork = null
    }

    fun confirmCurrentWifi() {
        confirmedNetwork = links.keys.singleOrNull()
    }

    fun clearConfirmation() { confirmedNetwork = null }

    fun hasConfirmedWifi(): Boolean = confirmedNetwork != null

    data class WifiSnapshot(
        val ssid: String?,
        val hasWifi: Boolean,
        val onInstrumentSubnet: Boolean,
        val isInstrumentSsid: Boolean,
    ) {
        val isYadeaCandidate: Boolean get() = onInstrumentSubnet || isInstrumentSsid
    }

    @Suppress("DEPRECATION")
    fun snapshot(): WifiSnapshot {
        val rawSsid = runCatching { wifi.connectionInfo?.ssid?.trim('"') }.getOrNull()
        val ssid = rawSsid?.takeUnless { it.isBlank() || it.equals("<unknown ssid>", ignoreCase = true) }
        val isYadeaSsid = ssid?.equals("YD", ignoreCase = true) == true
        val onSubnet = links.values.any { properties ->
            properties.linkAddresses.any { link ->
                link.address is Inet4Address && sameSubnet(link.address.address, DEFAULT_INSTRUMENT_ADDRESS.address, 24)
            }
        }
        return WifiSnapshot(
            ssid = ssid,
            hasWifi = links.isNotEmpty(),
            onInstrumentSubnet = onSubnet,
            isInstrumentSsid = isYadeaSsid,
        )
    }

    fun localAddresses(): List<Inet4Address> = links.entries
        .sortedByDescending { it.key == connectivity.activeNetwork }
        .map { it.value }
        .flatMap { properties -> properties.linkAddresses }
        .mapNotNull { link -> link.address as? Inet4Address }
        .filterNot { it.isLinkLocalAddress || it.isLoopbackAddress }
        .distinct()

    fun route(address: String): P2pController.Route? {
        if (address.isNotBlank()) {
            val target = parseAddress(address) ?: return null
            return links.entries.firstNotNullOfOrNull { (network, properties) ->
                onLink(network, properties, target)
            }
        }
        val network = confirmedNetwork ?: links.keys.singleOrNull()?.takeIf { isInstrumentWifi() } ?: return null
        val properties = links[network] ?: return null
        val onInstrumentSubnet = properties.linkAddresses.any { link ->
            link.address is Inet4Address && sameSubnet(link.address.address, DEFAULT_INSTRUMENT_ADDRESS.address, 24)
        }
        val instrumentRoute = if (onInstrumentSubnet) onLink(network, properties, DEFAULT_INSTRUMENT_ADDRESS) else null
        if (instrumentRoute != null || !isInstrumentWifi()) return instrumentRoute
        return properties.routes.firstNotNullOfOrNull { route ->
            val gateway = route.gateway as? Inet4Address
            if (route.isDefaultRoute && gateway != null) onLink(network, properties, gateway) else null
        }
    }

    @Suppress("DEPRECATION")
    private fun isInstrumentWifi(): Boolean = runCatching {
        wifi.connectionInfo?.ssid?.trim('"')?.equals("YD", ignoreCase = true) == true
    }.getOrDefault(false)

    private fun onLink(network: Network, properties: LinkProperties, remote: Inet4Address): P2pController.Route? {
        val local = properties.linkAddresses.firstOrNull { link ->
            val ip = link.address
            ip is Inet4Address && ip != remote && sameSubnet(ip.address, remote.address, link.prefixLength)
        }?.address as? Inet4Address ?: return null
        return P2pController.Route(null, properties.interfaceName, local, remote, network)
    }

    companion object {
        private val DEFAULT_INSTRUMENT_ADDRESS = checkNotNull(parseAddress("192.168.7.1"))

        private fun sameSubnet(first: ByteArray, second: ByteArray, prefix: Int): Boolean {
            for (index in first.indices) {
                val bits = (prefix - index * 8).coerceIn(0, 8)
                val mask = (0xff shl (8 - bits)) and 0xff
                if ((first[index].toInt() xor second[index].toInt()) and mask != 0) return false
            }
            return true
        }

        fun parseAddress(text: String): Inet4Address? {
            val parts = text.split('.')
            if (parts.size != 4 || parts.any { it.isEmpty() || it.any { ch -> ch !in '0'..'9' } }) return null
            val bytes = ByteArray(4)
            for ((index, part) in parts.withIndex()) {
                bytes[index] = (part.toIntOrNull()?.takeIf { it in 0..255 } ?: return null).toByte()
            }
            val address = InetAddress.getByAddress(bytes) as Inet4Address
            if (address.isAnyLocalAddress || address.isLoopbackAddress || address.isMulticastAddress) return null
            return address
        }
    }
}
