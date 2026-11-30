package com.notsunucu.notlarim

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** "Son notlar" widget'ı: uygulamanın kaydettiği notları gösterir, dokununca notu açar. */
class NotesWidgetProvider : HomeWidgetProvider() {

    private data class Row(val root: Int, val strip: Int, val title: Int, val sub: Int, val time: Int)

    private val rows = listOf(
        Row(R.id.w_row0, R.id.w_strip0, R.id.w_title0, R.id.w_sub0, R.id.w_time0),
        Row(R.id.w_row1, R.id.w_strip1, R.id.w_title1, R.id.w_sub1, R.id.w_time1),
        Row(R.id.w_row2, R.id.w_strip2, R.id.w_title2, R.id.w_sub2, R.id.w_time2),
        Row(R.id.w_row3, R.id.w_strip3, R.id.w_title3, R.id.w_sub3, R.id.w_time3),
        Row(R.id.w_row4, R.id.w_strip4, R.id.w_title4, R.id.w_sub4, R.id.w_time4),
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val scheme = context.getString(R.string.widget_scheme)
        fun open(uri: String) = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

        for (widgetId in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.widget_notes)
            v.setTextViewText(
                R.id.w_title,
                widgetData.getString("app_name", null) ?: context.getString(R.string.widget_app_name),
            )
            v.setOnClickPendingIntent(R.id.w_header, open("$scheme://open"))
            v.setOnClickPendingIntent(R.id.w_add, open("$scheme://new"))

            var shown = 0
            rows.forEachIndexed { i, r ->
                val id = widgetData.getString("n${i}_id", "") ?: ""
                if (id.isEmpty()) {
                    v.setViewVisibility(r.root, View.GONE)
                    return@forEachIndexed
                }
                shown++
                v.setViewVisibility(r.root, View.VISIBLE)
                val pin = if (widgetData.getString("n${i}_pin", "") == "1") "📌 " else ""
                v.setTextViewText(r.title, pin + (widgetData.getString("n${i}_title", "") ?: ""))
                val sub = widgetData.getString("n${i}_sub", "") ?: ""
                v.setTextViewText(r.sub, sub)
                v.setViewVisibility(r.sub, if (sub.isEmpty()) View.GONE else View.VISIBLE)
                v.setTextViewText(r.time, widgetData.getString("n${i}_time", "") ?: "")
                val color = (widgetData.getString("n${i}_color", "") ?: "").toLongOrNull()
                if (color == null) {
                    v.setViewVisibility(r.strip, View.INVISIBLE)
                } else {
                    v.setViewVisibility(r.strip, View.VISIBLE)
                    v.setInt(r.strip, "setColorFilter", color.toInt())
                }
                v.setOnClickPendingIntent(r.root, open("$scheme://note?id=" + Uri.encode(id)))
            }
            v.setViewVisibility(R.id.w_empty, if (shown == 0) View.VISIBLE else View.GONE)
            appWidgetManager.updateAppWidget(widgetId, v)
        }
    }
}
