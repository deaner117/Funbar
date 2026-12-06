package com.homebrew.camdetect

import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Rect
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.objectdetector.ObjectDetector
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Quest 3 passthrough camera + on-device object detection, for the Detect Test build.
 *
 * Opens one of the headset's front RGB cameras with Android Camera2 (Meta's "Passthrough
 * Camera API"), runs MediaPipe's EfficientDet-Lite0 (80 COCO classes) on frames a few times a
 * second on a background thread, and sends the results to Godot as JSON:
 *  - signal `detections(json)`: boxes in normalized image coordinates plus timing stats
 *  - signal `preview(rgb8 bytes, json)`: a small RGB copy of the frame for the debug panel
 *  - signal `status(text)`: progress and errors
 * Camera images never leave the headset.
 *
 * Every method takes and returns JSON strings, so Godot's JNI type mapping can't bite.
 */
class CamDetectPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "CamDetect"
        private const val HEADSET_CAMERA = "horizonos.permission.HEADSET_CAMERA"
        private const val DEFAULT_MODEL = "efficientdet_lite0.tflite"
        // Meta's vendor tags: source 0 = passthrough camera; position 0 = left, 1 = right.
        private val KEY_SOURCE = CameraCharacteristics.Key("com.meta.extra_metadata.camera_source", Int::class.javaObjectType)
        private val KEY_POSITION = CameraCharacteristics.Key("com.meta.extra_metadata.position", Int::class.javaObjectType)
    }

    data class Config(
        val cameraId: String = "",
        val position: Int = 0,
        val width: Int = 1280,
        val height: Int = 960,
        val intervalMs: Int = 200,
        val score: Float = 0.3f,
        val maxResults: Int = 8,
        val previewEvery: Int = 1,
        val previewW: Int = 400,
        val model: String = DEFAULT_MODEL,
        val delegate: String = "cpu",
    )

    data class Roi(val id: String, val x: Float, val y: Float, val w: Float, val h: Float)

    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var detector: ObjectDetector? = null
    private var detectorKey = ""

    @Volatile private var cfg = Config()
    @Volatile private var rois: List<Roi> = emptyList()
    @Volatile private var crop = false
    private var resumeJson: String? = null

    // Camera thread only.
    private var lastRun = 0L
    private var fpsFrames = 0
    private var fpsT0 = 0L
    private var camFps = 0f
    private var processed = 0L
    private var yBytes = ByteArray(0)
    private var uBytes = ByteArray(0)
    private var vBytes = ByteArray(0)
    private var yRow = 0
    private var uvRow = 0
    private var uvPix = 1
    private var pixels = IntArray(0)
    private val bitmaps = HashMap<Long, Bitmap>()

    override fun getPluginName(): String = "CamDetect"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo("status", String::class.java),
        SignalInfo("detections", String::class.java),
        SignalInfo("preview", ByteArray::class.java, String::class.java),
    )

    // ------------------------------------------------------------------ called from Godot

    @UsedByGodot
    fun hasCameraPermission(): Boolean {
        val a = activity ?: return false
        return a.checkSelfPermission(HEADSET_CAMERA) == PackageManager.PERMISSION_GRANTED ||
            a.checkSelfPermission(android.Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    }

    @UsedByGodot
    fun requestCameraPermission() {
        val a = activity ?: return
        a.runOnUiThread { a.requestPermissions(arrayOf(HEADSET_CAMERA), 7311) }
    }

    /** Every camera with what Godot needs to project into its image (JSON array). */
    @UsedByGodot
    fun listCameras(): String {
        val arr = JSONArray()
        try {
            val cm = cameraManager() ?: return "[]"
            for (id in cm.cameraIdList) {
                val c = cm.getCameraCharacteristics(id)
                val o = JSONObject()
                o.put("id", id)
                o.put("source", readInt(c, KEY_SOURCE))
                o.put("position", readInt(c, KEY_POSITION))
                o.put("facing", c.get(CameraCharacteristics.LENS_FACING) ?: -1)
                c.get(CameraCharacteristics.LENS_POSE_TRANSLATION)?.let { o.put("pose_t", floats(it)) }
                c.get(CameraCharacteristics.LENS_POSE_ROTATION)?.let { o.put("pose_r", floats(it)) }
                c.get(CameraCharacteristics.LENS_POSE_REFERENCE)?.let { o.put("pose_ref", it) }
                c.get(CameraCharacteristics.LENS_INTRINSIC_CALIBRATION)?.let { o.put("intr", floats(it)) }
                c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)?.let { o.put("active", rect(it)) }
                c.get(CameraCharacteristics.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE)?.let { o.put("pre", rect(it)) }
                val sizes = JSONArray()
                c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                    ?.getOutputSizes(ImageFormat.YUV_420_888)
                    ?.forEach { sizes.put("${it.width}x${it.height}") }
                o.put("sizes", sizes)
                arr.put(o)
            }
        } catch (e: Exception) {
            status("error: listCameras: ${e.message}")
        }
        return arr.toString()
    }

    /** Opens the camera and starts detecting. json: see Config (snake_case keys). */
    @UsedByGodot
    fun start(json: String): Boolean {
        val c = parseConfig(json, Config())
        stopInternal()
        cfg = c
        resumeJson = json
        if (!hasCameraPermission()) {
            status("error: no camera permission")
            return false
        }
        val cm = cameraManager()
        if (cm == null) {
            status("error: no camera service")
            return false
        }
        val t = HandlerThread("CamDetect")
        t.start()
        thread = t
        val h = Handler(t.looper)
        handler = h
        h.post { openCamera(cm, c) }
        return true
    }

    @UsedByGodot
    fun stop() {
        resumeJson = null
        stopInternal()
        status("stopped")
    }

    /** Changes the rate, preview, score threshold or max results without reopening the camera. */
    @UsedByGodot
    fun setOptions(json: String) {
        cfg = parseConfig(json, cfg)
        handler?.post { safeEnsureDetector(cfg) }
    }

    /** {"crop": bool, "rois": [{"id","x","y","w","h"}]} in normalized image coordinates. */
    @UsedByGodot
    fun setRois(json: String) {
        try {
            val o = JSONObject(json)
            val a = o.optJSONArray("rois") ?: JSONArray()
            val list = ArrayList<Roi>()
            for (i in 0 until a.length()) {
                val r = a.getJSONObject(i)
                list.add(Roi(r.optString("id", ""), r.optDouble("x", 0.0).toFloat(), r.optDouble("y", 0.0).toFloat(),
                    r.optDouble("w", 0.0).toFloat(), r.optDouble("h", 0.0).toFloat()))
            }
            rois = list
            crop = o.optBoolean("crop", false)
        } catch (e: Exception) {
            Log.w(TAG, "setRois: ${e.message}")
        }
    }

    // ------------------------------------------------------------------ lifecycle

    override fun onMainPause() {
        super.onMainPause()
        val keep = resumeJson
        stopInternal()
        resumeJson = keep
    }

    override fun onMainResume() {
        super.onMainResume()
        resumeJson?.let { start(it) }
    }

    override fun onMainDestroy() {
        resumeJson = null
        stopInternal()
        try { detector?.close() } catch (_: Exception) {}
        detector = null
        super.onMainDestroy()
    }

    // ------------------------------------------------------------------ camera

    private fun cameraManager(): CameraManager? =
        activity?.getSystemService(Context.CAMERA_SERVICE) as? CameraManager

    private fun pickCamera(cm: CameraManager, position: Int): String? {
        var anyPassthrough: String? = null
        for (id in cm.cameraIdList) {
            val c = cm.getCameraCharacteristics(id)
            if (readInt(c, KEY_SOURCE) == 0) {
                if (readInt(c, KEY_POSITION) == position) return id
                if (anyPassthrough == null) anyPassthrough = id
            }
        }
        return anyPassthrough ?: cm.cameraIdList.firstOrNull()
    }

    @SuppressLint("MissingPermission")
    private fun openCamera(cm: CameraManager, c: Config) {
        safeEnsureDetector(c)   // the camera still opens without it, to measure frame rates
        val id = try {
            c.cameraId.ifEmpty { pickCamera(cm, c.position) }
        } catch (e: Exception) {
            null
        }
        if (id == null) {
            status("error: no passthrough camera found")
            return
        }
        val r = ImageReader.newInstance(c.width, c.height, ImageFormat.YUV_420_888, 3)
        r.setOnImageAvailableListener({ onImage(it) }, handler)
        reader = r
        fpsT0 = SystemClock.elapsedRealtime()
        fpsFrames = 0
        try {
            cm.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(d: CameraDevice) {
                    device = d
                    createSession(d, r)
                }

                override fun onDisconnected(d: CameraDevice) {
                    d.close()
                    if (device === d) device = null
                    status("camera disconnected")
                }

                override fun onError(d: CameraDevice, error: Int) {
                    d.close()
                    if (device === d) device = null
                    status("error: camera error $error")
                }
            }, handler)
        } catch (e: Exception) {
            status("error: openCamera: ${e.message}")
        }
    }

    @Suppress("DEPRECATION")
    private fun createSession(d: CameraDevice, r: ImageReader) {
        try {
            d.createCaptureSession(listOf(r.surface), object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(s: CameraCaptureSession) {
                    session = s
                    try {
                        val req = d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        req.addTarget(r.surface)
                        s.setRepeatingRequest(req.build(), null, handler)
                        status("camera started: id ${d.id}, ${cfg.width}x${cfg.height}")
                    } catch (e: Exception) {
                        status("error: repeating request: ${e.message}")
                    }
                }

                override fun onConfigureFailed(s: CameraCaptureSession) {
                    status("error: camera session configure failed")
                }
            }, handler)
        } catch (e: Exception) {
            status("error: createCaptureSession: ${e.message}")
        }
    }

    private fun stopInternal() {
        val h = handler
        val t = thread
        handler = null
        thread = null
        if (h != null) {
            h.post {
                try { session?.close() } catch (_: Exception) {}
                session = null
                try { device?.close() } catch (_: Exception) {}
                device = null
                try { reader?.close() } catch (_: Exception) {}
                reader = null
            }
        }
        t?.quitSafely()
    }

    // ------------------------------------------------------------------ frames

    private fun onImage(r: ImageReader) {
        val img = try { r.acquireLatestImage() } catch (e: Exception) { null } ?: return
        try {
            val now = SystemClock.elapsedRealtime()
            fpsFrames++
            if (now - fpsT0 >= 1000) {
                camFps = fpsFrames * 1000f / (now - fpsT0)
                fpsFrames = 0
                fpsT0 = now
            }
            val c = cfg
            if (now - lastRun < c.intervalMs) return
            lastRun = now
            processFrame(img, c)
        } catch (e: Throwable) {
            status("error: frame: ${e.message}")
        } finally {
            img.close()
        }
    }

    private fun processFrame(img: Image, c: Config) {
        copyPlanes(img)
        val w = img.width
        val h = img.height
        val dets = JSONArray()
        var cvtMs = 0L
        var infMs = 0L
        val det = detector
        val regions = rois
        val useCrop = crop && regions.isNotEmpty()
        if (det != null) {
            val jobs = if (useCrop) regions.map { roiRect(it, w, h) to it.id } else listOf(Rect(0, 0, w, h) to "")
            for ((src, id) in jobs) {
                if (src.width() < 8 || src.height() < 8) continue
                val side = if (id.isEmpty()) 640 else 320
                val scale = side.toFloat() / max(src.width(), src.height())
                val dw = max(1, (src.width() * scale).roundToInt())
                val dh = max(1, (src.height() * scale).roundToInt())
                val a = SystemClock.elapsedRealtime()
                val bmp = toBitmap(src, dw, dh)
                val b = SystemClock.elapsedRealtime()
                val res = det.detect(BitmapImageBuilder(bmp).build())
                val e = SystemClock.elapsedRealtime()
                cvtMs += b - a
                infMs += e - b
                val sx = src.width().toFloat() / dw
                val sy = src.height().toFloat() / dh
                for (d in res.detections()) {
                    val cat = d.categories().firstOrNull() ?: continue
                    val bb = d.boundingBox()
                    val o = JSONObject()
                    o.put("l", cat.categoryName())
                    o.put("s", cat.score().toDouble())
                    o.put("x", ((src.left + bb.left * sx) / w).toDouble())
                    o.put("y", ((src.top + bb.top * sy) / h).toDouble())
                    o.put("w", (bb.width() * sx / w).toDouble())
                    o.put("h", (bb.height() * sy / h).toDouble())
                    o.put("roi", id)
                    dets.put(o)
                }
            }
        }
        processed++
        val out = JSONObject()
        out.put("w", w)
        out.put("h", h)
        out.put("t", img.timestamp)
        out.put("n", processed)
        out.put("fps", camFps.toDouble())
        out.put("ms", infMs)
        out.put("cvt", cvtMs)
        out.put("crop", useCrop)
        out.put("model", det != null)
        out.put("dets", dets)
        emit("detections", out.toString())
        if (c.previewEvery > 0 && processed % c.previewEvery == 0L) sendPreview(w, h, c.previewW)
    }

    private fun roiRect(r: Roi, w: Int, h: Int): Rect {
        val l = (r.x * w).toInt().coerceIn(0, w - 1)
        val t = (r.y * h).toInt().coerceIn(0, h - 1)
        val rr = ((r.x + r.w) * w).toInt().coerceIn(l + 1, w)
        val b = ((r.y + r.h) * h).toInt().coerceIn(t + 1, h)
        return Rect(l, t, rr, b)
    }

    private fun copyPlanes(img: Image) {
        val p = img.planes
        yBytes = copy(p[0].buffer, yBytes)
        uBytes = copy(p[1].buffer, uBytes)
        vBytes = copy(p[2].buffer, vBytes)
        yRow = p[0].rowStride
        uvRow = p[1].rowStride
        uvPix = p[1].pixelStride
    }

    private fun copy(b: ByteBuffer, old: ByteArray): ByteArray {
        b.rewind()
        val n = b.remaining()
        val arr = if (old.size >= n) old else ByteArray(n)
        b.get(arr, 0, n)
        return arr
    }

    /** The pixel at (sx, sy) of the copied YUV frame as 0xRRGGBB. */
    private fun rgbAt(sx: Int, sy: Int): Int {
        val yv = yBytes[sy * yRow + sx].toInt() and 0xff
        val ui = (sy shr 1) * uvRow + (sx shr 1) * uvPix
        val u = (uBytes[ui].toInt() and 0xff) - 128
        val v = (vBytes[ui].toInt() and 0xff) - 128
        val r = (yv + ((1436 * v) shr 10)).coerceIn(0, 255)
        val g = (yv - ((352 * u + 731 * v) shr 10)).coerceIn(0, 255)
        val b = (yv + ((1815 * u) shr 10)).coerceIn(0, 255)
        return (r shl 16) or (g shl 8) or b
    }

    /** Region src of the frame, scaled (nearest) to dw x dh, as an ARGB bitmap. */
    private fun toBitmap(src: Rect, dw: Int, dh: Int): Bitmap {
        val n = dw * dh
        if (pixels.size < n) pixels = IntArray(n)
        val px = pixels
        val sw = src.width()
        val sh = src.height()
        var i = 0
        for (dy in 0 until dh) {
            val sy = src.top + dy * sh / dh
            for (dx in 0 until dw) {
                px[i++] = -0x1000000 or rgbAt(src.left + dx * sw / dw, sy)
            }
        }
        val key = (dw.toLong() shl 32) or dh.toLong()
        val bmp = bitmaps.getOrPut(key) { Bitmap.createBitmap(dw, dh, Bitmap.Config.ARGB_8888) }
        bmp.setPixels(px, 0, dw, 0, 0, dw, dh)
        return bmp
    }

    private fun sendPreview(w: Int, h: Int, pw: Int) {
        val ph = max(1, pw * h / w)
        val bytes = ByteArray(pw * ph * 3)   // new each time: Godot gets it later, on its thread
        var i = 0
        for (dy in 0 until ph) {
            val sy = dy * h / ph
            for (dx in 0 until pw) {
                val c = rgbAt(dx * w / pw, sy)
                bytes[i++] = (c shr 16).toByte()
                bytes[i++] = (c shr 8).toByte()
                bytes[i++] = c.toByte()
            }
        }
        val meta = JSONObject()
        meta.put("w", pw)
        meta.put("h", ph)
        emit("preview", bytes, meta.toString())
    }

    // ------------------------------------------------------------------ detector

    private fun safeEnsureDetector(c: Config) {
        try {
            ensureDetector(c)
        } catch (e: Throwable) {
            detector = null
            detectorKey = ""
            status("error: detector: ${e.message}")
        }
    }

    private fun ensureDetector(c: Config) {
        val key = "${c.model}|${c.score}|${c.maxResults}|${c.delegate}"
        if (detector != null && key == detectorKey) return
        try { detector?.close() } catch (_: Exception) {}
        detector = null
        val a = activity ?: throw IllegalStateException("no activity")
        // Read the model into memory: works whether or not the APK compressed the asset.
        val bytes = a.assets.open(c.model).use { it.readBytes() }
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buf.put(bytes)
        buf.rewind()
        val base = BaseOptions.builder()
            .setModelAssetBuffer(buf)
            .setDelegate(if (c.delegate == "gpu") Delegate.GPU else Delegate.CPU)
            .build()
        val opts = ObjectDetector.ObjectDetectorOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.IMAGE)
            .setScoreThreshold(c.score)
            .setMaxResults(c.maxResults)
            .build()
        detector = ObjectDetector.createFromOptions(a, opts)
        detectorKey = key
        status("detector ready: ${c.model} (score >= ${c.score})")
    }

    // ------------------------------------------------------------------ helpers

    private fun parseConfig(json: String, base: Config): Config {
        val o = try { JSONObject(json) } catch (e: Exception) { return base }
        return Config(
            cameraId = o.optString("camera_id", base.cameraId),
            position = o.optInt("position", base.position),
            width = o.optInt("width", base.width),
            height = o.optInt("height", base.height),
            intervalMs = o.optInt("interval_ms", base.intervalMs),
            score = o.optDouble("score", base.score.toDouble()).toFloat(),
            maxResults = o.optInt("max_results", base.maxResults),
            previewEvery = o.optInt("preview_every", base.previewEvery),
            previewW = o.optInt("preview_w", base.previewW),
            model = o.optString("model", base.model),
            delegate = o.optString("delegate", base.delegate),
        )
    }

    private fun readInt(c: CameraCharacteristics, key: CameraCharacteristics.Key<Int>): Int =
        try { c.get(key) ?: -1 } catch (e: Exception) { -1 }

    private fun floats(a: FloatArray): JSONArray {
        val j = JSONArray()
        for (f in a) j.put(if (f.isNaN()) 0.0 else f.toDouble())
        return j
    }

    private fun rect(r: Rect): JSONArray = JSONArray(listOf(r.left, r.top, r.right, r.bottom))

    private fun status(msg: String) {
        Log.i(TAG, msg)
        emit("status", msg)
    }

    private fun emit(name: String, vararg args: Any) {
        runOnRenderThread { emitSignal(name, *args) }
    }
}
