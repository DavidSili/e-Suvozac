package rs.esuvozac.e_suvozac

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.nio.ByteBuffer
import java.nio.FloatBuffer

/** Serial CPU inference on a background queue. Custom models use content-addressed names. */
class SignDetector(private val root: File, messenger: BinaryMessenger) : AutoCloseable {
    private val channel = MethodChannel(messenger, "rs.esuvozac/vision",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
    private val env by lazy { OrtEnvironment.getEnvironment() }
    private var session: OrtSession? = null
    private var active = ""
    private var closed = false

    init {
        channel.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "root" -> reply.success(root.absolutePath)
                    "classCount" -> reply.success(classCount(call.argument<String>("model")!!))
                    "release" -> { release(); reply.success(null) }
                    "detect" -> reply.success(detect(
                        call.argument<String>("model")!!,
                        call.argument<ByteArray>("rgba")!!,
                        call.argument<Int>("width")!!,
                        call.argument<Int>("height")!!,
                        call.argument<Boolean>("live")!!
                    ))
                    else -> reply.notImplemented()
                }
            } catch (e: Exception) {
                reply.error("vision", e.message, null)
            }
        }
    }

    @Synchronized private fun release() {
        session?.close()
        session = null
        active = ""
    }

    @Synchronized override fun close() {
        channel.setMethodCallHandler(null)
        closed = true
        release()
    }

    @Synchronized private fun classCount(model: String): Int {
        check(!closed)
        require(model.matches(Regex("local_[0-9a-f]{64}")))
        return OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(1)
            env.createSession(File(root, "$model.onnx").readBytes(), options).use { net ->
                val out = net.outputInfo.values.single().info as ai.onnxruntime.TensorInfo
                out.shape[1].toInt() - 4
            }
        }
    }

    @Synchronized private fun detect(model: String, rgba: ByteArray, w: Int, h: Int, live: Boolean): List<FloatArray> {
        check(!closed)
        val custom = model.matches(Regex("local_[0-9a-f]{64}"))
        require(model == "yolo23" || model == "tiny" || custom)
        require(w > 0 && h > 0 && w.toLong() * h * 4 == rgba.size.toLong())
        if (active != model) {
            release()
            OrtSession.SessionOptions().use {
                it.setIntraOpNumThreads(3)
                it.setInterOpNumThreads(1)
                val file = File(root, "$model.onnx")
                session = if (custom) env.createSession(file.readBytes(), it)
                          else env.createSession(file.absolutePath, it)
            }
            active = model
        }
        val net = checkNotNull(session)
        val yolo = model != "tiny"
        val size = if (custom || !yolo) 640 else if (live) 512 else 768
        if (custom) {
            require(net.numInputs == 1L && net.numOutputs == 1L)
            val info = net.inputInfo.values.first().info as ai.onnxruntime.TensorInfo
            require(info.shape.contentEquals(longArrayOf(1,3,640,640)))
            val out = net.outputInfo.values.first().info as ai.onnxruntime.TensorInfo
            require(out.shape.contentEquals(longArrayOf(1,60,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,61,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,63,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,64,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,68,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,80,8400)) ||
                    out.shape.contentEquals(longArrayOf(1,94,8400)))
            require(out.type == ai.onnxruntime.OnnxJavaType.FLOAT)
        }
        val scale = size.toFloat() / maxOf(w, h)
        val dx = if (yolo) (size - w*scale)/2 else 0f
        val dy = if (yolo) (size - h*scale)/2 else 0f
        val original = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
        original.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        val resized = Bitmap.createBitmap(size,size,Bitmap.Config.ARGB_8888)
        val area = size*size
        val pixels = IntArray(area)
        try {
            val canvas = Canvas(resized)
            canvas.drawColor(0xff727272.toInt())
            canvas.drawBitmap(original,null,RectF(dx,dy,size-dx,size-dy), Paint(Paint.FILTER_BITMAP_FLAG))
            resized.getPixels(pixels,0,size,0,0,size,size)
        } finally {
            original.recycle()
            resized.recycle()
        }
        val input = FloatArray(area*3)
        for (i in pixels.indices) {
            val p = pixels[i]
            input[i] = (p shr 16 and 255) / 255f
            input[i+area] = (p shr 8 and 255) / 255f
            input[i+area*2] = (p and 255) / 255f
        }
        val rows = mutableListOf<FloatArray>()
        OnnxTensor.createTensor(env,FloatBuffer.wrap(input),longArrayOf(1,3,size.toLong(),size.toLong())).use { tensor ->
            net.run(mapOf(net.inputNames.first() to tensor)).use { output ->
                if (yolo) {
                    val buf = (output[0] as OnnxTensor).floatBuffer
                    val classes = if (custom) buf.remaining()/8400 - 4 else 23
                    val n = buf.remaining()/(4+classes)
                    for (i in 0 until n) {
                        var cls = -1
                        var score = 0.40f
                        for (k in 0 until classes) {
                            val p = buf[(k+4)*n+i]
                            if (p > score) { score = p; cls = k }
                        }
                        if (cls < 0 || (!custom && cls !in 1..21)) continue
                        rows.add(floatArrayOf(cls.toFloat(),score,(buf[i]-dx)/scale,
                            (buf[n+i]-dy)/scale,buf[2*n+i]/scale,buf[3*n+i]/scale))
                    }
                } else {
                    val scores = (output.get("scores").get() as OnnxTensor).floatBuffer
                    val boxes = (output.get("boxes").get() as OnnxTensor).floatBuffer
                    for (i in 0 until scores.remaining()/2) {
                        val cls = if (scores[2*i] >= scores[2*i+1]) 0 else 1
                        val score = scores[2*i+cls]
                        if (score < 0.4f) continue
                        rows.add(floatArrayOf(cls.toFloat(),score,boxes[4*i]*w,boxes[4*i+1]*h,
                            boxes[4*i+2]*w,boxes[4*i+3]*h))
                    }
                }
            }
        }
        return rows
    }
}
