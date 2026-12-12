package com.example.nidaa_app

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "nidaa/p2p"
        private const val EVENT_CHANNEL = "nidaa/p2p_events"
        private const val REQ_P2P_PERMISSIONS = 4102
        private const val REQ_ENABLE_BLUETOOTH = 4103
        private const val REQ_SHARE_PERMISSIONS = 4104
        private const val REQ_NOTIFICATIONS = 4105
    }

    private lateinit var p2pManager: BluetoothP2pManager
    private lateinit var apkHotspot: ApkHotspot
    private var pendingShareResult: MethodChannel.Result? = null
    private var notificationsAsked = false
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingEnableResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        p2pManager = BluetoothP2pManager(applicationContext)
        apkHotspot = ApkHotspot(applicationContext)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    p2pManager.attachEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    p2pManager.attachEventSink(null)
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermissions" -> {
                        if (p2pManager.hasRequiredPermissions()) {
                            result.success(true)
                            // Bluetooth was allowed earlier: ask once for the
                            // Ferry Mode notice on its own (optional).
                            val notif = notificationPermission()
                            if (notif.isNotEmpty() && !notificationsAsked) {
                                notificationsAsked = true
                                ActivityCompat.requestPermissions(this, notif, REQ_NOTIFICATIONS)
                            }
                        } else {
                            notificationsAsked = true
                            pendingPermissionResult?.success(false)
                            pendingPermissionResult = result
                            // Notifications ride along (Ferry Mode's notice);
                            // refusing them doesn't block the mesh.
                            ActivityCompat.requestPermissions(
                                this,
                                p2pManager.requiredRuntimePermissions() + notificationPermission(),
                                REQ_P2P_PERMISSIONS
                            )
                        }
                    }
                    "startP2p" -> {
                        val label = call.argument<String>("label")
                        p2pManager.startP2p(label)
                        // Ferry Mode: stays on with the screen off. Started
                        // here because the app is on screen (Android 12+
                        // refuses a start from the background).
                        FerryService.start(this)
                        result.success(null)
                    }
                    "stopP2p" -> {
                        p2pManager.stopP2p()
                        FerryService.stop(this)
                        result.success(null)
                    }
                    "updateFerry" -> {
                        FerryService.update(
                            this,
                            call.argument<String>("title") ?: "نداء يعمل",
                            call.argument<String>("text") ?: ""
                        )
                        result.success(null)
                    }
                    "setLocalLabel" -> {
                        p2pManager.setLocalLabel(call.argument<String>("label"))
                        result.success(null)
                    }
                    "disconnectPeer" -> {
                        val peerId = call.argument<String>("peerId")
                        if (!peerId.isNullOrEmpty()) {
                            p2pManager.disconnectPeer(peerId)
                        }
                        result.success(null)
                    }
                    "sendFrame" -> {
                        val peerId = call.argument<String>("peerId")
                        val data = call.argument<String>("data")
                        if (peerId.isNullOrEmpty() || data.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "peerId and data are required", null)
                        } else {
                            p2pManager.sendFrame(peerId, data)
                            result.success(null)
                        }
                    }
                    "isWifiConnected" -> {
                        result.success(p2pManager.isWifiConnected())
                    }
                    "needsLocation" -> {
                        result.success(p2pManager.needsLocationForBluetooth())
                    }
                    "isBluetoothEnabled" -> {
                        result.success(p2pManager.isBluetoothEnabled())
                    }
                    "requestEnableBluetooth" -> requestEnableBluetooth(result)
                    // "Share the app": temporary Wi-Fi network + this app's APK.
                    "requestSharePermissions" -> requestSharePermissions(result)
                    "apkPath" -> result.success(apkHotspot.apkPath())
                    "startApkHotspot" -> apkHotspot.start(result)
                    "stopApkHotspot" -> {
                        apkHotspot.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun notificationPermission(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            arrayOf(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            emptyArray()
        }

    /** The local-only hotspot needs NEARBY_WIFI_DEVICES (Android 13+) or location. */
    private fun sharePermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun hasSharePermissions(): Boolean = sharePermissions().all {
        ContextCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestSharePermissions(result: MethodChannel.Result) {
        if (hasSharePermissions()) {
            result.success(true)
            return
        }
        pendingShareResult?.success(false)
        pendingShareResult = result
        ActivityCompat.requestPermissions(this, sharePermissions(), REQ_SHARE_PERMISSIONS)
    }

    /**
     * Shows Android's own "Allow Nidaa to turn on Bluetooth?" dialog: one tap,
     * no settings screen. Answers true if Bluetooth ends up on.
     */
    private fun requestEnableBluetooth(result: MethodChannel.Result) {
        if (!p2pManager.hasBluetooth()) {
            result.success(false)
            return
        }
        if (p2pManager.isBluetoothEnabled()) {
            result.success(true)
            return
        }
        pendingEnableResult?.success(false)
        pendingEnableResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(
                Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE),
                REQ_ENABLE_BLUETOOTH
            )
        } catch (_: Exception) {
            // No permission yet (Android 12+ needs BLUETOOTH_CONNECT) or no dialog.
            pendingEnableResult = null
            result.success(false)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_ENABLE_BLUETOOTH) {
            pendingEnableResult?.success(
                resultCode == Activity.RESULT_OK || p2pManager.isBluetoothEnabled()
            )
            pendingEnableResult = null
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_P2P_PERMISSIONS) {
            // Only the Bluetooth permissions decide; notifications are optional.
            pendingPermissionResult?.success(p2pManager.hasRequiredPermissions())
            pendingPermissionResult = null
        } else if (requestCode == REQ_SHARE_PERMISSIONS) {
            pendingShareResult?.success(hasSharePermissions())
            pendingShareResult = null
        }
    }

    override fun onDestroy() {
        if (::p2pManager.isInitialized) {
            p2pManager.release()
        }
        FerryService.stop(this)
        if (::apkHotspot.isInitialized) {
            apkHotspot.stop()
        }
        super.onDestroy()
    }
}
