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
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.random.Random

/**
 * Native Android Bluetooth P2P + Wi-Fi connectivity monitor for Nidaa.
 *
 * Discovery : BLE advertising & scanning filtered on NIDAA_SERVICE_UUID.
 * Transport : insecure RFCOMM sockets, 4-byte length-prefixed frames that
 *             already contain encrypted Nidaa packets (this layer never sees
 *             plaintext).
 *
 * Changes vs. previous version:
 *  1. Stable peer identity: right after the socket opens, both sides exchange
 *     a 4-byte magic + 8-byte random instance id. peerId = that id, NOT the
 *     Bluetooth address (BLE scan addresses are often random and differ from
 *     the classic MAC, which broke de-duplication and multi-peer).
 *  2. Deterministic duplicate resolution: if A->B and B->A connect at the same
 *     time, both sides keep the connection initiated by the lower instance id.
 *  3. Outgoing connects are serialized (one connect() at a time).
 *  4. One write thread per peer, so frames are sent in order (the Dart link
 *     cipher rejects out-of-order frames as replays).
 *  5. Connection failures are logged (tag "NidaaP2P"). REMOVE the Log calls
 *     for production: addresses + timings reveal who is near whom.
 */
class BluetoothP2pManager(private val context: Context) {

    companion object {
        val NIDAA_SERVICE_UUID: UUID = UUID.fromString("6e696461-6131-4000-8000-000000000001")
        private const val TAG = "NidaaP2P"
        private const val SERVICE_NAME = "NidaaP2P"
        private const val MAX_FRAME_BYTES = 65536
        private const val CONNECT_COOLDOWN_MS = 10_000L
        private const val IDENTIFY_TIMEOUT_MS = 8_000L
        private val MAGIC = byteArrayOf(0x4E, 0x44, 0x41, 0x31) // "NDA1"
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

    private var bleAdvertiser: BluetoothLeAdvertiser? = null
    private var bleScanner: BluetoothLeScanner? = null
    private var acceptThread: AcceptThread? = null

    // Random per-process identity, exchanged on every RFCOMM link.
    private val localId: ByteArray = ByteArray(ID_BYTES).also { SecureRandom().nextBytes(it) }
    private val localIdHex: String = localId.toHex()

    private val peerLock = Any()
    private val activePeers = ConcurrentHashMap<String, ConnectedPeer>() // key = peerId (instance id)
    private val connectingAttempts = ConcurrentHashMap<String, Long>()   // key = scan address
    private val addressToPeerId = ConcurrentHashMap<String, String>()    // scan/socket address -> peerId
    private var wifiCallbackRegistered = false

    private val wifiNetworkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            emitState("Wi-Fi connected")
        }

        override fun onLost(network: Network) {
            emitState("Wi-Fi disconnected")
        }

