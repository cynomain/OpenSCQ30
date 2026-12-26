package com.cynomain.opensc

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.widget.RemoteViews

class OpenScWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val state = OpenScSystemBridge.loadState(context)
        for (id in appWidgetIds) {
            val opts = appWidgetManager.getAppWidgetOptions(id)
            appWidgetManager.updateAppWidget(id, buildResponsiveViews(context, state, opts))
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val state = OpenScSystemBridge.loadState(context)
        appWidgetManager.updateAppWidget(
            appWidgetId,
            buildResponsiveViews(context, state, newOptions),
        )
    }

    companion object {
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(
                ComponentName(context, OpenScWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val state = OpenScSystemBridge.loadState(context)
            for (id in ids) {
                val opts = mgr.getAppWidgetOptions(id)
                mgr.updateAppWidget(id, buildResponsiveViews(context, state, opts))
            }
        }

        private fun buildResponsiveViews(
            context: Context,
            state: OpenScSurfaceState,
            options: Bundle,
        ): RemoteViews {
            val v1x1 = build1x1Views(context, state)
            val vMed = buildMediumViews(context, state)
            val vFull = buildFullViews(context, state)

            // Android 12+ supports native responsive size mapping for flicker-free resizing.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                return RemoteViews(
                    mapOf(
                        SizeF(40f, 40f) to v1x1,
                        SizeF(120f, 40f) to vMed,
                        SizeF(240f, 95f) to vFull,
                    ),
                )
            }

            val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
            val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
            return when {
                minW < 120 -> v1x1
                minW < 240 || minH < 95 -> vMed
                else -> vFull
            }
        }

        private fun openAppPendingIntent(context: Context): PendingIntent {
            val launch = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            return PendingIntent.getActivity(
                context,
                100,
                launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        private fun modeShortLabel(state: OpenScSurfaceState): String = when {
            !state.connected -> "Off"
            state.ambientMode == "anc" -> "ANC"
            state.ambientMode == "normal" -> "Normal"
            state.ambientMode == "transparency" -> "Transp."
            else -> "On"
        }

        private fun activeTextColor(): Int =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 0xFF1A1C24.toInt()
            else 0xFFFFFFFF.toInt()

        private fun inactiveTextColor(): Int = 0xFFE6E9F5.toInt()

        private fun build1x1Views(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_1x1)
            val highlighted = state.connected && state.ambientMode != "normal"
            val fg = if (highlighted) activeTextColor() else inactiveTextColor()

            views.setInt(
                R.id.widget_1x1_root,
                "setBackgroundResource",
                if (highlighted) R.drawable.widget_btn_active else R.drawable.widget_bg,
            )
            views.setTextViewText(R.id.widget_1x1_label, modeShortLabel(state))
            views.setTextColor(R.id.widget_1x1_label, fg)
            views.setInt(R.id.widget_1x1_icon, "setColorFilter", fg)
            views.setOnClickPendingIntent(
                R.id.widget_1x1_root,
                if (state.connected) {
                    OpenScSystemBridge.ambientActionPendingIntent(context, "cycle", 204)
                } else {
                    openAppPendingIntent(context)
                },
            )
            return views
        }

        private fun buildMediumViews(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_medium)
            val openAppPi = openAppPendingIntent(context)
            views.setTextViewText(
                R.id.widget_title,
                if (state.connected) state.deviceName else "OpenSC",
            )
            views.setTextViewText(
                R.id.widget_subtitle,
                when {
                    !state.connected -> "Tap to connect"
                    state.batteryText.isNotBlank() -> state.batteryText
                    else -> "Connected"
                },
            )
            views.setOnClickPendingIntent(R.id.widget_header, openAppPi)

            val highlighted = state.connected && state.ambientMode != "normal"
            views.setInt(
                R.id.btn_cycle,
                "setBackgroundResource",
                if (highlighted) R.drawable.widget_btn_active else R.drawable.widget_btn_inactive,
            )
            views.setTextViewText(R.id.btn_cycle, modeShortLabel(state))
            views.setTextColor(
                R.id.btn_cycle,
                if (highlighted) activeTextColor() else inactiveTextColor(),
            )
            views.setOnClickPendingIntent(
                R.id.btn_cycle,
                if (state.connected) {
                    OpenScSystemBridge.ambientActionPendingIntent(context, "cycle", 205)
                } else {
                    openAppPi
                },
            )
            return views
        }

        private fun buildFullViews(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget)
            val openAppPi = openAppPendingIntent(context)
            views.setTextViewText(
                R.id.widget_title,
                if (state.connected) state.deviceName else "OpenSC",
            )
            views.setTextViewText(
                R.id.widget_subtitle,
                when {
                    !state.connected -> "Tap to connect"
                    state.batteryText.isNotBlank() -> state.batteryText
                    else -> "Connected"
                },
            )
            views.setOnClickPendingIntent(R.id.widget_header, openAppPi)

            val buttons = listOf(
                Triple(R.id.btn_anc, "anc", 201),
                Triple(R.id.btn_normal, "normal", 202),
                Triple(R.id.btn_transparency, "transparency", 203),
            )
            for ((viewId, mode, reqCode) in buttons) {
                val active = state.connected && state.ambientMode == mode
                views.setInt(
                    viewId,
                    "setBackgroundResource",
                    if (active) R.drawable.widget_btn_active else R.drawable.widget_btn_inactive,
                )
                views.setTextColor(
                    viewId,
                    if (active) activeTextColor() else inactiveTextColor(),
                )
                views.setOnClickPendingIntent(
                    viewId,
                    if (state.connected) {
                        OpenScSystemBridge.ambientActionPendingIntent(context, mode, reqCode)
                    } else {
                        openAppPi
                    },
                )
            }
            return views
        }
    }
}
