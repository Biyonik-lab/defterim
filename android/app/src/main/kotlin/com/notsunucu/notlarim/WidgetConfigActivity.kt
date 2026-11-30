package com.notsunucu.notlarim

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONObject

/** "Seçili not / klasör" widget'ı eklenirken açılan seçim penceresi. */
class WidgetConfigActivity : Activity() {

    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED) // vazgeçilirse widget eklenmesin
        widgetId = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val data = HomeWidgetPlugin.getData(this)
        val current = data.getString("sel_$widgetId", "") ?: ""
        val cat = SelectedWidgetProvider.catalog(data)
        val folders = cat.optJSONObject("folders") ?: JSONObject()
        val notes = cat.optJSONObject("notes") ?: JSONObject()

        // Klasörler (yoluyla: Ev › Faturalar), sonra notlar (en yeni üstte)
        fun path(id: String): String {
            val parts = mutableListOf<String>()
            var cur: String? = id
            val seen = mutableSetOf<String>()
            while (cur != null && seen.add(cur) && folders.has(cur)) {
                val f = folders.getJSONObject(cur)
                parts.add(0, f.optString("name"))
                cur = if (f.isNull("parent")) null else f.optString("parent").ifEmpty { null }
            }
            return parts.joinToString(" › ")
        }

        val labels = mutableListOf<String>()
        val values = mutableListOf<String>()
        val folderList = folders.keys().asSequence().map { it to path(it) }.sortedBy { it.second.lowercase() }.toList()
        fun mark(value: String) = if (value == current) "  ✓" else ""
        for ((id, p) in folderList) {
            labels += "📁  $p" + mark("folder:$id")
            values += "folder:$id"
        }
        val noteList = notes.keys().asSequence().map { it to notes.getJSONObject(it) }
            .sortedByDescending { it.second.optLong("mod") }.toList()
        for ((id, n) in noteList) {
            val folder = if (n.isNull("folder")) "" else path(n.optString("folder"))
            labels += "📝  " + n.optString("title") + (if (folder.isEmpty()) "" else "  ·  $folder") + mark("note:$id")
            values += "note:$id"
        }

        val night = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val theme = if (night) android.R.style.Theme_DeviceDefault_Dialog_Alert
        else android.R.style.Theme_DeviceDefault_Light_Dialog_Alert
        val builder = AlertDialog.Builder(this, theme).setTitle(R.string.widget_pick_title)
        if (labels.isEmpty()) {
            builder.setMessage(R.string.widget_pick_empty).setPositiveButton(android.R.string.ok) { _, _ -> finish() }
        } else {
            builder.setItems(labels.toTypedArray()) { _, which -> choose(values[which]) }
                .setNegativeButton(android.R.string.cancel) { _, _ -> finish() }
        }
        builder.setOnCancelListener { finish() }.show()
    }

    private fun choose(value: String) {
        HomeWidgetPlugin.getData(this).edit().putString("sel_$widgetId", value).commit()
        val mgr = AppWidgetManager.getInstance(this)
        SelectedWidgetProvider().render(this, mgr, widgetId, HomeWidgetPlugin.getData(this))
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        finish()
    }
}
