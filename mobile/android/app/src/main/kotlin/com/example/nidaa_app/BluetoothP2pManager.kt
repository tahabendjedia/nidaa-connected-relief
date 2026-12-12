package com.example.nidaa_app

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.PowerManager
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.random.Random

/**
 * Native Android Bluetooth P2P transport for Nidaa (secondary fallback option
 * alongside flutter_p2p_connection Wi-Fi Direct).
 *
 * Discovery : BLE advertising & scanning filtered on NIDAA_SERVICE_UUID.
 * Transport : Insecure RFCOMM sockets with 4-byte length-prefixed UTF-8 JSON frames.
 */
class BluetoothP2pManager(private val context: Context) {

    companion object {
        val NIDAA_SERVICE_UUID: UUID = UUID.fromString("6e696461-6131-4000-8000-000000000001")
        private const val TAG = "NidaaBT"
        private const val SERVICE_NAME = "NidaaP2P"
        private const val MAX_FRAME_BYTES = 65536
        private const val MAX_LABEL_BYTES = 32
        private const val CONNECT_COOLDOWN_MS = 10_000L
        private const val IDENTIFY_TIMEOUT_MS = 8_000L

        // Android quietly downgrades a BLE scan that runs for 30 min, so it
        // stops finding phones. Restart it well before that.
        private const val SCAN_RESTART_MS = 10 * 60_000L
        private val MAGIC = byteArrayOf(0x4E, 0x44, 0x41, 0x32) // "NDA2"
        private const val ID_BYTES = 8
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()
    private val connectExecutor = Executors.newSingleThreadExecutor()

    private val bluetoothManager: BluetoothManager? =
        context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val bluetoothAdapter: BluetoothAdapter? = bluetoothManager?.adapter
    private val connectivityManager: ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var isRunning = false

    // What the app asked for. Survives Bluetooth being switched off, so the
    // mesh comes back by itself when it is switched on again.
    @Volatile
    private var wantRunning = false

    @Volatile
    private var localLabel: String = "NIDAA"

    private var bleAdvertiser: BluetoothLeAdvertiser? = null
    private var bleScanner: BluetoothLeScanner? = null
    private var acceptThread: AcceptThread? = null

    private val localId: ByteArray = ByteArray(ID_BYTES).also { SecureRandom().nextBytes(it) }
    private val localIdHex: String = localId.toHex()

    private val peerLock = Any()
    private val activePeers = ConcurrentHashMap<String, ConnectedPeer>()
    private val connectingAttempts = ConcurrentHashMap<String, Long>()
    private val addressToPeerId = ConcurrentHashMap<String, String>()
    private var wifiCallbackRegistered = false
    private var stateReceiverRegistered = false

    // Ferry Mode power rule: balanced scanning on the charger or while the
    // screen is on (someone is using the phone, find neighbours fast);
    // low-power scanning on battery with the screen off (in a pocket).
    @Volatile
    private var activeScanMode = ScanSettings.SCAN_MODE_BALANCED

    private val scanModeCheck = Runnable { refreshScanMode() }

    private val scanRestart = object : Runnable {
        @SuppressLint("MissingPermission")
        override fun run() {
            if (!isRunning) return
            val adapter = bluetoothAdapter
            if (adapter != null && adapter.isEnabled && hasRequiredPermissions()) {
                try {
                    bleScanner?.stopScan(scanCallback)
                } catch (_: Exception) {
                }
                // Forget old dial attempts: addresses rotate, the map only grows.
                connectingAttempts.clear()
                startBleScanning(adapter)
            }
            mainHandler.postDelayed(this, SCAN_RESTART_MS)
        }
    }

    private val bluetoothStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_POWER_CONNECTED, Intent.ACTION_POWER_DISCONNECTED,
                Intent.ACTION_SCREEN_ON, Intent.ACTION_SCREEN_OFF -> {
                    // Settle first: Android blocks apps that restart scans
                    // more than 5 times in 30 s.
                    mainHandler.removeCallbacks(scanModeCheck)
                    mainHandler.postDelayed(scanModeCheck, 3_000L)
                    return
                }
                BluetoothAdapter.ACTION_STATE_CHANGED -> Unit
                else -> return
            }
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)) {
                BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> {
                    if (isRunning) stopInternal("Bluetooth disabled")
                    else emitState("Bluetooth disabled")
                }
                BluetoothAdapter.STATE_ON -> {
                    if (wantRunning && !isRunning) startInternal()
                }
            }
        }
    }

    init {
        registerBluetoothStateReceiver()
    }

    private val wifiNetworkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            emitState(if (isRunning) "Bluetooth P2P active" else "Idle")
        }

        override fun onLost(network: Network) {
            emitState(if (isRunning) "Bluetooth P2P active" else "Idle")
        }
    }

    fun attachEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            registerWifiMonitor()
            emitState(if (isRunning) "Bluetooth P2P active" else "Idle")
        } else {
            unregisterWifiMonitor()
        }
    }

    fun setLocalLabel(label: String?) {
        val clean = label?.trim().orEmpty()
        localLabel = if (clean.isEmpty()) "NIDAA" else clean.take(MAX_LABEL_BYTES)
    }

    /**
     * Android 12+: the three "nearby devices" permissions only. BLUETOOTH_SCAN is
     * declared neverForLocation, so the mesh needs neither the location
     * permission nor the Location switch.
     * Android 11 and older: BLE scanning needs ACCESS_FINE_LOCATION (and the
     * Location switch on, see [needsLocationForBluetooth]).
     */
    fun requiredRuntimePermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_ADVERTISE
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    /** True where BLE scanning only works with the Location switch on. */
    fun needsLocationForBluetooth(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.S

    fun isBluetoothEnabled(): Boolean = bluetoothAdapter?.isEnabled == true

    fun hasBluetooth(): Boolean = bluetoothAdapter != null

    fun hasRequiredPermissions(): Boolean {
        return requiredRuntimePermissions().all { perm ->
            ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        }
    }

    fun isWifiConnected(): Boolean {
        val cm = connectivityManager ?: return false
        val networks = cm.allNetworks
        for (net in networks) {
            val caps = cm.getNetworkCapabilities(net) ?: continue
            if ((caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            ) {
                return true
            }
        }
        return false
    }

    fun startP2p(label: String? = null) {
        if (label != null) setLocalLabel(label)
        wantRunning = true
        startInternal()
    }

    fun stopP2p() {
        wantRunning = false
        stopInternal("Bluetooth stopped")
    }

    @SuppressLint("MissingPermission")
    private fun startInternal() {
        if (isRunning) return
        if (!hasRequiredPermissions()) {
            emitError("Missing Bluetooth or Location runtime permissions")
            return
        }
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            emitError("Bluetooth adapter is unavailable or disabled")
            return
        }

        isRunning = true
        registerWifiMonitor()

        acceptThread = AcceptThread(adapter).also { it.start() }
        startBleAdvertising(adapter)
        startBleScanning(adapter)
        mainHandler.removeCallbacks(scanRestart)
        mainHandler.postDelayed(scanRestart, SCAN_RESTART_MS)

        emitState("Bluetooth P2P active ($localLabel)")
    }

    @SuppressLint("MissingPermission")
    private fun stopInternal(message: String) {
        if (!isRunning) return
        isRunning = false
        mainHandler.removeCallbacks(scanRestart)
        mainHandler.removeCallbacks(scanModeCheck)

        try {
            bleAdvertiser?.stopAdvertising(advertiseCallback)
        } catch (_: Exception) {
        }
        try {
            if (hasRequiredPermissions()) {
                bleScanner?.stopScan(scanCallback)
            }
        } catch (_: Exception) {
        }
        bleAdvertiser = null
        bleScanner = null

        acceptThread?.cancel()
        acceptThread = null

        val peers: List<ConnectedPeer>
        synchronized(peerLock) {
            peers = activePeers.values.toList()
            activePeers.clear()
            addressToPeerId.clear()
        }
        peers.forEach { it.close() }
        connectingAttempts.clear()

        emitState(message)
    }

    fun disconnectPeer(peerId: String) {
        val removed: ConnectedPeer?
        synchronized(peerLock) {
            removed = activePeers.remove(peerId)
            if (removed != null) {
                addressToPeerId.values.removeAll { it == peerId }
            }
        }
        removed?.close()
    }

    fun sendFrame(peerId: String, base64Data: String) {
        val peer = activePeers[peerId] ?: return
        val bytes = Base64.decode(base64Data, Base64.NO_WRAP)
        peer.enqueueWrite(bytes)
    }

    @SuppressLint("MissingPermission")
    private fun startBleAdvertising(adapter: BluetoothAdapter) {
        val advertiser = adapter.bluetoothLeAdvertiser
        if (advertiser == null) {
            emitError("BLE advertising not supported on this device")
            return
        }
        bleAdvertiser = advertiser
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
            .setConnectable(true)
            .setTimeout(0)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .build()

        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(NIDAA_SERVICE_UUID))
            .build()

        advertiser.startAdvertising(settings, data, advertiseCallback)
    }

    @SuppressLint("MissingPermission")
    private fun startBleScanning(adapter: BluetoothAdapter) {
        val scanner = adapter.bluetoothLeScanner
        if (scanner == null) {
            emitError("BLE scanner unavailable")
            return
        }
        bleScanner = scanner
        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(NIDAA_SERVICE_UUID))
            .build()
        val mode = wantedScanMode()
        val settings = ScanSettings.Builder()
            .setScanMode(mode)
            .build()
        scanner.startScan(listOf(filter), settings, scanCallback)
        activeScanMode = mode
    }

    private fun wantedScanMode(): Int {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val screenOn = pm?.isInteractive ?: true
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val charging = (battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        return if (charging || screenOn) ScanSettings.SCAN_MODE_BALANCED else ScanSettings.SCAN_MODE_LOW_POWER
    }

    /** Restarts the scan only if the charger or screen changed the mode. */
    @SuppressLint("MissingPermission")
    private fun refreshScanMode() {
        if (!isRunning || wantedScanMode() == activeScanMode) return
        val adapter = bluetoothAdapter ?: return
        if (!adapter.isEnabled || !hasRequiredPermissions()) return
        try {
            bleScanner?.stopScan(scanCallback)
        } catch (_: Exception) {
        }
        startBleScanning(adapter)
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartFailure(errorCode: Int) {
            Log.w(TAG, "BLE advertise failed code=$errorCode")
            emitError("BLE advertise failed (code $errorCode)")
        }
    }

    private val scanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            if (!isRunning || !hasRequiredPermissions()) return
            val device = result.device ?: return
            val address = device.address ?: return

            val known = addressToPeerId[address]
            if (known != null && activePeers.containsKey(known)) return

            val now = System.currentTimeMillis()
            val last = connectingAttempts[address] ?: 0L
            if (now - last < CONNECT_COOLDOWN_MS) return
            connectingAttempts[address] = now

            try {
                connectExecutor.execute {
                    try {
                        Thread.sleep(Random.nextLong(50, 350))
                    } catch (_: InterruptedException) {
                        return@execute
                    }
                    if (!isRunning) return@execute
                    val knownNow = addressToPeerId[address]
                    if (knownNow != null && activePeers.containsKey(knownNow)) return@execute
                    connectToDevice(device)
                }
            } catch (_: RejectedExecutionException) {
            }
        }

        override fun onScanFailed(errorCode: Int) {
            Log.w(TAG, "BLE scan failed code=$errorCode")
            emitError("BLE scan failed (code $errorCode)")
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectToDevice(device: BluetoothDevice) {
        if (!hasRequiredPermissions()) return
        var socket: BluetoothSocket? = null
        try {
            socket = device.createInsecureRfcommSocketToServiceRecord(NIDAA_SERVICE_UUID)
            socket.connect()
        } catch (e: IOException) {
            try {
                socket?.close()
            } catch (_: IOException) {
            }
            // Field diagnosis: if links to unpaired phones fail here while
            // paired ones work, the BLE address is a random one that RFCOMM
            // can't reach (move the link to L2CAP).
            val bonded = device.bondState == BluetoothDevice.BOND_BONDED
            val msg = "link to ${device.address} failed (" +
                (if (bonded) "paired" else "not paired") + "): ${e.message}"
            Log.w(TAG, msg)
            emitLog(msg)
            return
        }
        emitLog("link to ${device.address} opened")
        val s = socket
        try {
            ioExecutor.execute { identifyAndRegister(s, initiatedByMe = true) }
        } catch (_: RejectedExecutionException) {
            try {
                s.close()
            } catch (_: IOException) {
            }
        }
    }

    /**
     * Exchanges "NDA2" + 8-byte instance id + 1-byte labelLen + UTF-8 role label.
     * Passing the role label (e.g. NIDAA_A / NIDAA_B / NIDAA_C) lets DemoRole
     * filter peers deterministically over Bluetooth too.
     */
    @SuppressLint("MissingPermission")
    private fun identifyAndRegister(socket: BluetoothSocket, initiatedByMe: Boolean) {
        val address = try {
            socket.remoteDevice.address
        } catch (_: Exception) {
            null
        }
        val watchdog = Runnable {
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }
        mainHandler.postDelayed(watchdog, IDENTIFY_TIMEOUT_MS)

        try {
            val input = DataInputStream(socket.inputStream)
            val output = DataOutputStream(socket.outputStream)

            val labelBytes = localLabel.toByteArray(StandardCharsets.UTF_8)
                .let { if (it.size > MAX_LABEL_BYTES) it.copyOf(MAX_LABEL_BYTES) else it }

            output.write(MAGIC)
            output.write(localId)
            output.writeByte(labelBytes.size)
            output.write(labelBytes)
            output.flush()

            val magic = ByteArray(MAGIC.size)
            input.readFully(magic)
            if (!magic.contentEquals(MAGIC)) throw IOException("Bad magic")
            val remoteId = ByteArray(ID_BYTES)
            input.readFully(remoteId)
            val remoteLabelLen = input.readUnsignedByte()
            if (remoteLabelLen > MAX_LABEL_BYTES) throw IOException("Invalid label length")
            val remoteLabelBytes = ByteArray(remoteLabelLen)
            if (remoteLabelLen > 0) {
                input.readFully(remoteLabelBytes)
            }
            mainHandler.removeCallbacks(watchdog)

            val remoteHex = remoteId.toHex()
            if (remoteHex == localIdHex) throw IOException("Connected to self")

            val remoteLabel = String(remoteLabelBytes, StandardCharsets.UTF_8).trim()
            val peerName = if (remoteLabel.isNotEmpty()) {
                remoteLabel
            } else {
                try {
                    if (hasRequiredPermissions()) socket.remoteDevice.name else null
                } catch (_: SecurityException) {
                    null
                } ?: remoteHex.take(6)
            }

            registerPeer(
                peerId = remoteHex,
                peerName = peerName,
                socket = socket,
                input = input,
                output = output,
                initiatedByMe = initiatedByMe,
                address = address
            )
        } catch (_: IOException) {
            mainHandler.removeCallbacks(watchdog)
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }
    }

    private fun registerPeer(
        peerId: String,
        peerName: String,
        socket: BluetoothSocket,
        input: DataInputStream,
        output: DataOutputStream,
        initiatedByMe: Boolean,
        address: String?
    ) {
        val newPeer = ConnectedPeer(peerId, socket, input, output, initiatedByMe)
        var toClose: ConnectedPeer? = null
        var accepted = false

        synchronized(peerLock) {
            if (!isRunning) {
                toClose = newPeer
            } else {
                val existing = activePeers[peerId]
                if (existing == null) {
                    activePeers[peerId] = newPeer
                    accepted = true
                } else {
                    val iAmLower = localIdHex < peerId
                    val newIsWinner = (newPeer.initiatedByMe == iAmLower)
                    val existingIsWinner = (existing.initiatedByMe == iAmLower)
                    if (newIsWinner && !existingIsWinner) {
                        activePeers[peerId] = newPeer
                        toClose = existing
                        accepted = true
                    } else {
                        toClose = newPeer
                    }
                }
                // Also on a duplicate: this address belongs to a phone already
                // linked, so the scan must stop dialling it every 10 s.
                if (address != null && activePeers.containsKey(peerId)) {
                    addressToPeerId[address] = peerId
                }
            }
        }

        toClose?.close()
        if (!accepted) return

        emitEvent(
            mapOf(
                "type" to "peer_connected",
                "peerId" to peerId,
                "peerName" to peerName
            )
        )
        newPeer.startReading()
    }

    private inner class AcceptThread(adapter: BluetoothAdapter) : Thread("NidaaAccept") {
        @SuppressLint("MissingPermission")
        private val serverSocket: BluetoothServerSocket? = try {
            adapter.listenUsingInsecureRfcommWithServiceRecord(SERVICE_NAME, NIDAA_SERVICE_UUID)
        } catch (e: IOException) {
            emitError("RFCOMM server listen failed: ${e.message}")
            null
        }

        override fun run() {
            val ss = serverSocket ?: return
            while (isRunning) {
                try {
                    val socket = ss.accept()
                    ioExecutor.execute { identifyAndRegister(socket, initiatedByMe = false) }
                } catch (_: RejectedExecutionException) {
                    break
                } catch (_: IOException) {
                    if (!isRunning) break
                    try {
                        sleep(300)
                    } catch (_: InterruptedException) {
                        break
                    }
                }
            }
        }

        fun cancel() {
            try {
                serverSocket?.close()
            } catch (_: IOException) {
            }
        }
    }

    private inner class ConnectedPeer(
        val peerId: String,
        private val socket: BluetoothSocket,
        private val input: DataInputStream,
        private val output: DataOutputStream,
        val initiatedByMe: Boolean
    ) {
        @Volatile
        private var closed = false
        private val writer: ExecutorService = Executors.newSingleThreadExecutor()

        fun startReading() {
            ioExecutor.execute {
                try {
                    while (!closed && isRunning) {
                        val length = input.readInt()
                        if (length <= 0 || length > MAX_FRAME_BYTES) {
                            throw IOException("Invalid frame length: $length")
                        }
                        val buffer = ByteArray(length)
                        input.readFully(buffer)
                        val b64 = Base64.encodeToString(buffer, Base64.NO_WRAP)
                        emitEvent(
                            mapOf(
                                "type" to "frame",
                                "peerId" to peerId,
                                "data" to b64
                            )
                        )
                    }
                } catch (_: IOException) {
                } finally {
                    close()
                    val removed: Boolean
                    synchronized(peerLock) {
                        removed = activePeers.remove(peerId, this)
                        if (removed) {
                            addressToPeerId.values.removeAll { it == peerId }
                        }
                    }
                    if (removed) {
                        emitEvent(
                            mapOf(
                                "type" to "peer_disconnected",
                                "peerId" to peerId
                            )
                        )
                    }
                }
            }
        }

        fun enqueueWrite(bytes: ByteArray) {
            if (closed) return
            try {
                writer.execute { writeFrame(bytes) }
            } catch (_: RejectedExecutionException) {
            }
        }

        private fun writeFrame(bytes: ByteArray) {
            if (closed || bytes.isEmpty() || bytes.size > MAX_FRAME_BYTES) return
            try {
                output.writeInt(bytes.size)
                output.write(bytes)
                output.flush()
            } catch (_: IOException) {
                close()
            }
        }

        fun close() {
            if (closed) return
            closed = true
            writer.shutdown()
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }
    }

    private fun registerBluetoothStateReceiver() {
        if (stateReceiverRegistered) return
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED).apply {
            addAction(Intent.ACTION_POWER_CONNECTED)
            addAction(Intent.ACTION_POWER_DISCONNECTED)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(bluetoothStateReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                context.registerReceiver(bluetoothStateReceiver, filter)
            }
            stateReceiverRegistered = true
        } catch (_: Exception) {
        }
    }

    private fun unregisterBluetoothStateReceiver() {
        if (!stateReceiverRegistered) return
        try {
            context.unregisterReceiver(bluetoothStateReceiver)
        } catch (_: Exception) {
        }
        stateReceiverRegistered = false
    }

    private fun registerWifiMonitor() {
        if (wifiCallbackRegistered) return
        val cm = connectivityManager ?: return
        try {
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .build()
            cm.registerNetworkCallback(request, wifiNetworkCallback)
            wifiCallbackRegistered = true
        } catch (_: Exception) {
        }
    }

    private fun unregisterWifiMonitor() {
        if (!wifiCallbackRegistered) return
        val cm = connectivityManager ?: return
        try {
            cm.unregisterNetworkCallback(wifiNetworkCallback)
        } catch (_: Exception) {
        }
        wifiCallbackRegistered = false
    }

    private fun emitState(message: String) {
        emitEvent(
            mapOf(
                "type" to "state",
                "isRunning" to isRunning,
                "isWifiConnected" to isWifiConnected(),
                "message" to message
            )
        )
    }

    /** A diagnostic line for the app's mesh log; changes no state. */
    private fun emitLog(message: String) {
        emitEvent(
            mapOf(
                "type" to "log",
                "message" to message
            )
        )
    }

    private fun emitError(message: String) {
        emitEvent(
            mapOf(
                "type" to "error",
                "message" to message
            )
        )
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    fun release() {
        stopP2p()
        unregisterBluetoothStateReceiver()
        unregisterWifiMonitor()
        ioExecutor.shutdownNow()
        connectExecutor.shutdownNow()
    }

    private fun ByteArray.toHex(): String =
        joinToString("") { "%02x".format(it) }
}
