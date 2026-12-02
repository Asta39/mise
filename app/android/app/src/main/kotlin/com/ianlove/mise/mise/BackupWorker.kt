package com.ianlove.mise.mise

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Daily backup into the folder the user picked (Storage Access Framework, so it can be
 * Downloads, an SD card or a Google Drive folder). Runs without the app open.
 * Same zip layout as the in-app backup, so either can be restored.
 */
class BackupWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result = try {
        run(applicationContext)
        Result.success()
    } catch (_: Throwable) {
        Result.retry()
    }

    companion object {
        const val PREFS = "mise_backup"
        private const val WORK = "mise-daily-backup"
        private const val KEEP = 7

        fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun schedule(c: Context, on: Boolean) {
            val wm = WorkManager.getInstance(c)
            if (!on) { wm.cancelUniqueWork(WORK); return }
            val req = PeriodicWorkRequestBuilder<BackupWorker>(24, TimeUnit.HOURS)
                .setConstraints(Constraints.Builder().setRequiresBatteryNotLow(true).setRequiresStorageNotLow(true).build())
                .build()
            wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.UPDATE, req)
        }

        /** Writes mise-backup-YYYY-MM-DD.zip into the picked folder; returns its name. */
        fun run(c: Context): String {
            val tree = prefs(c).getString("tree", null) ?: throw IllegalStateException("Pick a backup folder first")
            val dir = DocumentFile.fromTreeUri(c, Uri.parse(tree)) ?: throw IllegalStateException("Backup folder is gone")
            if (!dir.canWrite()) throw IllegalStateException("Mise can't write to that folder any more — pick it again")
            val files = c.filesDir
            val videos = try {
                JSONObject(File(files, "settings.json").readText()).optBoolean("backupVideos", false)
            } catch (_: Throwable) { false }
            val name = "mise-backup-" + SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date()) + ".zip"
            dir.findFile(name)?.delete() // one per day: today's replaces itself
            val doc = dir.createFile("application/zip", name.removeSuffix(".zip")) ?: throw IllegalStateException("Couldn't create the file")
            c.contentResolver.openOutputStream(doc.uri)?.use { out ->
                ZipOutputStream(out.buffered()).use { z ->
                    fun add(f: File, rel: String) {
                        z.putNextEntry(ZipEntry(rel))
                        f.inputStream().use { it.copyTo(z) }
                        z.closeEntry()
                    }
                    File(files, "mise_state.json").takeIf { it.exists() }?.let { add(it, "mise_state.json") }
                    for (sub in listOf("recipes", "photos")) {
                        val root = File(files, sub)
                        if (!root.exists()) continue
                        root.walkTopDown().filter { it.isFile }.forEach { f ->
                            val rel = f.relativeTo(files).path
                            if (!videos && f.name == "video.mp4") return@forEach
                            if (f.name.startsWith("grid") && f.name.endsWith(".jpg")) return@forEach
                            add(f, rel)
                        }
                    }
                }
            } ?: throw IllegalStateException("Couldn't open the file")
            // keep the newest KEEP backups
            dir.listFiles().filter { it.name?.startsWith("mise-backup-") == true }
                .sortedByDescending { it.name }
                .drop(KEEP)
                .forEach { it.delete() }
            prefs(c).edit().putLong("last", System.currentTimeMillis()).apply()
            return name
        }

        /** "Download/Mise" from a tree uri, for showing the user where backups go. */
        fun folderLabel(c: Context): String? {
            val tree = prefs(c).getString("tree", null) ?: return null
            return try {
                val id = android.provider.DocumentsContract.getTreeDocumentId(Uri.parse(tree))
                id.substringAfter(':').ifEmpty { DocumentFile.fromTreeUri(c, Uri.parse(tree))?.name ?: id }
            } catch (_: Throwable) { DocumentFile.fromTreeUri(c, Uri.parse(tree))?.name }
        }
    }
}
