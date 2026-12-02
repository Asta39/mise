package com.ianlove.mise.mise

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.provider.Settings
import java.io.File
import java.security.MessageDigest

/**
 * Installing a newer Mise downloaded from its GitHub release.
 *
 * Uses a PackageInstaller session. When Mise is its own installer of record (it
 * installed the running version) on Android 12+, the update goes through without
 * a prompt; otherwise Android shows its usual "Install?" screen.
 */
object Updater {
    /** Set by MainActivity: forwards install results to Dart. */
    var onResult: ((Map<String, Any?>) -> Unit)? = null

    fun info(ctx: Context): Map<String, Any?> {
        val pm = ctx.packageManager
        val p = pm.getPackageInfo(ctx.packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else @Suppress("DEPRECATION") p.versionCode.toLong()
        val installer = try {
            if (Build.VERSION.SDK_INT >= 30) pm.getInstallSourceInfo(ctx.packageName).installingPackageName
            else @Suppress("DEPRECATION") pm.getInstallerPackageName(ctx.packageName)
        } catch (_: Throwable) { null }
        val canInstall = if (Build.VERSION.SDK_INT >= 26) pm.canRequestPackageInstalls() else true
        return mapOf(
            "version" to p.versionName,
            "code" to code,
            "sdk" to Build.VERSION.SDK_INT,
            "canInstall" to canInstall,
            // silent updates: Android 12+ and Mise installed the running version itself
            "silent" to (Build.VERSION.SDK_INT >= 31 && installer == ctx.packageName),
            "unmetered" to unmetered(ctx),
        )
    }

    fun unmetered(ctx: Context): Boolean {
        val cm = ctx.getSystemService(ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    fun sha256(path: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        File(path).inputStream().use { input ->
            val buf = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /** Settings screen where the user lets Mise install apps. */
    fun openInstallSettings(ctx: Context) {
        val i = if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
        else Intent(Settings.ACTION_SECURITY_SETTINGS)
        ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    fun install(ctx: Context, path: String) {
        val file = File(path)
        val installer = ctx.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(ctx.packageName)
            setSize(file.length())
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { s ->
            s.openWrite("mise.apk", 0, file.length()).use { out ->
                file.inputStream().use { it.copyTo(out, 1 shl 16) }
                s.fsync(out)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pi = PendingIntent.getBroadcast(ctx, id, Intent(ctx, InstallReceiver::class.java).setPackage(ctx.packageName), flags)
            s.commit(pi.intentSender)
        }
    }
}

/** Gets the session's result: asks the user when Android needs it, reports the rest. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
            else intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            confirm?.let { ctx.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            Updater.onResult?.invoke(mapOf("status" to "confirm"))
            return
        }
        Updater.onResult?.invoke(
            mapOf(
                "status" to if (status == PackageInstaller.STATUS_SUCCESS) "done" else "failed",
                "message" to intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE),
            ),
        )
    }
}
