package com.example.nidaa_app

import android.annotation.SuppressLint
import android.content.Context
import android.location.LocationManager
import android.net.wifi.SoftApConfiguration
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.MethodChannel

/**
 * "Share the app" over Wi-Fi with no internet and no router: Android's
 * local-only hotspot. The system picks the network name and password; the app
 * shows them as a Wi-Fi QR so the other phone joins by scanning, then serves
 * its own APK to it (the server is in Dart, lib/app/apk_share.dart).
 */
class ApkHotspot(private val context: Context) {

    private val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private var reservation: WifiManager.LocalOnlyHotspotReservation? = null

    /** This app's own installed APK, readable by the app itself. */
    fun apkPath(): String = context.applicationInfo.sourceDir

    @SuppressLint("MissingPermission")
    fun start(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.error("UNSUPPORTED", "Android 8 or newer is needed", null)
            return
        }
        reservation?.let {
            result.success(describe(it))
            return
        }
        // Before Android 13 the system refuses a hotspot while Location is off.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            if (!LocationManagerCompat.isLocationEnabled(lm)) {
                result.error("LOCATION_OFF", "Location must be on to create the network", null)
                return
            }
        }
        var answered = false
        try {
            wifi.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(r: WifiManager.LocalOnlyHotspotReservation) {
                    reservation = r
                    if (!answered) {
                        answered = true
                        result.success(describe(r))
                    }
                }

                override fun onStopped() {
                    reservation = null
                }

                override fun onFailed(reason: Int) {
                    if (answered) return
                    answered = true
                    // 3 = ERROR_INCOMPATIBLE_MODE: the phone's own hotspot is on.
                    val code = if (reason == ERROR_INCOMPATIBLE_MODE) "HOTSPOT_BUSY" else "HOTSPOT_FAILED"
                    result.error(code, "Local-only hotspot failed (reason $reason)", reason)
                }
            }, mainHandler)
        } catch (e: SecurityException) {
            if (!answered) {
                answered = true
                result.error("PERMISSION", e.message, null)
            }
        } catch (e: IllegalStateException) {
            // Already requested by this app and still starting, or Wi-Fi busy.
            if (!answered) {
                answered = true
                result.error("HOTSPOT_FAILED", e.message, null)
            }
        }
    }

    fun stop() {
        try {
            reservation?.close()
        } catch (_: Exception) {
        }
        reservation = null
    }

    /** Network name, password and the Wi-Fi QR security type (WPA, SAE or nopass). */
    private fun describe(r: WifiManager.LocalOnlyHotspotReservation): Map<String, String> {
        var ssid = ""
        var pass = ""
        var type = "WPA"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val c = r.softApConfiguration
            ssid = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                c.wifiSsid?.toString().orEmpty()
            } else {
                @Suppress("DEPRECATION")
                c.ssid.orEmpty()
            }
            pass = c.passphrase.orEmpty()
            type = when (c.securityType) {
                SoftApConfiguration.SECURITY_TYPE_OPEN -> "nopass"
                SoftApConfiguration.SECURITY_TYPE_WPA3_SAE -> "SAE"
                else -> "WPA" // WPA2, or WPA2/WPA3 transition: WPA2 clients join
            }
        } else {
            @Suppress("DEPRECATION")
            val c = r.wifiConfiguration
            @Suppress("DEPRECATION")
            ssid = c?.SSID.orEmpty()
            @Suppress("DEPRECATION")
            pass = c?.preSharedKey.orEmpty()
            if (pass.isEmpty()) type = "nopass"
        }
        return mapOf(
            "ssid" to ssid.removeSurrounding("\""),
            "password" to pass.removeSurrounding("\""),
            "security" to type
        )
    }

    companion object {
        private const val ERROR_INCOMPATIBLE_MODE = 3
    }
}
