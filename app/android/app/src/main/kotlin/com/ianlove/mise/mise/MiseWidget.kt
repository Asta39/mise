package com.ianlove.mise.mise

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.util.Calendar

/**
 * Home-screen widget. A big squircle with the meal of the moment: breakfast in the
 * morning, lunch at midday, dinner after lunch, read from the plan Flutter writes
 * into the "mise_widget" preferences. With nothing planned it shows four ideas.
 * Either way there's a camera: it opens Mise straight into "snap what you ate" for
 * that meal. The widget re-reads the clock on every refresh (Android allows one
 * every 30 minutes), so it moves through the day without the app being opened.
 */
class MiseWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, views(context))
    }

    companion object {
        const val PREFS = "mise_widget"

        private fun slotNow(): String {
            val c = Calendar.getInstance()
            val m = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
            return when {
                m < 10 * 60 + 30 -> "breakfast"
                m < 14 * 60 + 30 -> "lunch"
                else -> "dinner"
            }
        }

        private fun today(): String {
            val c = Calendar.getInstance()
            return "%04d-%02d-%02d".format(c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
        }

        private fun bitmap(path: String?, max: Int): Bitmap? = try {
            if (path == null || !File(path).exists()) null else {
                val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, o)
                var s = 1
                while (o.outWidth / (s * 2) >= max && o.outHeight / (s * 2) >= max) s *= 2
                BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = s })
            }
        } catch (_: Throwable) { null }

        private fun open(c: Context, code: Int, route: String?): PendingIntent {
            val i = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (route != null) i.putExtra("route", route)
            return PendingIntent.getActivity(c, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        fun views(c: Context): RemoteViews {
            val raw = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("data", null)
            val data = try { if (raw != null) JSONObject(raw) else JSONObject() } catch (_: Throwable) { JSONObject() }
            val slot = slotNow()
            val fresh = data.optString("date") == today()
            val meal = if (fresh) data.optJSONObject(slot) else null
            val snap = open(c, 20 + slot.length, "snap:$slot")

            if (meal != null) {
                val v = RemoteViews(c.packageName, R.layout.mise_widget)
                val time = meal.optString("time")
                v.setTextViewText(R.id.w_label, (if (time.isNotEmpty()) "${slot.uppercase()} · $time" else slot.uppercase()))
                v.setTextViewText(R.id.w_title, meal.optString("title", "Open Mise"))
                val bmp = bitmap(meal.optString("photo").ifEmpty { null }, 700)
                if (bmp != null) v.setImageViewBitmap(R.id.w_photo, bmp) else v.setImageViewResource(R.id.w_photo, R.drawable.mise_mascot)
                v.setOnClickPendingIntent(R.id.w_root, open(c, 7, meal.optString("recipe").ifEmpty { null }?.let { "recipe:$it" }))
                v.setOnClickPendingIntent(R.id.w_cam, snap)
                return v
            }

            // nothing planned for this meal: ideas
            val v = RemoteViews(c.packageName, R.layout.mise_widget_ideas)
            val ideas = data.optJSONArray("ideas")
            v.setTextViewText(R.id.w_label, if (ideas != null && ideas.length() > 0) "IDEAS FOR ${slot.uppercase()}" else "SAVE A RECIPE TO START")
            val ids = intArrayOf(R.id.w_i1, R.id.w_i2, R.id.w_i3, R.id.w_i4)
            for (k in ids.indices) {
                val idea = ideas?.optJSONObject(k)
                val bmp = bitmap(idea?.optString("photo")?.ifEmpty { null }, 320)
                if (bmp != null) v.setImageViewBitmap(ids[k], bmp) else v.setImageViewResource(ids[k], R.drawable.mise_mascot)
                val route = idea?.optString("recipe")?.ifEmpty { null }?.let { "recipe:$it" }
                v.setOnClickPendingIntent(ids[k], open(c, 30 + k, route))
            }
            v.setOnClickPendingIntent(R.id.w_root, open(c, 7, null))
            v.setOnClickPendingIntent(R.id.w_cam, snap)
            return v
        }

        /** Store the day's meals and ideas (JSON) and redraw every placed widget. */
        fun push(c: Context, json: String) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("data", json).apply()
            refresh(c)
        }

        fun refresh(c: Context) {
            val mgr = AppWidgetManager.getInstance(c)
            val ids = mgr.getAppWidgetIds(ComponentName(c, MiseWidget::class.java))
            for (id in ids) mgr.updateAppWidget(id, views(c))
        }

        /** Ask the launcher to place the widget (Android 8+); false if it can't. */
        fun pin(c: Context): Boolean {
            val mgr = AppWidgetManager.getInstance(c)
            if (!mgr.isRequestPinAppWidgetSupported) return false
            return mgr.requestPinAppWidget(ComponentName(c, MiseWidget::class.java), null, null)
        }

        fun placed(c: Context): Int = AppWidgetManager.getInstance(c).getAppWidgetIds(ComponentName(c, MiseWidget::class.java)).size
    }
}
