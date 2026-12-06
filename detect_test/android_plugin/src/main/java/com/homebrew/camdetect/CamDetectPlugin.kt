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
import com.google.mediapipe.tasks.vision.imageembedder.ImageEmbedder
import com.google.mediapipe.tasks.vision.objectdetector.ObjectDetector
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Quest 3 passthrough camera + on-device object detection, for the Detect Test build.
 *
 * Opens one of the headset's front RGB cameras with Android Camera2 (Meta's "Passthrough
 * Camera API"), runs MediaPipe's EfficientDet-Lite0 (80 COCO classes) on frames a few times a
 * second, and sends the results to Godot as JSON:
 *  - signal `detections(json)`: boxes in normalized image coordinates, what each hand's crop
 *    looks most like among the things you taught it, and timing stats
 *  - signal `preview(rgb8 bytes, json)`: a small RGB copy of the frame for the debug panel
 *  - signal `status(text)`: progress and errors
 * Camera images never leave the headset.
 *
 * Two threads: the camera thread only counts frames and copies one into memory when the
 * detection thread is free; the detection thread converts, detects, embeds and sends. So a slow
 * detection skips frames instead of holding up the camera.
 *
 * Teaching: teach() saves the next few embeddings (MediaPipe's MobileNetV3 image embedder) of
 * one hand's crop under a label ("can", "cup", "glass", "none"); every result then says which
 * label each hand's crop is nearest to (cosine similarity). Saved to the app's files, so they
 * survive a restart; forget() clears them.
 *
 * Every method takes and returns JSON strings, so Godot's JNI type mapping can't bite.
 */
class CamDetectPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "CamDetect"
        private const val HEADSET_CAMERA = "horizonos.permission.HEADSET_CAMERA"
        private const val DEFAULT_MODEL = "efficientdet_lite0.tflite"
        private const val EMBED_MODEL = "mobilenet_v3_small.tflite"
        // The GPU path needs a float model: with the int8 one every frame failed with
        // "ToTensorConverter: input data size does not match expected size" (2026-12-05).
        private const val GPU_MODEL = "efficientdet_lite0_f16.tflite"
        private const val TAUGHT_FILE = "taught.bin"
        private const val MAX_PER_LABEL = 200
        private const val TEACH_TIMEOUT_MS = 20000L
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

    // Camera thread (one per start()).
    private var camThread: HandlerThread? = null
    private var camHandler: Handler? = null
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var lastRun = 0L
    private var fpsFrames = 0
    private var fpsT0 = 0L
    @Volatile private var camFps = 0f

    // Detection thread (lives as long as the plugin). Everything MediaPipe happens on it.
    private val detThread: HandlerThread = HandlerThread("CamDetect-ml").also { it.start() }
    private val detHandler = Handler(detThread.looper)
    private val busy = AtomicBoolean(false)
    private var detector: ObjectDetector? = null
    private var detectorKey = ""
    private var delegateUsed = "-"
    private var embedder: ImageEmbedder? = null
    private var embedFailed = false
    private val examples = ArrayList<Pair<String, FloatArray>>()
    private var examplesLoaded = false
    private var teachLabel = ""
    private var teachRoi = ""
    private var teachLeft = 0
    private var teachGot = 0
    private var teachUntil = 0L
    private var processed = 0L
    private var pixels = IntArray(0)
    private val bitmaps = HashMap<Long, Bitmap>()

    // The frame handed from the camera thread to the detection thread (written only while
    // `busy` is false, read only while it's true).
    private var yBytes = ByteArray(0)
    private var uBytes = ByteArray(0)
    private var vBytes = ByteArray(0)
    private var yRow = 0
    private var uvRow = 0
    private var uvPix = 1

    @Volatile private var cfg = Config()
    @Volatile private var rois: List<Roi> = emptyList()
    @Volatile private var crop = false
    private var resumeJson: String? = null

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
        detHandler.post { safeEnsureModels(c) }   // the camera still opens without them
        val t = HandlerThread("CamDetect-cam")
        t.start()
        camThread = t
        val h = Handler(t.looper)
        camHandler = h
        h.post { openCamera(cm, c, h) }
        return true
    }

    @UsedByGodot
    fun stop() {
        resumeJson = null
        stopInternal()
        status("stopped")
    }

    /** Changes the rate, preview, score threshold, max results or delegate ("cpu"/"gpu")
     *  without reopening the camera. */
    @UsedByGodot
    fun setOptions(json: String) {
        cfg = parseConfig(json, cfg)
        val c = cfg
        detHandler.post { safeEnsureModels(c) }
    }

    /** {"crop": bool, "rois": [{"id","x","y","w","h"}]} in normalized image coordinates. The
     *  rois are each hand's crop: always embedded (when anything is taught), and with crop on
     *  the detector runs on them instead of the whole frame. */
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

    /** {"label": "can", "roi": "R", "samples": 10}: saves the next `samples` embeddings of
     *  that hand's crop as examples of `label`. */
    @UsedByGodot
    fun teach(json: String) {
        val o = try { JSONObject(json) } catch (e: Exception) { return }
        val label = o.optString("label", "")
        val roi = o.optString("roi", "")
        val n = o.optInt("samples", 10)
        if (label.isEmpty() || roi.isEmpty()) return
        detHandler.post {
            teachLabel = label
            teachRoi = roi
            teachLeft = n
            teachGot = 0
            teachUntil = SystemClock.elapsedRealtime() + TEACH_TIMEOUT_MS
            status("teaching $label: hold it in view and turn it a little")
        }
    }

    /** Forgets every taught example (and deletes the saved file). */
    @UsedByGodot
    fun forget() {
        detHandler.post {
            examples.clear()
            examplesLoaded = true
            teachLeft = 0
            activity?.let { File(it.filesDir, TAUGHT_FILE).delete() }
            status("forgot everything taught")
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
        detHandler.post {
            try { detector?.close() } catch (_: Exception) {}
            detector = null
            try { embedder?.close() } catch (_: Exception) {}
            embedder = null
        }
        detThread.quitSafely()
        super.onMainDestroy()
    }

    // ------------------------------------------------------------------ camera (camera thread)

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
    private fun openCamera(cm: CameraManager, c: Config, h: Handler) {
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
        r.setOnImageAvailableListener({ onImage(it) }, h)
        reader = r
        fpsT0 = SystemClock.elapsedRealtime()
        fpsFrames = 0
        try {
            cm.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(d: CameraDevice) {
                    device = d
                    createSession(d, r, h)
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
            }, h)
        } catch (e: Exception) {
            status("error: openCamera: ${e.message}")
        }
    }

    @Suppress("DEPRECATION")
    private fun createSession(d: CameraDevice, r: ImageReader, h: Handler) {
        try {
            d.createCaptureSession(listOf(r.surface), object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(s: CameraCaptureSession) {
                    session = s
                    try {
                        val req = d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        req.addTarget(r.surface)
                        s.setRepeatingRequest(req.build(), null, h)
                        status("camera started: id ${d.id}, ${cfg.width}x${cfg.height}")
                    } catch (e: Exception) {
                        status("error: repeating request: ${e.message}")
                    }
                }

                override fun onConfigureFailed(s: CameraCaptureSession) {
                    status("error: camera session configure failed")
                }
            }, h)
        } catch (e: Exception) {
            status("error: createCaptureSession: ${e.message}")
        }
    }

    private fun stopInternal() {
        val h = camHandler
        val t = camThread
        camHandler = null
        camThread = null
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

    /** Camera thread: count the frame; when it's time and the detection thread is free, copy
     *  the frame and hand it over. */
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
            if (now - lastRun < c.intervalMs || !busy.compareAndSet(false, true)) return
            lastRun = now
            copyPlanes(img)
            val w = img.width
            val h = img.height
            val ts = img.timestamp
            detHandler.post {
                try {
                    processFrame(w, h, ts, c)
                } catch (e: Throwable) {
                    status("error: frame: ${e.message}")
                } finally {
                    busy.set(false)
                }
            }
        } catch (e: Throwable) {
            busy.set(false)
            status("error: frame copy: ${e.message}")
        } finally {
            img.close()
        }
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

    // ------------------------------------------------------------------ frames (detection thread)

    private fun processFrame(w: Int, h: Int, ts: Long, c: Config) {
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
                val res = try {
                    det.detect(BitmapImageBuilder(bmp).build())
                } catch (ex: Throwable) {
                    if (delegateUsed != "gpu") throw ex
                    // The GPU detector loaded but can't run: go back to the CPU once, and say why.
                    status("error: GPU detect failed (${ex.message?.take(160)}); using the CPU")
                    try { detector?.close() } catch (_: Exception) {}
                    detector = null
                    detectorKey = ""
                    safeEnsureModels(c.copy(delegate = "cpu"))
                    delegateUsed = "cpu (gpu failed)"
                    return
                }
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
        val t0 = SystemClock.elapsedRealtime()
        val emb = embedRois(regions, w, h)
        val embMs = SystemClock.elapsedRealtime() - t0
        processed++
        val out = JSONObject()
        out.put("w", w)
        out.put("h", h)
        out.put("t", ts)
        out.put("n", processed)
        out.put("fps", camFps.toDouble())
        out.put("ms", infMs)
        out.put("cvt", cvtMs)
        out.put("emb_ms", embMs)
        out.put("crop", useCrop)
        out.put("model", det != null)
        out.put("delegate", delegateUsed)
        out.put("dets", dets)
        out.put("emb", emb)
        out.put("taught", taughtCounts())
        emit("detections", out.toString())
        if (c.previewEvery > 0 && processed % c.previewEvery == 0L) sendPreview(w, h, c.previewW)
    }

    /** Each hand's crop: its embedding saved when teaching that hand, and the nearest taught
     *  labels. Skipped while nothing is taught or being taught. */
    private fun embedRois(regions: List<Roi>, w: Int, h: Int): JSONArray {
        val out = JSONArray()
        if (teachLeft > 0 && SystemClock.elapsedRealtime() > teachUntil) {
            status("teach $teachLabel: stopped with $teachGot (keep that hand in the camera's view)")
            teachLeft = 0
            if (teachGot > 0) saveExamples()
        }
        if (examples.isEmpty() && teachLeft == 0) return out
        val e = embedder ?: return out
        for (r in regions) {
            val src = roiRect(r, w, h)
            if (src.width() < 16 || src.height() < 16) continue
            val scale = 224f / max(src.width(), src.height())
            val bmp = toBitmap(src, max(1, (src.width() * scale).roundToInt()), max(1, (src.height() * scale).roundToInt()))
            val res = e.embed(BitmapImageBuilder(bmp).build())
            val v = res.embeddingResult().embeddings().firstOrNull()?.floatEmbedding() ?: continue
            if (teachLeft > 0 && r.id == teachRoi) {
                examples.add(teachLabel to v.copyOf())
                trimLabel(teachLabel)
                teachLeft--
                teachGot++
                if (teachLeft == 0) {
                    saveExamples()
                    status("taught $teachLabel: ${taughtCounts()}")
                } else {
                    status("teaching $teachLabel: $teachGot")
                }
            }
            nearest(v)?.let {
                it.put("roi", r.id)
                out.put(it)
            }
        }
        return out
    }

    /** {"l": best label, "s": its similarity, "l2", "s2": the runner-up}, by each label's best
     *  example (embeddings are L2-normalized, so the dot product is the cosine). */
    private fun nearest(v: FloatArray): JSONObject? {
        if (examples.isEmpty()) return null
        val best = HashMap<String, Float>()
        for ((label, ex) in examples) {
            if (ex.size != v.size) continue
            var d = 0f
            for (i in v.indices) d += v[i] * ex[i]
            if (d > (best[label] ?: -2f)) best[label] = d
        }
        val sorted = best.entries.sortedByDescending { it.value }
        if (sorted.isEmpty()) return null
        val o = JSONObject()
        o.put("l", sorted[0].key)
        o.put("s", sorted[0].value.toDouble())
        if (sorted.size > 1) {
            o.put("l2", sorted[1].key)
            o.put("s2", sorted[1].value.toDouble())
        }
        return o
    }

    private fun trimLabel(label: String) {
        var n = examples.count { it.first == label }
        val it = examples.iterator()
        while (n > MAX_PER_LABEL && it.hasNext()) {
            if (it.next().first == label) {
                it.remove()
                n--
            }
        }
    }

    private fun taughtCounts(): JSONObject {
        val o = JSONObject()
        for ((label, _) in examples) o.put(label, o.optInt(label, 0) + 1)
        return o
    }

    private fun roiRect(r: Roi, w: Int, h: Int): Rect {
        val l = (r.x * w).toInt().coerceIn(0, w - 1)
        val t = (r.y * h).toInt().coerceIn(0, h - 1)
        val rr = ((r.x + r.w) * w).toInt().coerceIn(l + 1, w)
        val b = ((r.y + r.h) * h).toInt().coerceIn(t + 1, h)
        return Rect(l, t, rr, b)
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

    // ------------------------------------------------------------------ models (detection thread)

    private fun safeEnsureModels(c: Config) {
        try {
            ensureDetector(c)
        } catch (e: Throwable) {
            detector = null
            detectorKey = ""
            delegateUsed = "-"
            status("error: detector: ${e.message}")
        }
        if (embedder == null && !embedFailed) {
            try {
                ensureEmbedder()
            } catch (e: Throwable) {
                embedFailed = true
                status("error: embedder: ${e.message}")
            }
        }
        if (!examplesLoaded) loadExamples()
    }

    private fun modelBuffer(name: String): ByteBuffer {
        val a = activity ?: throw IllegalStateException("no activity")
        // Read the model into memory: works whether or not the APK compressed the asset.
        val bytes = a.assets.open(name).use { it.readBytes() }
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buf.put(bytes)
        buf.rewind()
        return buf
    }

    private fun ensureDetector(c: Config) {
        val key = "${c.model}|${c.score}|${c.maxResults}|${c.delegate}"
        if (detector != null && key == detectorKey) return
        try { detector?.close() } catch (_: Exception) {}
        detector = null
        val a = activity ?: throw IllegalStateException("no activity")
        val gpu = c.delegate == "gpu"
        fun build(useGpu: Boolean): ObjectDetector {
            val base = BaseOptions.builder()
                .setModelAssetBuffer(modelBuffer(if (useGpu) GPU_MODEL else c.model))
                .setDelegate(if (useGpu) Delegate.GPU else Delegate.CPU)
                .build()
            val opts = ObjectDetector.ObjectDetectorOptions.builder()
                .setBaseOptions(base)
                .setRunningMode(RunningMode.IMAGE)
                .setScoreThreshold(c.score)
                .setMaxResults(c.maxResults)
                .build()
            return ObjectDetector.createFromOptions(a, opts)
        }
        detector = try {
            build(gpu).also { delegateUsed = if (gpu) "gpu" else "cpu" }
        } catch (e: Throwable) {
            if (!gpu) throw e
            status("error: GPU detector failed (${e.message}); using the CPU")
            build(false).also { delegateUsed = "cpu (gpu failed)" }
        }
        detectorKey = key
        status("detector ready: ${c.model} on $delegateUsed (score >= ${c.score})")
    }

    private fun ensureEmbedder() {
        val a = activity ?: throw IllegalStateException("no activity")
        val base = BaseOptions.builder()
            .setModelAssetBuffer(modelBuffer(EMBED_MODEL))
            .setDelegate(Delegate.CPU)
            .build()
        val opts = ImageEmbedder.ImageEmbedderOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.IMAGE)
            .setL2Normalize(true)
            .setQuantize(false)
            .build()
        embedder = ImageEmbedder.createFromOptions(a, opts)
        status("embedder ready: $EMBED_MODEL")
    }

    private fun loadExamples() {
        examplesLoaded = true
        val f = File(activity?.filesDir ?: return, TAUGHT_FILE)
        if (!f.exists()) return
        try {
            DataInputStream(f.inputStream().buffered()).use { s ->
                val n = s.readInt()
                repeat(n) {
                    val label = s.readUTF()
                    val dim = s.readInt()
                    val v = FloatArray(dim) { s.readFloat() }
                    examples.add(label to v)
                }
            }
            status("loaded taught examples: ${taughtCounts()}")
        } catch (e: Exception) {
            examples.clear()
            status("error: reading $TAUGHT_FILE: ${e.message}")
        }
    }

    private fun saveExamples() {
        val f = File(activity?.filesDir ?: return, TAUGHT_FILE)
        try {
            DataOutputStream(f.outputStream().buffered()).use { s ->
                s.writeInt(examples.size)
                for ((label, v) in examples) {
                    s.writeUTF(label)
                    s.writeInt(v.size)
                    for (x in v) s.writeFloat(x)
                }
            }
        } catch (e: Exception) {
            status("error: saving $TAUGHT_FILE: ${e.message}")
        }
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
