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
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

/**
 * Primary adaptive Ambient Sound widget (4x2 default, scales down to 4x1 and 1x1).
 * Also hosts shared builders and `updateAll` for the full M3E widget suite.
 */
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
            val state = OpenScSystemBridge.loadState(context)

            updateProvider(context, mgr, OpenScWidgetProvider::class.java) { opts ->
                buildResponsiveViews(context, state, opts)
            }
            updateProvider(context, mgr, OpenScQuickToggleWidgetProvider::class.java) { _ ->
                buildQuickToggleViews(context, state)
            }
            updateProvider(context, mgr, OpenScPillWidgetProvider::class.java) { _ ->
                buildPillViews(context, state)
            }
            updateProvider(context, mgr, OpenScBatteryWidgetProvider::class.java) { _ ->
                buildBatteryViews(context, state)
            }
            updateProvider(context, mgr, OpenScDashboardWidgetProvider::class.java) { _ ->
                buildDashboardViews(context, state)
            }
        }

        private fun updateProvider(
            context: Context,
            mgr: AppWidgetManager,
            cls: Class<out AppWidgetProvider>,
            builder: (Bundle) -> RemoteViews,
        ) {
            val ids = mgr.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) return
            for (id in ids) {
                mgr.updateAppWidget(id, builder(mgr.getAppWidgetOptions(id)))
            }
        }

        private fun buildResponsiveViews(
            context: Context,
            state: OpenScSurfaceState,
            options: Bundle,
        ): RemoteViews {
            val v1x1 = buildQuickToggleViews(context, state)
            val vMed = buildMediumViews(context, state)
            val vFull = buildFullViews(context, state)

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

        internal fun openAppPendingIntent(context: Context): PendingIntent {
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

        private fun modeIconRes(state: OpenScSurfaceState): Int = when {
            !state.connected -> R.drawable.ic_qs_opensc
            state.ambientMode == "anc" -> R.drawable.ic_ambient_anc
            state.ambientMode == "normal" -> R.drawable.ic_ambient_normal
            state.ambientMode == "transparency" -> R.drawable.ic_ambient_transparency
            else -> R.drawable.ic_qs_opensc
        }

        private data class SegmentBtn(
            val containerId: Int,
            val iconId: Int,
            val labelId: Int,
            val mode: String,
            val reqCode: Int,
            val inactiveBg: Int,
            val activeBg: Int = R.drawable.widget_btn_active,
        )

        private fun color(context: Context, resId: Int): Int =
            ContextCompat.getColor(context, resId)

        private fun bindAmbientSegments(
            context: Context,
            views: RemoteViews,
            state: OpenScSurfaceState,
            buttons: List<SegmentBtn>,
            openAppPi: PendingIntent,
        ) {
            val activeFg = color(context, R.color.widget_on_primary)
            val inactiveLabelFg = color(context, R.color.widget_on_surface)
            val inactiveIconFg = color(context, R.color.widget_on_surface_variant)
            for (btn in buttons) {
                val active = state.connected && state.ambientMode == btn.mode
                views.setInt(
                    btn.containerId,
                    "setBackgroundResource",
                    if (active) btn.activeBg else btn.inactiveBg,
                )
                views.setInt(
                    btn.iconId,
                    "setColorFilter",
                    if (active) activeFg else inactiveIconFg,
                )
                views.setTextColor(
                    btn.labelId,
                    if (active) activeFg else inactiveLabelFg,
                )
                views.setOnClickPendingIntent(
                    btn.containerId,
                    if (state.connected) {
                        OpenScSystemBridge.ambientActionPendingIntent(context, btn.mode, btn.reqCode)
                    } else {
                        openAppPi
                    },
                )
            }
        }

        internal fun buildQuickToggleViews(
            context: Context,
            state: OpenScSurfaceState,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_toggle)
            val isActiveMode = state.connected && state.ambientMode != "normal"
            val isNormal = state.connected && state.ambientMode == "normal"
            val shapeRes = when {
                isActiveMode -> R.drawable.widget_bg_clover_primary
                isNormal -> R.drawable.widget_bg_clover_secondary
                else -> R.drawable.widget_bg_clover_surface
            }
            val fg = when {
                isActiveMode -> color(context, R.color.widget_on_primary)
                isNormal -> color(context, R.color.widget_on_secondary_container)
                else -> color(context, R.color.widget_on_surface)
            }

            views.setImageViewResource(R.id.toggle_shape, shapeRes)
            views.setImageViewResource(R.id.toggle_icon, modeIconRes(state))
            views.setInt(R.id.toggle_icon, "setColorFilter", fg)
            views.setTextViewText(R.id.toggle_label, modeShortLabel(state))
            views.setTextColor(R.id.toggle_label, fg)
            views.setOnClickPendingIntent(
                R.id.toggle_root,
                if (state.connected) {
                    OpenScSystemBridge.ambientActionPendingIntent(context, "cycle", 210)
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
                color(context, if (highlighted) R.color.widget_on_primary else R.color.widget_on_surface),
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
                if (state.connected) state.deviceName else "Ambient Sound",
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

            bindAmbientSegments(
                context,
                views,
                state,
                listOf(
                    SegmentBtn(R.id.btn_anc, R.id.icon_anc, R.id.label_anc, "anc", 201, R.drawable.widget_seg_start),
                    SegmentBtn(R.id.btn_normal, R.id.icon_normal, R.id.label_normal, "normal", 202, R.drawable.widget_seg_mid),
                    SegmentBtn(R.id.btn_transparency, R.id.icon_transparency, R.id.label_transparency, "transparency", 203, R.drawable.widget_seg_end),
                ),
                openAppPi,
            )
            return views
        }

        internal fun buildPillViews(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_pill)
            val openAppPi = openAppPendingIntent(context)
            bindAmbientSegments(
                context,
                views,
                state,
                listOf(
                    SegmentBtn(R.id.pill_btn_anc, R.id.pill_icon_anc, R.id.pill_label_anc, "anc", 211, R.drawable.widget_pill_seg_start, R.drawable.widget_pill_active),
                    SegmentBtn(R.id.pill_btn_normal, R.id.pill_icon_normal, R.id.pill_label_normal, "normal", 212, R.drawable.widget_seg_mid, R.drawable.widget_pill_active),
                    SegmentBtn(R.id.pill_btn_transparency, R.id.pill_icon_transparency, R.id.pill_label_transparency, "transparency", 213, R.drawable.widget_pill_seg_end, R.drawable.widget_pill_active),
                ),
                openAppPi,
            )
            return views
        }

        internal fun buildBatteryViews(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_battery)
            val openAppPi = openAppPendingIntent(context)
            views.setOnClickPendingIntent(R.id.battery_root, openAppPi)
            views.setTextViewText(
                R.id.battery_device_name,
                if (state.connected) state.deviceName else "OpenSC",
            )
            views.setTextViewText(
                R.id.battery_mode_chip,
                if (state.connected) modeShortLabel(state) else "Offline",
            )
            views.setOnClickPendingIntent(
                R.id.battery_mode_chip,
                if (state.connected) {
                    OpenScSystemBridge.ambientActionPendingIntent(context, "cycle", 214)
                } else {
                    openAppPi
                },
            )

            val hasDual = state.connected && (state.batteryLeft.isNotBlank() || state.batteryRight.isNotBlank())
            if (hasDual) {
                views.setViewVisibility(R.id.bat_tile_left, View.VISIBLE)
                views.setViewVisibility(R.id.bat_tile_right, View.VISIBLE)
                views.setTextViewText(R.id.bat_label_left, "LEFT")
                views.setTextViewText(R.id.bat_value_left, state.batteryLeft.ifBlank { "—" })
                views.setTextViewText(R.id.bat_label_right, "RIGHT")
                views.setTextViewText(R.id.bat_value_right, state.batteryRight.ifBlank { "—" })
                if (state.batteryCase.isNotBlank()) {
                    views.setViewVisibility(R.id.bat_tile_case, View.VISIBLE)
                    views.setTextViewText(R.id.bat_label_case, "CASE")
                    views.setTextViewText(R.id.bat_value_case, state.batteryCase)
                } else {
                    views.setViewVisibility(R.id.bat_tile_case, View.GONE)
                }
            } else {
                views.setViewVisibility(R.id.bat_tile_left, View.VISIBLE)
                views.setViewVisibility(R.id.bat_tile_right, View.GONE)
                views.setViewVisibility(R.id.bat_tile_case, View.GONE)
                if (state.connected && state.batterySingle.isNotBlank()) {
                    views.setTextViewText(R.id.bat_label_left, "BATTERY")
                    views.setTextViewText(R.id.bat_value_left, state.batterySingle)
                } else if (state.connected) {
                    views.setTextViewText(R.id.bat_label_left, "STATUS")
                    views.setTextViewText(R.id.bat_value_left, "Connected")
                } else {
                    views.setTextViewText(R.id.bat_label_left, "STATUS")
                    views.setTextViewText(R.id.bat_value_left, "Tap to connect")
                }
            }
            return views
        }

        internal fun buildDashboardViews(context: Context, state: OpenScSurfaceState): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.opensc_widget_dashboard)
            val openAppPi = openAppPendingIntent(context)
            views.setOnClickPendingIntent(R.id.dash_header, openAppPi)

            views.setTextViewText(
                R.id.dash_device_name,
                if (state.connected) state.deviceName else "OpenSC",
            )
            views.setTextViewText(
                R.id.dash_battery_line,
                when {
                    !state.connected -> "Tap to connect"
                    state.batteryText.isNotBlank() -> state.batteryText
                    else -> "Connected"
                },
            )
            if (state.connected && state.eqLabel.isNotBlank()) {
                views.setViewVisibility(R.id.dash_eq_chip, View.VISIBLE)
                views.setTextViewText(R.id.dash_eq_label, state.eqLabel)
            } else {
                views.setViewVisibility(R.id.dash_eq_chip, View.GONE)
            }

            bindAmbientSegments(
                context,
                views,
                state,
                listOf(
                    SegmentBtn(R.id.dash_btn_anc, R.id.dash_icon_anc, R.id.dash_label_anc, "anc", 221, R.drawable.widget_seg_start),
                    SegmentBtn(R.id.dash_btn_normal, R.id.dash_icon_normal, R.id.dash_label_normal, "normal", 222, R.drawable.widget_seg_mid),
                    SegmentBtn(R.id.dash_btn_transparency, R.id.dash_icon_transparency, R.id.dash_label_transparency, "transparency", 223, R.drawable.widget_seg_end),
                ),
                openAppPi,
            )

            val presetSlots = listOf(
                R.id.dash_preset_0 to R.id.dash_preset_label_0,
                R.id.dash_preset_1 to R.id.dash_preset_label_1,
                R.id.dash_preset_2 to R.id.dash_preset_label_2,
            )
            val presets = if (state.connected) state.quickPresets.take(3) else emptyList()
            if (presets.isEmpty()) {
                views.setViewVisibility(R.id.dash_preset_0, View.VISIBLE)
                views.setTextViewText(
                    R.id.dash_preset_label_0,
                    if (state.connected) "Quick Presets" else "Open OpenSC",
                )
                views.setOnClickPendingIntent(R.id.dash_preset_0, openAppPi)
                views.setViewVisibility(R.id.dash_preset_1, View.GONE)
                views.setViewVisibility(R.id.dash_preset_2, View.GONE)
            } else {
                for (i in presetSlots.indices) {
                    val (containerId, labelId) = presetSlots[i]
                    if (i < presets.size) {
                        val name = presets[i]
                        views.setViewVisibility(containerId, View.VISIBLE)
                        views.setTextViewText(labelId, name)
                        views.setOnClickPendingIntent(
                            containerId,
                            OpenScSystemBridge.presetActionPendingIntent(context, name, 230 + i),
                        )
                    } else {
                        views.setViewVisibility(containerId, View.GONE)
                    }
                }
            }
            return views
        }
    }
}

class OpenScQuickToggleWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        val state = OpenScSystemBridge.loadState(context)
        val views = OpenScWidgetProvider.buildQuickToggleViews(context, state)
        for (id in ids) mgr.updateAppWidget(id, views)
    }
}

class OpenScPillWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        val state = OpenScSystemBridge.loadState(context)
        val views = OpenScWidgetProvider.buildPillViews(context, state)
        for (id in ids) mgr.updateAppWidget(id, views)
    }
}

class OpenScBatteryWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        val state = OpenScSystemBridge.loadState(context)
        val views = OpenScWidgetProvider.buildBatteryViews(context, state)
        for (id in ids) mgr.updateAppWidget(id, views)
    }
}

class OpenScDashboardWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        val state = OpenScSystemBridge.loadState(context)
        val views = OpenScWidgetProvider.buildDashboardViews(context, state)
        for (id in ids) mgr.updateAppWidget(id, views)
    }
}
