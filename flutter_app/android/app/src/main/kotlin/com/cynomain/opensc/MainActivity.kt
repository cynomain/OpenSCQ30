package com.cynomain.opensc

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.oppzippy.openscq30/bluetooth"
        private const val EVENT_CHANNEL = "com.oppzippy.openscq30/bluetooth_rx"
        private const val REQ_BT_PERMISSIONS = 3001
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null
    @Volatile private var activeSocket: BluetoothSocket? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OpenScSystemBridge.createNotificationChannel(this)
        OpenScSystemBridge.onAmbientAction = { mode ->
            mainHandler.post {
                eventSink?.success(mapOf("type" to "setAmbientMode", "mode" to mode))
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val pending = OpenScSystemBridge.pendingAmbientAction
                    if (pending != null) {
                        OpenScSystemBridge.pendingAmbientAction = null
                        mainHandler.post {
                            events?.success(mapOf("type" to "setAmbientMode", "mode" to pending))
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ensurePermissions" -> handleEnsurePermissions(result)
                    "listBondedDevices" -> handleListBondedDevices(result)
                    "getDeviceUuids" -> {
                        val mac = call.argument<String>("macAddress")
                        handleGetDeviceUuids(mac, result)
                    }
                    "openSocket" -> {
                        val mac = call.argument<String>("macAddress")
                        val uuid = call.argument<String>("uuid")
                        handleOpenSocket(mac, uuid, result)
                    }
                    "writePacket" -> {
                        val data = call.argument<ByteArray>("data")
                        handleWritePacket(data, result)
                    }
                    "closeSocket" -> {
                        closeActiveSocket()
                        result.success(true)
                    }
                    "syncSystemSurfaces" -> {
                        val state = OpenScSurfaceState(
                            connected = call.argument<Boolean>("connected") ?: false,
                            deviceName = call.argument<String>("deviceName") ?: "OpenSC",
                            batteryText = call.argument<String>("batteryText") ?: "",
                            ambientMode = call.argument<String>("ambientMode") ?: "",
                            liveNotification = call.argument<Boolean>("liveNotification") ?: false,
                        )
                        OpenScSystemBridge.syncAllSurfaces(this, state)
                        result.success(true)
                    }
                    "ensureLiveNotificationReady" -> {
                        handleEnsureLiveNotificationReady()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleEnsureLiveNotificationReady() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_BT_PERMISSIONS + 1,
            )
            return
        }
        if (Build.VERSION.SDK_INT >= 36) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
            if (nm != null && !nm.canPostPromotedNotifications()) {
                try {
                    val intent = android.content.Intent(
                        android.provider.Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS,
                    ).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                    startActivity(intent)
                } catch (_: android.content.ActivityNotFoundException) {}
            }
        }
    }

    private fun handleEnsurePermissions(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.success(true)
            return
        }
        val requested = listOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN,
        )
        val needed = requested.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (needed.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(this, needed.toTypedArray(), REQ_BT_PERMISSIONS)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_BT_PERMISSIONS) {
            // Only BLUETOOTH_CONNECT is strictly required for RFCOMM; notifications are optional.
            val btGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.BLUETOOTH_CONNECT,
                ) == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(btGranted)
            pendingPermissionResult = null
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleListBondedDevices(result: MethodChannel.Result) {
        if (!hasBluetoothConnectPermission()) {
            result.error("PERMISSION_DENIED", "BLUETOOTH_CONNECT permission not granted", null)
            return
        }
        val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        if (adapter == null || !adapter.isEnabled) {
            result.success(emptyList<Map<String, String>>())
            return
        }
        val devices = adapter.bondedDevices.map { dev ->
            mapOf(
                "name" to (dev.name ?: dev.address),
                "macAddress" to dev.address,
            )
        }
        result.success(devices)
    }

    @SuppressLint("MissingPermission")
    private fun handleGetDeviceUuids(mac: String?, result: MethodChannel.Result) {
        if (mac == null || !hasBluetoothConnectPermission()) {
            result.success(emptyList<String>())
            return
        }
        val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        val device = adapter?.bondedDevices?.find { it.address.equals(mac, ignoreCase = true) }
        val uuids = device?.uuids?.map { it.uuid.toString() } ?: emptyList()
        result.success(uuids)
    }

    @SuppressLint("MissingPermission")
    private fun handleOpenSocket(mac: String?, uuidStr: String?, result: MethodChannel.Result) {
        if (mac == null || uuidStr == null) {
            result.error("INVALID_ARGS", "macAddress and uuid are required", null)
            return
        }
        if (!hasBluetoothConnectPermission()) {
            result.error("PERMISSION_DENIED", "BLUETOOTH_CONNECT permission not granted", null)
            return
        }

        ioExecutor.execute {
            closeActiveSocket()
            try {
                val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
                    ?: throw IOException("Bluetooth adapter unavailable")
                val device = adapter.bondedDevices.find { it.address.equals(mac, ignoreCase = true) }
                    ?: throw IOException("Device $mac not found in bonded devices")
                val socket = device.createRfcommSocketToServiceRecord(UUID.fromString(uuidStr))
                socket.connect()
                activeSocket = socket

                mainHandler.post { result.success(true) }
                startReadLoop(socket)
            } catch (ex: Exception) {
                closeActiveSocket()
                mainHandler.post {
                    result.error("CONNECT_FAILED", ex.message ?: "RFCOMM connect failed", null)
                }
            }
        }
    }

    private fun startReadLoop(socket: BluetoothSocket) {
        ioExecutor.execute {
            val buffer = ByteArray(1024)
            try {
                val input = socket.inputStream
                while (true) {
                    val count = input.read(buffer)
                    if (count == -1) break
                    if (count > 0) {
                        val packet = buffer.copyOf(count)
                        mainHandler.post {
                            eventSink?.success(mapOf("type" to "data", "bytes" to packet))
                        }
                    }
                }
            } catch (_: IOException) {
                // Socket closed or disconnected
            } finally {
                val wasActive = activeSocket === socket
                if (wasActive) {
                    activeSocket = null
                }
                try {
                    socket.close()
                } catch (_: IOException) {}
                // Only notify Dart if this was still the active socket; prevents
                // a closing old socket from killing a newly reconnected session.
                if (wasActive) {
                    mainHandler.post {
                        eventSink?.success(mapOf("type" to "disconnected"))
                    }
                }
            }
        }
    }

    private fun handleWritePacket(data: ByteArray?, result: MethodChannel.Result) {
        val socket = activeSocket
        if (socket == null || data == null) {
            result.error("NOT_CONNECTED", "RFCOMM socket is not open", null)
            return
        }
        ioExecutor.execute {
            try {
                socket.outputStream.write(data)
                mainHandler.post { result.success(true) }
            } catch (ex: IOException) {
                closeActiveSocket()
                mainHandler.post {
                    eventSink?.success(mapOf("type" to "disconnected"))
                    result.error("WRITE_FAILED", ex.message ?: "Write failed", null)
                }
            }
        }
    }

    private fun closeActiveSocket() {
        val s = activeSocket
        activeSocket = null
        try {
            s?.close()
        } catch (_: IOException) {}
    }

    private fun hasBluetoothConnectPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT,
            ) == PackageManager.PERMISSION_GRANTED

    override fun onDestroy() {
        OpenScSystemBridge.onAmbientAction = null
        closeActiveSocket()
        OpenScSystemBridge.clearStatusNotification(this)
        ioExecutor.shutdownNow()
        super.onDestroy()
    }
}
