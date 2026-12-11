package com.example.nidaa_app

import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "nidaa/p2p"
        private const val EVENT_CHANNEL = "nidaa/p2p_events"
        private const val REQ_P2P_PERMISSIONS = 4102
    }

    private lateinit var p2pManager: BluetoothP2pManager
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        p2pManager = BluetoothP2pManager(applicationContext)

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
                        } else {
                            pendingPermissionResult?.success(false)
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                p2pManager.requiredRuntimePermissions(),
                                REQ_P2P_PERMISSIONS
                            )
                        }
                    }
                    "startP2p" -> {
                        val label = call.argument<String>("label")
                        p2pManager.startP2p(label)
                        result.success(null)
                    }
                    "stopP2p" -> {
                        p2pManager.stopP2p()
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
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_P2P_PERMISSIONS) {
            val allGranted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(allGranted || p2pManager.hasRequiredPermissions())
            pendingPermissionResult = null
        }
    }

    override fun onDestroy() {
        if (::p2pManager.isInitialized) {
            p2pManager.release()
        }
        super.onDestroy()
    }
}
