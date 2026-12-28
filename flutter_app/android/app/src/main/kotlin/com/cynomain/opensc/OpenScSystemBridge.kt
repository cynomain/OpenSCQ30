package com.cynomain.opensc

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.service.quicksettings.TileService
import androidx.core.content.ContextCompat

data class OpenScSurfaceState(
    val connected: Boolean,
    val deviceName: String,
    val batteryText: String,
    val ambientMode: String, // "anc" | "normal" | "transparency" | ""
    val liveNotification: Boolean,
    val batteryLeft: String = "",
    val batteryRight: String = "",
    val batteryCase: String = "",
    val batterySingle: String = "",
    val eqLabel: String = "",
    val quickPresets: List<String> = emptyList(),
)

object OpenScSystemBridge {
    private const val PREFS = "opensc_surface_state"
    private const val NOTIF_CHANNEL_ID = "opensc_live_status"
    private const val NOTIF_ID = 3030
    // Platform extra constant added in API 36.1; setting by key works on API 36.0+.
    private const val EXTRA_REQUEST_PROMOTED_ONGOING = "android.requestPromotedOngoing"

    const val ACTION_SET_AMBIENT = "com.cynomain.opensc.ACTION_SET_AMBIENT"
    const val ACTION_ACTIVATE_PRESET = "com.cynomain.opensc.ACTION_ACTIVATE_PRESET"
    const val EXTRA_MODE = "mode"
    const val EXTRA_PRESET_NAME = "presetName"

    @Volatile
    var onAmbientAction: ((String) -> Unit)? = null

    @Volatile
    var pendingAmbientAction: String? = null

    @Volatile
    var onPresetAction: ((String) -> Unit)? = null

    @Volatile
    var pendingPresetAction: String? = null

