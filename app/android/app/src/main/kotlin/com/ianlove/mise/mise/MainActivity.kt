package com.ianlove.mise.mise

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.provider.MediaStore
import android.graphics.BitmapFactory
import android.net.Uri
import android.speech.tts.TextToSpeech
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.os.Bundle
import java.util.Locale
import androidx.core.content.FileProvider
import android.os.Build
import android.view.KeyEvent
import android.view.WindowManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugins.GeneratedPluginRegistrant
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * Native half of the import pipeline (spec: fully on-device).
 *  - yt-dlp via youtubedl-android (Python + yt-dlp + ffmpeg packaged in the APK)
 *  - frame grids via MediaMetadataRetriever (27 frames, 3x3 tiles, <=3 images for Groq vision)
 *  - share target: links shared from TikTok / Instagram / YouTube land in Flutter
 */
class MainActivity : FlutterActivity() {
    companion object {
        const val ENGINE = "mise_main"
        // process-wide: a reopened screen must not update yt-dlp under a background fetch
        private val ytLock = Object()
        @Volatile private var ytReady = false
    }
    private lateinit var channel: MethodChannel
    private val main = Handler(Looper.getMainLooper())
    private var pendingShare: Any? = null // String (a link) or Map (shared images)
    private var dartReady = false // Flutter has asked for shares at least once

    private fun deliverShare(v: Any) {
        if (dartReady && ::channel.isInitialized) channel.invokeMethod("onShare", v) else pendingShare = v
    }
    private var pickResult: MethodChannel.Result? = null
    private var imageResult: MethodChannel.Result? = null
    private var imageOut: String? = null
    private var folderResult: MethodChannel.Result? = null
    private var tts: TextToSpeech? = null
    private var recognizer: SpeechRecognizer? = null
    private var handsFree = false

    /** Hands-free cook mode: Android's own recogniser, one phrase at a time, restarted until turned off. */
    private fun listenOnce() {
        if (!handsFree) return
        val r = recognizer ?: SpeechRecognizer.createSpeechRecognizer(this).also { rec ->
            recognizer = rec
            rec.setRecognitionListener(object : RecognitionListener {
                override fun onResults(b: Bundle?) {
                    val heard = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    if (!heard.isNullOrBlank() && ::channel.isInitialized) channel.invokeMethod("onVoice", heard)
                    main.postDelayed({ listenOnce() }, 120)
                }
                override fun onError(e: Int) {
                    main.postDelayed({ listenOnce() }, if (e == SpeechRecognizer.ERROR_RECOGNIZER_BUSY) 700L else 250L)
                }
                override fun onRmsChanged(db: Float) {}
                override fun onReadyForSpeech(p: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onBufferReceived(p: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(p: Bundle?) {}
                override fun onEvent(t: Int, p: Bundle?) {}
            })
        }
        try {
            r.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-GB")
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            })
        } catch (_: Throwable) {
            main.postDelayed({ listenOnce() }, 800)
        }
    }
    private var cookMode = false // volume keys move steps, screen stays on
    private var recorder: MediaRecorder? = null
    private var photoResult: MethodChannel.Result? = null
    private var recPath: String? = null

