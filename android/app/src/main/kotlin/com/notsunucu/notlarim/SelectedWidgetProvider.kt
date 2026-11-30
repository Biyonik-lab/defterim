package com.notsunucu.notlarim

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject

/**
 * "Seçili not / klasör" widget'ı. Her widget'ın seçimi "sel_<widgetId>" anahtarında durur:
 * "note:<id>" veya "folder:<id>". İçerik uygulamanın yazdığı katalogdan okunur.
 */
class SelectedWidgetProvider : HomeWidgetProvider() {

    private data class Row(val root: Int, val strip: Int, val title: Int, val sub: Int, val time: Int)

    private data class Item(
        val title: String,
        val sub: String = "",
        val time: String = "",
        val color: Int? = null,
        val uri: String,
        val bold: Boolean = false,
    )

    private val rows = listOf(
        Row(R.id.s_row0, R.id.s_strip0, R.id.s_title0, R.id.s_sub0, R.id.s_time0),
        Row(R.id.s_row1, R.id.s_strip1, R.id.s_title1, R.id.s_sub1, R.id.s_time1),
        Row(R.id.s_row2, R.id.s_strip2, R.id.s_title2, R.id.s_sub2, R.id.s_time2),
        Row(R.id.s_row3, R.id.s_strip3, R.id.s_title3, R.id.s_sub3, R.id.s_time3),
        Row(R.id.s_row4, R.id.s_strip4, R.id.s_title4, R.id.s_sub4, R.id.s_time4),
        Row(R.id.s_row5, R.id.s_strip5, R.id.s_title5, R.id.s_sub5, R.id.s_time5),
        Row(R.id.s_row6, R.id.s_strip6, R.id.s_title6, R.id.s_sub6, R.id.s_time6),
        Row(R.id.s_row7, R.id.s_strip7, R.id.s_title7, R.id.s_sub7, R.id.s_time7),
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) render(context, appWidgetManager, id, widgetData)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val edit = HomeWidgetPlugin.getData(context).edit()
        for (id in appWidgetIds) edit.remove("sel_$id")
        edit.apply()
    }

    companion object {
        fun catalog(data: SharedPreferences): JSONObject =
            try {
                JSONObject(data.getString("catalog", null) ?: "{}")
            } catch (e: Exception) {
                JSONObject()
            }

        private fun JSONObject.colorOrNull(key: String): Int? =
            if (isNull(key) || !has(key)) null else optLong(key).toInt()

        private fun JSONObject.strOrNull(key: String): String? =
            if (isNull(key) || !has(key)) null else optString(key).ifEmpty { null }
    }

    fun render(context: Context, mgr: AppWidgetManager, widgetId: Int, data: SharedPreferences) {
        val scheme = context.getString(R.string.widget_scheme)
        fun open(uri: String) = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

        val v = RemoteViews(context.packageName, R.layout.widget_selected)
        val sel = data.getString("sel_$widgetId", "") ?: ""
        val kind = sel.substringBefore(':', "")
        val target = sel.substringAfter(':', "")
        val cat = catalog(data)
        val folders = cat.optJSONObject("folders") ?: JSONObject()
        val notes = cat.optJSONObject("notes") ?: JSONObject()

        var title = context.getString(R.string.widget_app_name)
        var icon = ""
        var color: Int? = null
        var headerUri = "$scheme://open"
        var empty: String? = null
        val items = mutableListOf<Item>()

        if (kind == "note" && notes.has(target)) {
            val n = notes.getJSONObject(target)
            title = n.optString("title")
            icon = if (n.optBoolean("pin")) "📌" else "📝"
            color = n.colorOrNull("color")
            headerUri = "$scheme://note?id=" + Uri.encode(target)
            val lines = n.optJSONArray("lines")
            for (i in 0 until (lines?.length() ?: 0)) {
                items += Item(title = lines!!.optString(i), uri = headerUri)
            }
            if (items.isEmpty()) empty = context.getString(R.string.widget_note_empty)
        } else if (kind == "folder" && folders.has(target)) {
            val f = folders.getJSONObject(target)
            title = f.optString("name")
            icon = "📁"
            color = f.colorOrNull("color")
            headerUri = "$scheme://folder?id=" + Uri.encode(target)
            // Alt klasörler
            val subs = mutableListOf<Pair<String, JSONObject>>()
            for (k in folders.keys()) {
                val sf = folders.getJSONObject(k)
                if (sf.strOrNull("parent") == target) subs += k to sf
            }
            subs.sortBy { it.second.optString("name").lowercase() }
            for ((k, sf) in subs) {
                items += Item(
                    title = "📁 " + sf.optString("name"),
                    color = sf.colorOrNull("color"),
                    uri = "$scheme://folder?id=" + Uri.encode(k),
                    bold = true,
                )
            }
            // Notlar: sabitlenenler önce, en yeni üstte
            val inFolder = mutableListOf<Pair<String, JSONObject>>()
            for (k in notes.keys()) {
                val n = notes.getJSONObject(k)
                if (n.strOrNull("folder") == target) inFolder += k to n
            }
            inFolder.sortWith(compareBy<Pair<String, JSONObject>> { !it.second.optBoolean("pin") }
                .thenByDescending { it.second.optLong("mod") })
            for ((k, n) in inFolder) {
                items += Item(
                    title = (if (n.optBoolean("pin")) "📌 " else "") + n.optString("title"),
                    sub = n.optString("sub"),
                    time = n.optString("time"),
                    color = n.colorOrNull("color"),
                    uri = "$scheme://note?id=" + Uri.encode(k),
                    bold = true,
                )
            }
            v.setTextViewText(R.id.s_count, if (inFolder.isEmpty()) "" else inFolder.size.toString() + " not")
            if (items.isEmpty()) empty = context.getString(R.string.widget_folder_empty)
        } else {
            empty = context.getString(if (sel.isEmpty()) R.string.widget_pick_empty else R.string.widget_missing)
        }

        v.setTextViewText(R.id.s_title, title)
        v.setTextViewText(R.id.s_kind, icon)
        v.setViewVisibility(R.id.s_kind, if (icon.isEmpty()) View.GONE else View.VISIBLE)
        if (color == null) {
            v.setViewVisibility(R.id.s_strip, View.GONE)
        } else {
            v.setViewVisibility(R.id.s_strip, View.VISIBLE)
            v.setInt(R.id.s_strip, "setColorFilter", color)
        }
        v.setOnClickPendingIntent(R.id.s_root, open(headerUri))
        v.setOnClickPendingIntent(R.id.s_header, open(headerUri))
        // ✏️ düğmesi: bu widget'ın seçim penceresini yeniden aç (Android 12 öncesinde sistemde bu seçenek yok)
        val cfg = Intent(context, WidgetConfigActivity::class.java)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            .setData(Uri.parse("$scheme://widget-config/$widgetId"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        v.setOnClickPendingIntent(
            R.id.s_change,
            PendingIntent.getActivity(
                context, widgetId, cfg, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
        v.setTextViewText(R.id.s_empty, empty ?: "")
        v.setViewVisibility(R.id.s_empty, if (empty == null) View.GONE else View.VISIBLE)

        rows.forEachIndexed { i, r ->
            val it = items.getOrNull(i)
            if (it == null) {
                v.setViewVisibility(r.root, View.GONE)
                return@forEachIndexed
            }
            v.setViewVisibility(r.root, View.VISIBLE)
            v.setTextViewText(r.title, it.title)
            v.setTextViewText(r.sub, it.sub)
            v.setViewVisibility(r.sub, if (it.sub.isEmpty()) View.GONE else View.VISIBLE)
            v.setTextViewText(r.time, it.time)
            v.setViewVisibility(r.time, if (it.time.isEmpty()) View.GONE else View.VISIBLE)
            if (it.color == null) {
                v.setViewVisibility(r.strip, if (it.bold) View.INVISIBLE else View.GONE)
            } else {
                v.setViewVisibility(r.strip, View.VISIBLE)
                v.setInt(r.strip, "setColorFilter", it.color)
            }
            v.setOnClickPendingIntent(r.root, open(it.uri))
        }
        mgr.updateAppWidget(widgetId, v)
    }
}