    fun saveState(context: Context, state: OpenScSurfaceState) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("connected", state.connected)
            .putString("deviceName", state.deviceName)
            .putString("batteryText", state.batteryText)
            .putString("ambientMode", state.ambientMode)
            .putBoolean("liveNotification", state.liveNotification)
            .putString("batteryLeft", state.batteryLeft)
            .putString("batteryRight", state.batteryRight)
            .putString("batteryCase", state.batteryCase)
            .putString("batterySingle", state.batterySingle)
            .putString("eqLabel", state.eqLabel)
            .putString("quickPresets", state.quickPresets.joinToString("\n"))
            .apply()
    }

    fun loadState(context: Context): OpenScSurfaceState {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val presetsRaw = p.getString("quickPresets", "") ?: ""
        val presets = if (presetsRaw.isBlank()) emptyList() else presetsRaw.split("\n").filter { it.isNotBlank() }
        return OpenScSurfaceState(
            connected = p.getBoolean("connected", false),
            deviceName = p.getString("deviceName", "OpenSC") ?: "OpenSC",
            batteryText = p.getString("batteryText", "") ?: "",
            ambientMode = p.getString("ambientMode", "") ?: "",
            liveNotification = p.getBoolean("liveNotification", false),
            batteryLeft = p.getString("batteryLeft", "") ?: "",
            batteryRight = p.getString("batteryRight", "") ?: "",
            batteryCase = p.getString("batteryCase", "") ?: "",
            batterySingle = p.getString("batterySingle", "") ?: "",
            eqLabel = p.getString("eqLabel", "") ?: "",
            quickPresets = presets,
        )
    }

    fun syncAllSurfaces(context: Context, state: OpenScSurfaceState) {
        saveState(context, state)
        OpenScWidgetProvider.updateAll(context)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            TileService.requestListeningState(
                context,
                ComponentName(context, OpenScTileService::class.java),
            )
        }
        if (state.connected && state.liveNotification) {
            showLiveNotification(context, state)
        } else {
            clearStatusNotification(context)
        }
    }

    fun dispatchAmbientAction(context: Context, mode: String) {
        val cb = onAmbientAction
        if (cb != null) {
            cb(mode)
            return
        }
        pendingAmbientAction = mode
        launchMainActivity(context)
    }

    fun dispatchPresetAction(context: Context, presetName: String) {
        val cb = onPresetAction
        if (cb != null) {
            cb(presetName)
            return
        }
        pendingPresetAction = presetName
        launchMainActivity(context)
    }

    private fun launchMainActivity(context: Context) {
        val launch = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        try {
            context.startActivity(launch)
        } catch (_: Exception) {
            // Android 12+ may block background activity launches from BroadcastReceivers.
        }
    }

    fun ambientActionPendingIntent(
        context: Context,
        mode: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, OpenScActionReceiver::class.java).apply {
            action = ACTION_SET_AMBIENT
            putExtra(EXTRA_MODE, mode)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    fun presetActionPendingIntent(
        context: Context,
        presetName: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, OpenScActionReceiver::class.java).apply {
            action = ACTION_ACTIVATE_PRESET
            putExtra(EXTRA_PRESET_NAME, presetName)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    fun createNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID,
                "Live Device Status",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Optional Live Notification with battery & ambient mode controls"
            }
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.createNotificationChannel(channel)
        }
    }

    fun showLiveNotification(context: Context, state: OpenScSurfaceState) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        createNotificationChannel(context)
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val modeLabel = when (state.ambientMode) {
            "anc" -> "ANC"
            "normal" -> "Normal"
            "transparency" -> "Transparency"
            else -> ""
        }
        val chipLabel = when (state.ambientMode) {
            "anc" -> "ANC"
            "normal" -> "Normal"
            "transparency" -> "Transp"
            else -> "OpenSC"
        }
        val bodyParts = listOf(state.batteryText, modeLabel).filter { it.isNotBlank() }
        val body = if (bodyParts.isEmpty()) "Connected" else bodyParts.joinToString("  •  ")

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, NOTIF_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setContentTitle(state.deviceName)
            .setContentText(body)
            .setSmallIcon(R.drawable.ic_qs_opensc)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentIntent)
            .addExtras(Bundle().apply { putBoolean(EXTRA_REQUEST_PROMOTED_ONGOING, true) })

        if (Build.VERSION.SDK_INT >= 36) {
            builder.setShortCriticalText(chipLabel)
        }

        val actions = listOf(
            Triple("anc", if (state.ambientMode == "anc") "• ANC" else "ANC", 101),
            Triple("normal", if (state.ambientMode == "normal") "• Normal" else "Normal", 102),
            Triple(
                "transparency",
                if (state.ambientMode == "transparency") "• Transp." else "Transp.",
                103,
            ),
        )
        for ((mode, label, reqCode) in actions) {
            val pi = ambientActionPendingIntent(context, mode, reqCode)
            val action = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                Notification.Action.Builder(
                    Icon.createWithResource(context, R.drawable.ic_qs_opensc),
                    label,
                    pi,
                ).build()
            } else {
                @Suppress("DEPRECATION")
                Notification.Action.Builder(R.drawable.ic_qs_opensc, label, pi).build()
            }
            builder.addAction(action)
        }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        nm?.notify(NOTIF_ID, builder.build())
    }

    fun clearStatusNotification(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        nm?.cancel(NOTIF_ID)
    }
}

class OpenScActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            OpenScSystemBridge.ACTION_SET_AMBIENT -> {
                val mode = intent.getStringExtra(OpenScSystemBridge.EXTRA_MODE) ?: return
                OpenScSystemBridge.dispatchAmbientAction(context, mode)
            }
            OpenScSystemBridge.ACTION_ACTIVATE_PRESET -> {
                val name = intent.getStringExtra(OpenScSystemBridge.EXTRA_PRESET_NAME) ?: return
                OpenScSystemBridge.dispatchPresetAction(context, name)
            }
        }
    }
}