        override fun onCapabilitiesChanged(
            network: Network,
            networkCapabilities: NetworkCapabilities
        ) {
            emitState(
                if (isWifiConnected()) "Wi-Fi connected" else "Offline (Bluetooth P2P)"
            )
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

    fun requiredRuntimePermissions(): Array<String> {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_SCAN)
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
            perms.add(Manifest.permission.BLUETOOTH_ADVERTISE)
        } else {
            perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        }
        return perms.toTypedArray()
    }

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
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            ) {
                return true
            }
        }
        val active = cm.activeNetwork ?: return false
        val activeCaps = cm.getNetworkCapabilities(active)
        return activeCaps != null &&
                activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
    }

    @SuppressLint("MissingPermission")
    fun startP2p() {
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

        emitState("Bluetooth P2P active")
    }

    @SuppressLint("MissingPermission")
    fun stopP2p() {
        if (!isRunning) return
        isRunning = false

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

        emitState("Stopped")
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
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_BALANCED)
            .build()
        scanner.startScan(listOf(filter), settings, scanCallback)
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

            // Already connected to the device behind this address
            val known = addressToPeerId[address]
            if (known != null && activePeers.containsKey(known)) return

            val now = System.currentTimeMillis()
            val last = connectingAttempts[address] ?: 0L
            if (now - last < CONNECT_COOLDOWN_MS) return
            connectingAttempts[address] = now

            try {
                connectExecutor.execute {
                    // Small jitter reduces simultaneous dual-connect collisions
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

    /** Runs on the single connect thread: only one connect() at a time. */
    @SuppressLint("MissingPermission")
    private fun connectToDevice(device: BluetoothDevice) {
        if (!hasRequiredPermissions()) return
        Log.d(TAG, "connect -> ${device.address}")
        var socket: BluetoothSocket? = null
        try {
            socket = device.createInsecureRfcommSocketToServiceRecord(NIDAA_SERVICE_UUID)
            socket.connect()
            Log.d(TAG, "connected OK ${device.address}")
        } catch (e: IOException) {
            Log.w(TAG, "connect FAILED ${device.address}: ${e.message}")
            try {
                socket?.close()
            } catch (_: IOException) {
            }
            return
        }
        val s = socket
        // Identification handshake runs on another thread so the connect
        // thread is free to dial the next device.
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
     * Exchange "NDA1" + 8-byte instance id, then register the peer.
     * Both sides write first, then read: no deadlock (only 12 bytes).
     */
    @SuppressLint("MissingPermission")
    private fun identifyAndRegister(socket: BluetoothSocket, initiatedByMe: Boolean) {
        val address = try {
            socket.remoteDevice.address
        } catch (_: Exception) {
            null
        }
        val watchdog = Runnable {
            Log.w(TAG, "identify timeout with $address")
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }
        mainHandler.postDelayed(watchdog, IDENTIFY_TIMEOUT_MS)

        try {
            val input = DataInputStream(socket.inputStream)
            val output = DataOutputStream(socket.outputStream)

            output.write(MAGIC)
            output.write(localId)
            output.flush()

            val magic = ByteArray(MAGIC.size)
            input.readFully(magic)
            if (!magic.contentEquals(MAGIC)) throw IOException("Bad magic from $address")
            val remoteId = ByteArray(ID_BYTES)
            input.readFully(remoteId)
            mainHandler.removeCallbacks(watchdog)

            val remoteHex = remoteId.toHex()
            if (remoteHex == localIdHex) throw IOException("Connected to self")

            val peerName = try {
                if (hasRequiredPermissions()) socket.remoteDevice.name else null
            } catch (_: SecurityException) {
                null
            } ?: remoteHex.take(6)

            registerPeer(
                peerId = remoteHex,
                peerName = peerName,
                socket = socket,
                input = input,
                output = output,
                initiatedByMe = initiatedByMe,
                address = address
            )
        } catch (e: IOException) {
            mainHandler.removeCallbacks(watchdog)
            Log.w(TAG, "identify FAILED with $address: ${e.message}")
            try {
                socket.close()
            } catch (_: IOException) {
            }
        }
    }

    /**
     * Atomic registration + duplicate resolution.
     * If two links to the same peer exist (A->B and B->A), both devices keep
     * the one initiated by the device with the LOWER instance id.
     */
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
                    // Winner = connection initiated by the lower id.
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
                if (accepted && address != null) {
                    addressToPeerId[address] = peerId
                }
            }
        }

        toClose?.close()
        if (!accepted) {
            Log.d(TAG, "duplicate/ignored link with $peerId (initiatedByMe=$initiatedByMe)")
            return
        }

        Log.d(TAG, "peer READY $peerId via $address initiatedByMe=$initiatedByMe")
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
                    Log.d(TAG, "accepted inbound")
                    // Never block the accept loop with the identify handshake
                    ioExecutor.execute { identifyAndRegister(socket, initiatedByMe = false) }
                } catch (_: RejectedExecutionException) {
                    break
                } catch (e: IOException) {
                    if (!isRunning) break
                    Log.w(TAG, "accept error: ${e.message}")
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

        // One writer thread per peer => frames leave in the exact order Dart
        // produced them (the link cipher rejects out-of-order counters).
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
                    // Peer disconnected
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
                        Log.d(TAG, "peer GONE $peerId")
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
        unregisterWifiMonitor()
        ioExecutor.shutdownNow()
        connectExecutor.shutdownNow()
    }

    private fun ByteArray.toHex(): String =
        joinToString("") { "%02x".format(it) }
}