    private fun has(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    private var smsResult: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 9) {
            smsResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            smsResult = null
        }
    }

    private fun alarmIntent(id: Int, title: String = "", body: String = "", quiet: Boolean = false, route: String? = null): PendingIntent =
        PendingIntent.getBroadcast(
            this, id,
            Intent(this, ReminderReceiver::class.java).putExtra("id", id).putExtra("title", title).putExtra("body", body)
                .putExtra("quiet", quiet).putExtra("route", route),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

    /**
     * One engine for the whole process, kept in FlutterEngineCache: closing the app
     * (back / swipe from recents) detaches the screen but Dart keeps running, so an
     * import in flight finishes under the ImportService notification.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE)?.let {
            dartReady = true // Dart is already running (app was reopened): deliver shares straight away
            return it
        }
        val e = FlutterEngine(context.applicationContext)
        GeneratedPluginRegistrant.registerWith(e)
        FlutterEngineCache.getInstance().put(ENGINE, e)
        return e
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mise/native")
        Updater.onResult = { r -> main.post { if (::channel.isInitialized) channel.invokeMethod("onInstall", r) } }
        handleShare(intent, ::deliverShare)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(filesDir.absolutePath)
                "appInfo" -> result.success(Updater.info(this))
                "sha256" -> bg(result) { Updater.sha256(call.argument<String>("path")!!) }
                "installSettings" -> { Updater.openInstallSettings(this); result.success(null) }
                "installApk" -> bg(result) { Updater.install(applicationContext, call.argument<String>("path")!!); true }
                "smsAccess" -> {
                    // ask once, answer with the user's choice
                    if (has(Manifest.permission.READ_SMS)) result.success(true)
                    else { smsResult = result; requestPermissions(arrayOf(Manifest.permission.READ_SMS), 9) }
                }
                "mpesaMessages" -> {
                    if (!has(Manifest.permission.READ_SMS)) { result.success(emptyList<Map<String, Any>>()); return@setMethodCallHandler }
                    val since = (call.argument<Number>("since") ?: 0).toLong()
                    bg(result) {
                        val out = ArrayList<Map<String, Any>>()
                        contentResolver.query(
                            android.net.Uri.parse("content://sms/inbox"), arrayOf("date", "body"),
                            "address LIKE ? AND date > ?", arrayOf("%MPESA%", since.toString()), "date DESC",
                        )?.use { c ->
                            while (c.moveToNext() && out.size < 600) out.add(mapOf("t" to c.getLong(0), "body" to (c.getString(1) ?: "")))
                        }
                        out
                    }
                }
                "scanBarcode" -> {
                    // product barcodes only; the scanner brings its own screen and needs no camera permission
                    val opts = com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions.Builder()
                        .setBarcodeFormats(
                            com.google.mlkit.vision.barcode.common.Barcode.FORMAT_EAN_13,
                            com.google.mlkit.vision.barcode.common.Barcode.FORMAT_EAN_8,
                            com.google.mlkit.vision.barcode.common.Barcode.FORMAT_UPC_A,
                            com.google.mlkit.vision.barcode.common.Barcode.FORMAT_UPC_E,
                        )
                        .enableAutoZoom()
                        .build()
                    com.google.mlkit.vision.codescanner.GmsBarcodeScanning.getClient(this, opts).startScan()
                        .addOnSuccessListener { result.success(it.rawValue) }
                        .addOnCanceledListener { result.success(null) }
                        .addOnFailureListener { result.error("scan", it.message ?: "Couldn't start the scanner", null) }
                }
                "widgetData" -> {
                    MiseWidget.push(applicationContext, call.argument<String>("json") ?: "{}")
                    result.success(null)
                }
                "widgetPin" -> result.success(MiseWidget.pin(this))
                "widgetPlaced" -> result.success(MiseWidget.placed(this))
                "handsFree" -> {
                    val on = call.argument<Boolean>("on") == true
                    if (on && !has(Manifest.permission.RECORD_AUDIO)) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 3)
                        result.success(false)
                    } else if (on && !SpeechRecognizer.isRecognitionAvailable(this)) {
                        result.success(false)
                    } else {
                        handsFree = on
                        if (on) listenOnce() else { recognizer?.cancel(); recognizer?.destroy(); recognizer = null }
                        result.success(on)
                    }
                }
                "importService" -> {
                    ImportService.set(this, call.argument<Boolean>("on") == true, call.argument<String>("text") ?: "")
                    result.success(null)
                }
                "cookMode" -> {
                    cookMode = call.argument<Boolean>("on") == true
                    if (cookMode) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                "schedule" -> {
                    // windowed alarm: no exact-alarm permission needed, fires within ~1 minute
                    if (Build.VERSION.SDK_INT >= 33 && !has(Manifest.permission.POST_NOTIFICATIONS)) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
                    }
                    val id = call.argument<Int>("id")!!
                    val at = (call.argument<Number>("at")!!).toLong()
                    val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                    am.setWindow(AlarmManager.RTC_WAKEUP, at, 60_000L,
                        alarmIntent(id, call.argument<String>("title") ?: "", call.argument<String>("body") ?: "",
                            call.argument<Boolean>("quiet") == true, call.argument<String>("route")))
                    result.success(null)
                }
                "cancel" -> {
                    val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                    am.cancel(alarmIntent(call.argument<Int>("id")!!))
                    result.success(null)
                }
                "recStart" -> {
                    if (!has(Manifest.permission.RECORD_AUDIO)) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 2)
                        result.error("permission", "Allow the microphone, then tap again", null)
                    } else {
                        try {
                            val path = File(cacheDir, "ask.m4a").absolutePath
                            val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()
                            r.setAudioSource(MediaRecorder.AudioSource.MIC)
                            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            r.setAudioSamplingRate(16000)
                            r.setAudioEncodingBitRate(32000)
                            r.setOutputFile(path)
                            r.prepare()
                            r.start()
                            recorder = r
                            recPath = path
                            result.success(path)
                        } catch (e: Throwable) {
                            result.error("rec", e.message, null)
                        }
                    }
                }
                "recStop" -> {
                    try { recorder?.stop() } catch (_: Throwable) {}
                    recorder?.release()
                    recorder = null
                    result.success(recPath)
                }
                "takePhoto" -> {
                    // the phone's own camera app writes straight into Mise's files
                    val f = File(call.argument<String>("path")!!)
                    f.parentFile?.mkdirs()
                    val uri = FileProvider.getUriForFile(this, "$packageName.files", f)
                    val i = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                        .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                        .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    photoResult = result
                    try {
                        @Suppress("DEPRECATION") startActivityForResult(i, 77)
                    } catch (e: Throwable) {
                        photoResult = null
                        result.error("camera", e.message, null)
                    }
                }
                "shareFile" -> {
                    val f = File(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this, "$packageName.files", f)
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = call.argument<String>("mime") ?: "application/zip"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(send, call.argument<String>("title") ?: "Save backup"))
                    result.success(null)
                }
                "pickBackupFolder" -> {
                    folderResult = result
                    @Suppress("DEPRECATION") startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), 79)
                }
                "backupStatus" -> {
                    val p = BackupWorker.prefs(this)
                    result.success(mapOf(
                        "folder" to BackupWorker.folderLabel(this),
                        "last" to p.getLong("last", 0L),
                        "auto" to p.getBoolean("auto", false),
                    ))
                }
                "setAutoBackup" -> {
                    val on = call.argument<Boolean>("on") == true
                    BackupWorker.prefs(this).edit().putBoolean("auto", on).apply()
                    BackupWorker.schedule(this, on)
                    result.success(null)
                }
                "backupToFolder" -> bg(result) { BackupWorker.run(applicationContext) }
                "pickImage" -> { // a dish photo from the gallery, copied (downscaled, upright) into Mise's photos
                    imageResult = result
                    imageOut = call.argument<String>("out")
                    val i = Intent(Intent.ACTION_GET_CONTENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "image/*" }
                    @Suppress("DEPRECATION") startActivityForResult(Intent.createChooser(i, "Pick the dish"), 80)
                }
                "shrink" -> bg(result) { downscale(Uri.fromFile(File(call.argument<String>("path")!!)), File(call.argument<String>("out")!!)) }
                "pickFile" -> {
                    pickResult = result
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "*/*" }
                    @Suppress("DEPRECATION") startActivityForResult(i, 78)
                }
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val t = tts
                    if (t == null) {
                        tts = TextToSpeech(this) { ok ->
                            if (ok == TextToSpeech.SUCCESS) {
                                tts?.language = Locale.UK
                                tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "step")
                            }
                        }
                    } else {
                        t.speak(text, TextToSpeech.QUEUE_FLUSH, null, "step")
                    }
                    result.success(null)
                }
                "stopSpeak" -> { tts?.stop(); result.success(null) }
                "shareText" -> {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                    }
                    startActivity(Intent.createChooser(send, call.argument<String>("title") ?: "Share"))
                    result.success(null)
                }
                "takeShare" -> { dartReady = true; result.success(pendingShare); pendingShare = null }
                "init" -> bg(result) { ensureYt(update = call.argument<Boolean>("update") ?: false) }
                "fetch" -> bg(result) {
                    synchronized(ytLock) {
                        ensureYt(false)
                        fetch(call.argument<String>("url")!!, File(call.argument<String>("dir")!!))
                    }
                }
                "profile" -> bg(result) { // a creator's latest posts, listed without downloading them
                    synchronized(ytLock) {
                        ensureYt(false)
                        yt("-J", "--flat-playlist", "--playlist-end", "30", "--no-warnings", call.argument<String>("url")!!)
                    }
                }
                "stepFrames" -> bg(result) { // one small still per method step, a moment after it starts
                    val video = File(call.argument<String>("video")!!)
                    val dir = File(call.argument<String>("dir")!!).also { it.mkdirs() }
                    val times = call.argument<List<Any?>>("times") ?: emptyList()
                    val mmr = MediaMetadataRetriever()
                    var n = 0
                    try {
                        mmr.setDataSource(video.absolutePath)
                        times.forEachIndexed { k, t ->
                            val sec = (t as? Number)?.toDouble() ?: return@forEachIndexed
                            val out = File(dir, "$k.jpg")
                            if (out.exists()) { n++; return@forEachIndexed }
                            val f = mmr.getFrameAtTime(((sec + 1.2) * 1_000_000).toLong(), MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                                ?: return@forEachIndexed
                            val scale = 420f / maxOf(f.width, f.height)
                            val s = if (scale < 1f) Bitmap.createScaledBitmap(f, (f.width * scale).toInt(), (f.height * scale).toInt(), true) else f
                            FileOutputStream(out).use { s.compress(Bitmap.CompressFormat.JPEG, 82, it) }
                            n++
                        }
                    } catch (_: Throwable) {} finally { mmr.release() }
                    n
                }
                "videoContent" -> bg(result) { videoContent(File(call.argument<String>("video")!!)) }
                "cropBars" -> bg(result) { cropBars(File(call.argument<String>("path")!!)) }
                "poster" -> bg(result) {
                    poster(File(call.argument<String>("video")!!), File(call.argument<String>("out")!!))
                }
                "grids" -> bg(result) {
                    grids(File(call.argument<String>("video")!!), File(call.argument<String>("dir")!!))
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION") super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 77) {
            photoResult?.success(resultCode == RESULT_OK)
            photoResult = null
        }
        if (requestCode == 79) {
            val r = folderResult
            folderResult = null
            val u = data?.data
            if (resultCode != RESULT_OK || u == null) { r?.success(null); return }
            contentResolver.takePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            BackupWorker.prefs(this).edit().putString("tree", u.toString()).apply()
            r?.success(BackupWorker.folderLabel(this))
            return
        }
        if (requestCode == 80) {
            val r = imageResult
            val out = imageOut
            imageResult = null
            val u = data?.data
            if (resultCode != RESULT_OK || u == null || out == null) { r?.success(null); return }
            Thread {
                val f = File(out).also { it.parentFile?.mkdirs() }
                val p = downscale(u, f)
                main.post { r?.success(p) }
            }.start()
        }
        if (requestCode == 78) {
            val r = pickResult
            pickResult = null
            val u = data?.data
            if (resultCode != RESULT_OK || u == null) { r?.success(null); return }
            Thread {
                try {
                    val out = File(cacheDir, "restore.zip")
                    contentResolver.openInputStream(u)?.use { inp -> FileOutputStream(out).use { inp.copyTo(it) } }
                    main.post { r?.success(out.absolutePath) }
                } catch (e: Throwable) {
                    main.post { r?.error("pick", e.message, null) }
                }
            }.start()
        }
    }

    /** Ask for the display's fastest mode at the current resolution (90/120 Hz phones default to 60 for some apps). */
    override fun onResume() {
        super.onResume()
        try {
            val d = if (Build.VERSION.SDK_INT >= 30) display else @Suppress("DEPRECATION") windowManager.defaultDisplay
            val cur = d?.mode ?: return
            val best = d.supportedModes.filter { it.physicalWidth == cur.physicalWidth && it.physicalHeight == cur.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
        } catch (_: Throwable) {}
    }

    override fun onDestroy() {
        handsFree = false
        recognizer?.destroy()
        recognizer = null
        tts?.shutdown()
        super.onDestroy()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (cookMode && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) {
            if (::channel.isInitialized) channel.invokeMethod("volumeKey", keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleShare(intent, ::deliverShare)
    }

    /** Text links come straight through; images are copied (downscaled) into the cache first. */
    private fun handleShare(i: Intent?, deliver: (Any) -> Unit) {
        if (i == null) return
        i.getStringExtra("route")?.let { // tapped a recap notification
            i.removeExtra("route")
            deliver(mapOf("route" to it))
            return
        }
        if (i.action == Intent.ACTION_SEND && i.type?.startsWith("text/") == true) {
            i.getStringExtra(Intent.EXTRA_TEXT)?.let(deliver)
            return
        }
        // a .mise recipe file from another phone: copy it in and let Dart unpack it
        val t = i.type ?: ""
        if (t == "application/x-mise" || t == "application/octet-stream" || t == "application/zip") {
            @Suppress("DEPRECATION")
            val u = if (i.action == Intent.ACTION_VIEW) i.data else i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (u != null) {
                Thread {
                    try {
                        val out = File(cacheDir, "incoming.mise")
                        contentResolver.openInputStream(u)?.use { inp -> FileOutputStream(out).use { inp.copyTo(it) } }
                        main.post { deliver(mapOf("recipeFile" to out.absolutePath)) }
                    } catch (_: Throwable) {}
                }.start()
            }
            return
        }
        if (i.type?.startsWith("image/") != true) return
        val uris = mutableListOf<Uri>()
        @Suppress("DEPRECATION")
        if (i.action == Intent.ACTION_SEND) (i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        @Suppress("DEPRECATION")
        if (i.action == Intent.ACTION_SEND_MULTIPLE) i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        if (uris.isEmpty()) return
        Thread {
            val dir = File(cacheDir, "shared").apply { deleteRecursively(); mkdirs() }
            val paths = uris.take(6).mapIndexedNotNull { n, u -> downscale(u, File(dir, "img$n.jpg")) }
            main.post { deliver(mapOf("images" to paths)) }
        }.start()
    }

    /** Long side ≤ 1600 px JPEG: plenty for reading a recipe, small enough for the vision model. */
    private fun downscale(u: Uri, out: File): String? = try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 1600) sample *= 2
        val bmp = contentResolver.openInputStream(u)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: throw IllegalStateException("unreadable image")
        val scale = minOf(1f, 1600f / maxOf(bmp.width, bmp.height))
        var s = if (scale < 1f) Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt(), (bmp.height * scale).toInt(), true) else bmp
        // camera photos store "rotate me" in EXIF; BitmapFactory ignores it, so turn them upright here
        val deg = try {
            contentResolver.openInputStream(u)?.use {
                when (android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) {
                    android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            } ?: 0f
        } catch (_: Throwable) { 0f }
        if (deg != 0f) s = Bitmap.createBitmap(s, 0, 0, s.width, s.height, android.graphics.Matrix().apply { postRotate(deg) }, true)
        FileOutputStream(out).use { s.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        out.absolutePath
    } catch (_: Throwable) { null }

    /** Run off the main thread, answer on it. */
    private fun bg(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val v = work()
                main.post { result.success(v) }
            } catch (e: Throwable) {
                main.post { result.error("native", e.message ?: e.toString(), null) }
            }
        }.start()
    }

    private fun ensureYt(update: Boolean): String = synchronized(ytLock) { ensureYtLocked(update) }

    private fun ensureYtLocked(update: Boolean): String {
        if (!ytReady) {
            YoutubeDL.getInstance().init(applicationContext)
            FFmpeg.getInstance().init(applicationContext)
            ytReady = true
        }
        // Sites change often; keep yt-dlp current, but at most once a day: the update
        // holds the same lock as imports, so checking on every launch made the first import wait.
        val prefs = getSharedPreferences("mise_yt", Context.MODE_PRIVATE)
        if (update && System.currentTimeMillis() - prefs.getLong("updated", 0L) > 24 * 3600 * 1000L) {
            try {
                YoutubeDL.getInstance().updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.STABLE)
                prefs.edit().putLong("updated", System.currentTimeMillis()).apply()
            } catch (_: Throwable) {}
        }
        return YoutubeDL.getInstance().versionName(applicationContext) ?: YoutubeDL.getInstance().version(applicationContext) ?: "?"
    }

    private fun yt(vararg args: String): String {
        val r = YoutubeDLRequest(args.last()).addCommands(args.dropLast(1))
        val res = YoutubeDL.getInstance().execute(r, null, null)
        if (res.exitCode != 0) throw RuntimeException(res.err.lines().lastOrNull { it.isNotBlank() } ?: "yt-dlp failed")
        return res.out
    }

    /** Metadata JSON + speech audio (16 kHz mono mp3) + a 720p video copy. */
    /**
     * One yt-dlp run for everything: info JSON, a 720p mp4, speech audio pulled out of it
     * (16 kHz mono mp3) and the thumbnail. The old way ran yt-dlp four times per recipe.
     */
    private fun fetchOnce(url: String, dir: File): Map<String, Any?>? = try {
        val out = yt("--no-playlist", "--no-warnings", "--print-json",
            "-f", "bv*[height<=720]+ba/b[height<=720]/b", "--merge-output-format", "mp4",
            "-x", "-k", "--audio-format", "mp3", "--postprocessor-args", "ExtractAudio:-ac 1 -ar 16000 -b:a 32k",
            "--write-thumbnail", "--convert-thumbnails", "jpg",
            "-o", File(dir, "video.%(ext)s").absolutePath, url)
        val meta = out.lines().lastOrNull { it.trimStart().startsWith("{") } ?: throw IllegalStateException("no info")
        File(dir, "meta.json").writeText(meta)
        File(dir, "video.mp3").takeIf { it.exists() }?.renameTo(File(dir, "audio.mp3"))
        File(dir, "video.jpg").takeIf { it.exists() }?.renameTo(File(dir, "thumb.jpg"))
        // drop the unmerged streams and the original thumbnail
        dir.listFiles()?.forEach { f -> if (Regex("video\\.f\\d+\\..*").matches(f.name) || f.name == "video.webp" || f.name == "video.png") f.delete() }
        val video = File(dir, "video.mp4").takeIf { it.exists() }?.absolutePath
        if (video == null) throw IllegalStateException("no video")
        if (File(dir, "thumb.jpg").exists()) cropBars(File(dir, "thumb.jpg")) else poster(File(video), File(dir, "poster.jpg"))
        mapOf("meta" to meta, "audio" to File(dir, "audio.mp3").takeIf { it.exists() }?.absolutePath, "video" to video)
    } catch (_: Throwable) {
        dir.listFiles()?.forEach { it.delete() } // start clean for the step-by-step way
        null
    }

    private fun fetch(url: String, dir: File): Map<String, Any?> {
        dir.mkdirs()
        fetchOnce(url, dir)?.let { return it }
        val meta = yt("-J", "--no-playlist", "--no-warnings", url)
        File(dir, "meta.json").writeText(meta)
        var audio: String? = null
        try {
            yt("--no-playlist", "--no-warnings", "-f", "bestaudio/best", "-x", "--audio-format", "mp3",
                "--postprocessor-args", "ExtractAudio:-ac 1 -ar 16000 -b:a 32k",
                "-o", File(dir, "audio.%(ext)s").absolutePath, url)
            audio = File(dir, "audio.mp3").takeIf { it.exists() }?.absolutePath
        } catch (_: Throwable) {}
        var video: String? = null
        try {
            yt("--no-playlist", "--no-warnings", "-f", "bv*[height<=720]+ba/b[height<=720]/b",
                "--merge-output-format", "mp4", "-o", File(dir, "video.%(ext)s").absolutePath, url)
            video = dir.listFiles()?.firstOrNull { it.name.startsWith("video.") }?.absolutePath
        } catch (_: Throwable) {}
        // cover image: the post's own thumbnail, else a frame from the video
        try {
            yt("--no-playlist", "--no-warnings", "--skip-download", "--write-thumbnail", "--convert-thumbnails", "jpg",
                "-o", File(dir, "thumb.%(ext)s").absolutePath, url)
        } catch (_: Throwable) {}
        if (File(dir, "thumb.jpg").exists()) cropBars(File(dir, "thumb.jpg"))
        else if (video != null) poster(File(video), File(dir, "poster.jpg"))
        return mapOf("meta" to meta, "audio" to audio, "video" to video)
    }

    /** A frame a third of the way in (past intros, usually the food). */
    private fun poster(video: File, out: File): String? {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(video.absolutePath)
            val durMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 3000L
            val f = mmr.getFrameAtTime(durMs * 1000 / 3, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: return null
            FileOutputStream(out).use { f.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            cropBars(out)
            out.absolutePath
        } catch (_: Throwable) { null } finally { mmr.release() }
    }

    /** Content rect inside black letterbox/pillarbox bars, or null if there are none. */
    private fun barsRect(b: Bitmap): android.graphics.Rect? {
        fun dark(x: Int, y: Int): Boolean {
            val p = b.getPixel(x, y)
            return Color.red(p) + Color.green(p) + Color.blue(p) < 60
        }
        fun colDark(x: Int) = (0 until b.height step 8).count { dark(x, it) } > b.height / 8 * 0.97
        fun rowDark(y: Int) = (0 until b.width step 8).count { dark(it, y) } > b.width / 8 * 0.97
        var l = 0; var r = b.width - 1; var t = 0; var btm = b.height - 1
        while (l < r && colDark(l)) l++
        while (r > l && colDark(r)) r--
        while (t < btm && rowDark(t)) t++
        while (btm > t && rowDark(btm)) btm--
        val w = r - l + 1; val h = btm - t + 1
        if (w == b.width && h == b.height) return null
        if (w < b.width / 4 || h < b.height / 4) return null // a dark image, not bars
        return android.graphics.Rect(l, t, r + 1, btm + 1)
    }

    /** Remove black bars from a cover image in place (Shorts served inside a 16:9 frame). */
    private fun cropBars(f: File): Boolean {
        val b = android.graphics.BitmapFactory.decodeFile(f.absolutePath) ?: return false
        val r = barsRect(b)
        if (r == null) { b.recycle(); return false }
        val c = Bitmap.createBitmap(b, r.left, r.top, r.width(), r.height())
        FileOutputStream(f).use { c.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        c.recycle(); b.recycle()
        return true
    }

    /** Where the picture sits inside the video frame, as fractions [l, t, r, b] (bars excluded). */
    private fun videoContent(video: File): List<Double> {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(video.absolutePath)
            val durMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 3000L
            val f = mmr.getFrameAtTime(durMs * 1000 / 3, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: return listOf(0.0, 0.0, 1.0, 1.0)
            val r = barsRect(f) ?: return listOf(0.0, 0.0, 1.0, 1.0)
            listOf(r.left.toDouble() / f.width, r.top.toDouble() / f.height, r.right.toDouble() / f.width, r.bottom.toDouble() / f.height)
        } catch (_: Throwable) { listOf(0.0, 0.0, 1.0, 1.0) } finally { mmr.release() }
    }

    /** 27 evenly spaced frames -> up to three 3x3 grid JPEGs (long side 480 per frame). */
    private fun grids(video: File, dir: File): List<String> {
        val mmr = MediaMetadataRetriever()
        mmr.setDataSource(video.absolutePath)
        val durMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 60000L
        val every = maxOf(1500L, durMs / 27)
        val frames = mutableListOf<Bitmap>()
        var t = every / 2
        while (t < durMs && frames.size < 27) {
            val f = mmr.getScaledFrameAtTime(t * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 480, 480)
            if (f != null) frames.add(f)
            t += every
        }
        mmr.release()
        if (frames.isEmpty()) return emptyList()
        val fw = frames[0].width
        val fh = frames[0].height
        val out = mutableListOf<String>()
        frames.chunked(9).forEachIndexed { gi, chunk ->
            val g = Bitmap.createBitmap(fw * 3, fh * 3, Bitmap.Config.ARGB_8888)
            val c = Canvas(g)
            c.drawColor(Color.BLACK)
            chunk.forEachIndexed { k, b ->
                c.drawBitmap(Bitmap.createScaledBitmap(b, fw, fh, true), (k % 3 * fw).toFloat(), (k / 3 * fh).toFloat(), null)
            }
            val f = File(dir, "grid${gi + 1}.jpg")
            FileOutputStream(f).use { g.compress(Bitmap.CompressFormat.JPEG, 80, it) }
            g.recycle()
            out.add(f.absolutePath)
        }
        frames.forEach { it.recycle() }
        return out
    }
}
