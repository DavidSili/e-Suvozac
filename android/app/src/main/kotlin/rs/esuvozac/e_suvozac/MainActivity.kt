package rs.esuvozac.e_suvozac

import android.os.Build
import android.content.Intent
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import android.media.AudioManager
import android.media.ToneGenerator
import android.speech.tts.TextToSpeech
import android.speech.tts.TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.view.InputDevice
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import kotlin.math.abs
import kotlin.math.sign

class MainActivity : FlutterActivity() {
    private val audioHandler = Handler(Looper.getMainLooper())
    private var speech: TextToSpeech? = null
    private var active = false
    private var pendingSpeech: ((Boolean) -> Unit)? = null
    private val speechTimeout = Runnable { pendingSpeech?.invoke(false) }

    private fun approachTone(): Boolean = try {
        val tone = ToneGenerator(AudioManager.STREAM_MUSIC, 65)
        audioHandler.postDelayed({ tone.release() }, 450)
        tone.startTone(ToneGenerator.TONE_PROP_BEEP, 250)
    } catch (_: RuntimeException) { false }

    private fun announce(text: String, result: MethodChannel.Result) {
        fun play() {
            val spoken = active && runCatching {
                speech?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "approach") == TextToSpeech.SUCCESS
            }.getOrDefault(false)
            if (active && !spoken) approachTone()
            result.success(spoken)
        }
        if (pendingSpeech != null) {
            result.success(false)
            return
        }
        if (speech != null) return play()
        pendingSpeech = { ready ->
            pendingSpeech = null
            audioHandler.removeCallbacks(speechTimeout)
            if (!ready) {
                speech?.shutdown()
                speech = null
            }
            play()
        }
        audioHandler.postDelayed(speechTimeout, 2500)
        try {
            val request = pendingSpeech
            speech = TextToSpeech(applicationContext) { status ->
                audioHandler.post {
                    if (request !== pendingSpeech) return@post
                    val ready = status == TextToSpeech.SUCCESS && runCatching {
                        val engine = checkNotNull(speech)
                        val voice = engine.voices.firstOrNull {
                            it.locale.language == "sr" && !it.isNetworkConnectionRequired &&
                                KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
                        } ?: return@runCatching false
                        engine.setVoice(voice) == TextToSpeech.SUCCESS
                    }.getOrDefault(false)
                    request?.invoke(ready)
                }
            }
        } catch (_: RuntimeException) {
            pendingSpeech?.invoke(false)
        }
    }

    override fun onResume() {
        super.onResume()
        active = true
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onPause() {
        active = false
        pendingSpeech?.invoke(false)
        speech?.stop()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onPause()
    }

    private var detector: SignDetector? = null
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        active = false
        pendingSpeech?.invoke(false)
        speech?.shutdown()
        speech = null
        detector?.close()
        detector = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
    private val samples get() = File(noBackupFilesDir, "signs")
    private var export: MethodChannel.Result? = null
    private val exportRequest = 6491
    private val receiptRequest = 6492
    private val modelRequest = 6493

    @Deprecated("Activity result bridge for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != exportRequest && requestCode != receiptRequest && requestCode != modelRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val callback = export ?: return
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            export = null
            callback.success(if (requestCode == exportRequest) false else null)
            return
        }
        Thread {
            if (requestCode == modelRequest) {
                val temp = File(noBackupFilesDir, "import.part")
                val copied = runCatching {
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        temp.outputStream().use { output ->
                            val buf = ByteArray(65536)
                            var total = 0
                            while (true) {
                                val n = input.read(buf)
                                if (n < 0) break
                                total += n
                                require(total <= 38089296)
                                output.write(buf, 0, n)
                            }
                        }
                    }
                }
                if (copied.isFailure) temp.delete()
                runOnUiThread {
                    export = null
                    if (copied.isSuccess) callback.success(temp.absolutePath)
                    else callback.error("model", "Uvoz nije uspeo", null)
                }
                return@Thread
            }
            if (requestCode == receiptRequest) {
                val text = runCatching {
                    requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use {
                        val chars = CharArray(8192)
                        val buffer = StringBuilder()
                        while (true) {
                            val count = it.read(chars)
                            if (count < 0) break
                            require(buffer.length + count <= 32 * 1024 * 1024)
                            buffer.append(chars, 0, count)
                        }
                        buffer.toString()
                    }
                }
                runOnUiThread {
                    export = null
                    text.fold({ callback.success(it) }, { callback.error("receipt", "Neispravna potvrda", null) })
                }
                return@Thread
            }
            val result = runCatching {
                val folders = requireNotNull(samples.listFiles()).filter {
                    it.isDirectory && it.name.startsWith("frame-")
                }
                require(folders.isNotEmpty())
                ZipOutputStream(requireNotNull(contentResolver.openOutputStream(uri, "wt")).buffered()).use { zip ->
                    zip.setLevel(1)
                    for (folder in folders) {
                        for (file in requireNotNull(folder.listFiles())) {
                            if (!file.isFile || file.extension !in setOf("jpg", "png", "json")) continue
                            zip.putNextEntry(ZipEntry("${folder.name}/${file.name}"))
                            file.inputStream().use { it.copyTo(zip) }
                            zip.closeEntry()
                        }
                    }
                }
            }
            runOnUiThread {
                export = null
                if (result.isSuccess) callback.success(true)
                else callback.error("export", "Izvoz nije uspeo", null)
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        detector = SignDetector(noBackupFilesDir, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rs.esuvozac/samples")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "directory" -> result.success(samples.absolutePath)
                    "export", "receipt", "model" -> {
                        if (export != null) {
                            result.error("busy", "Izvoz je u toku", null)
                            return@setMethodCallHandler
                        }
                        export = result
                        try {
                            if (call.method == "model") {
                                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "*/*"
                                }, modelRequest)
                            } else if (call.method == "receipt") {
                                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "application/json"
                                }, receiptRequest)
                            } else startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/zip"
                                putExtra(Intent.EXTRA_TITLE, "e-Suvozac-${System.currentTimeMillis()}.zip")
                            }, exportRequest)
                        } catch (e: RuntimeException) {
                            export = null
                            result.error("export", "Izvoz nije dostupan", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rs.esuvozac/alerts")
            .setMethodCallHandler { call, result ->
                if (call.method == "approach") {
                    if (!active) result.success(false)
                    else if (call.argument<Boolean>("voice") == true) {
                        announce(call.argument<String>("text").orEmpty(), result)
                    } else result.success(approachTone())
                } else if (call.method != "overspeed") {
                    result.notImplemented()
                } else {
                    try {
                        val tone = ToneGenerator(AudioManager.STREAM_MUSIC, 65)
                        Handler(Looper.getMainLooper()).postDelayed({ tone.release() }, 450)
                        tone.startTone(ToneGenerator.TONE_PROP_BEEP2, 300)
                        result.success(null)
                    } catch (error: RuntimeException) {
                        result.error("audio", error.message, null)
                    }
                }
            }
    }
    private var candidate = false
    private var scrolling = false
    private var startX = 0f
    private var startY = 0f

    // Phone AVDs turn wheel ticks into short, exactly vertical touch strokes.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (Build.HARDWARE != "ranchu" && Build.HARDWARE != "goldfish") {
            return super.dispatchTouchEvent(event)
        }
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                scrolling = false
                candidate = event.isFromSource(InputDevice.SOURCE_TOUCHSCREEN)
                startX = event.x
                startY = event.y
            }
            MotionEvent.ACTION_POINTER_DOWN -> candidate = false
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> if (candidate) {
                val dy = event.y - startY
                val density = resources.displayMetrics.density
                if (event.eventTime - event.downTime <= 85 &&
                    abs(event.x - startX) < 1f
                ) {
                    if (abs(dy) < 20 * density) {
                        return event.actionMasked == MotionEvent.ACTION_MOVE ||
                            super.dispatchTouchEvent(event)
                    }
                    scrolling = true
                    val cancel = MotionEvent.obtainNoHistory(event)
                    cancel.action = MotionEvent.ACTION_CANCEL
                    super.dispatchTouchEvent(cancel)
                    cancel.recycle()

                    val pointer = MotionEvent.PointerProperties().apply {
                        id = 0
                        toolType = MotionEvent.TOOL_TYPE_MOUSE
                    }
                    val coords = MotionEvent.PointerCoords().apply {
                        x = startX
                        y = startY
                        setAxisValue(MotionEvent.AXIS_VSCROLL, sign(dy))
                    }
                    val wheel = MotionEvent.obtain(
                        event.downTime, event.eventTime, MotionEvent.ACTION_SCROLL,
                        1, arrayOf(pointer), arrayOf(coords), 0, 0, 1f, 1f,
                        event.deviceId, 0, InputDevice.SOURCE_MOUSE, 0
                    )
                    super.dispatchGenericMotionEvent(wheel)
                    wheel.recycle()
                }
                candidate = false
            }
        }
        return scrolling || super.dispatchTouchEvent(event)
    }
}
