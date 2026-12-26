package com.cynomain.opensc

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi

@RequiresApi(Build.VERSION_CODES.N)
class OpenScTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        refreshTile()
    }

    override fun onClick() {
        super.onClick()
        val state = OpenScSystemBridge.loadState(this)
        if (state.connected && OpenScSystemBridge.onAmbientAction != null) {
            OpenScSystemBridge.dispatchAmbientAction(this, "cycle")
        } else {
            if (state.connected) {
                OpenScSystemBridge.pendingAmbientAction = "cycle"
            }
            val launch = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val pi = PendingIntent.getActivity(
                    this,
                    300,
                    launch,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                startActivityAndCollapse(pi)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(launch)
            }
        }
    }

    private fun refreshTile() {
        val tile = qsTile ?: return
        val state = OpenScSystemBridge.loadState(this)
        tile.label = "OpenSC"
        val subtitle = when {
            !state.connected -> "Disconnected"
            state.ambientMode == "anc" -> "ANC"
            state.ambientMode == "normal" -> "Normal"
            state.ambientMode == "transparency" -> "Transparency"
            else -> state.deviceName
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = subtitle
        }
        tile.state = when {
            !state.connected -> Tile.STATE_INACTIVE
            state.ambientMode == "normal" -> Tile.STATE_INACTIVE
            else -> Tile.STATE_ACTIVE
        }
        tile.updateTile()
    }
}
