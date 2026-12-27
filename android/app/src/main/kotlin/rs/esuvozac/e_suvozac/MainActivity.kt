package rs.esuvozac.e_suvozac

import android.os.Build
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.view.InputDevice
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import kotlin.math.abs
import kotlin.math.sign

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rs.esuvozac/alerts")
            .setMethodCallHandler { call, result ->
                if (call.method != "overspeed") {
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
