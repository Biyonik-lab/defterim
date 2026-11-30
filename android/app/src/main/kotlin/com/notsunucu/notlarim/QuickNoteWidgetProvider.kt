package com.notsunucu.notlarim

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** "Yeni not" widget'ı: dokununca uygulama yeni bir notla açılır. */
class QuickNoteWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val scheme = context.getString(R.string.widget_scheme)
        val intent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("$scheme://new"))
        for (widgetId in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.widget_quick)
            v.setOnClickPendingIntent(R.id.q_root, intent)
            appWidgetManager.updateAppWidget(widgetId, v)
        }
    }
}
