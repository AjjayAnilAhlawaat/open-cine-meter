package com.opencinemeter.open_cine_meter

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.MeteringRectangle
import android.media.Image
import android.media.ImageReader
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import android.util.Size
import android.view.Surface
import android.view.TextureView
import android.view.View
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

class CineCameraPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {

    private lateinit var applicationContext: Context
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null

    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var backgroundThread: HandlerThread? = null
    private var backgroundHandler: Handler? = null

    private var cameraManager: CameraManager? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var imageReader: ImageReader? = null
    private var activeTextureView: TextureView? = null
    private var previewSize: Size = Size(1280, 720)

    private var activeCameraId: String? = null
    private var activeCharacteristics: CameraCharacteristics? = null
    private var currentFacing: String = "back"
    private var currentZoom: Double = 1.0
    private var minZoom: Double = 1.0
    private var maxZoom: Double = 4.0
    private var availableZooms: List<Double> = listOf(1.0)
    private var spotX: Double = 0.5
    private var spotY: Double = 0.5
    private var spotActive: Boolean = false

    private var lastEmitMs: Long = 0L
    private val pixelLock = Any()
    private var latestPixelRgb: Triple<Double, Double, Double>? = null

    private var pendingStartResult: MethodChannel.Result? = null
    private var pendingFacing: String = "back"

    companion object {
        private const val CAMERA_PERMISSION_REQUEST_CODE = 4201
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        cameraManager = applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

        methodChannel = MethodChannel(binding.binaryMessenger, "open_cine_meter/methods")
        methodChannel.setMethodCallHandler(this)

        eventChannel = EventChannel(binding.binaryMessenger, "open_cine_meter/telemetry")
        eventChannel.setStreamHandler(this)

        binding.platformViewRegistry.registerViewFactory(
            "open_cine_meter/camera_preview",
            CinePreviewFactory(this)
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        stopCameraInternal()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startCamera" -> {
                val facing = call.argument<String>("facing") ?: "back"
                handleStartCamera(facing, result)
            }
            "stopCamera" -> {
                stopCameraInternal()
                result.success(null)
            }
            "setZoom" -> {
                val requested = call.argument<Number>("zoomFactor")?.toDouble() ?: 1.0
                currentZoom = requested.coerceIn(minZoom, maxZoom)
                applyRepeatingRequest()
                result.success(currentZoom)
            }
            "setCameraFacing" -> {
                val facing = call.argument<String>("facing") ?: "back"
                stopCameraInternal()
                handleStartCamera(facing, result)
            }
            "setSpotPoint" -> {
                spotX = (call.argument<Number>("x")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                spotY = (call.argument<Number>("y")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                spotActive = true
                applyRepeatingRequest()
                result.success(null)
            }
            "clearSpotPoint" -> {
                spotX = 0.5
                spotY = 0.5
                spotActive = false
                applyRepeatingRequest()
                result.success(null)
            }
            "captureSnapshot" -> {
                result.success(captureSnapshotToDisk())
            }
            "getDocumentsPath" -> {
                result.success(applicationContext.filesDir.absolutePath)
            }
            "openAppSettings" -> {
                val act = activity
                if (act != null) {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", act.packageName, null)
                    )
                    act.startActivity(intent)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleStartCamera(facing: String, result: MethodChannel.Result) {
        currentFacing = facing
        val granted = ContextCompat.checkSelfPermission(
            applicationContext,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED

        if (granted) {
            openCamera(facing, result)
            return
        }

        val act = activity
        if (act == null) {
            result.success(
                mapOf(
                    "authorized" to false,
                    "simulator" to false,
                    "availableZooms" to listOf(1.0),
                    "minZoom" to 1.0,
                    "maxZoom" to 4.0,
                    "deviceModel" to Build.MODEL,
                    "error" to "Camera permission not granted"
                )
            )
            return
        }

        pendingStartResult = result
        pendingFacing = facing
        ActivityCompat.requestPermissions(
            act,
            arrayOf(Manifest.permission.CAMERA),
            CAMERA_PERMISSION_REQUEST_CODE
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != CAMERA_PERMISSION_REQUEST_CODE) return false
        val pending = pendingStartResult ?: return true
        pendingStartResult = null
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            openCamera(pendingFacing, pending)
        } else {
            pending.success(
                mapOf(
                    "authorized" to false,
                    "simulator" to false,
                    "availableZooms" to listOf(1.0),
                    "minZoom" to 1.0,
                    "maxZoom" to 4.0,
                    "deviceModel" to Build.MODEL,
                    "error" to "Camera permission denied"
                )
            )
        }
        return true
    }

    private fun startBackgroundThread() {
        if (backgroundThread != null) return
        val thread = HandlerThread("OpenCineMeterCamera").apply { start() }
        backgroundThread = thread
        backgroundHandler = Handler(thread.looper)
    }

    private fun stopBackgroundThread() {
        backgroundThread?.quitSafely()
        try {
            backgroundThread?.join(500)
        } catch (_: InterruptedException) {
        }
        backgroundThread = null
        backgroundHandler = null
    }

    private fun selectCameraId(facing: String): String? {
        val manager = cameraManager ?: return null
        val targetLens = if (facing == "front") {
            CameraCharacteristics.LENS_FACING_FRONT
        } else {
            CameraCharacteristics.LENS_FACING_BACK
        }
        for (id in manager.cameraIdList) {
            val chars = manager.getCameraCharacteristics(id)
            if (chars.get(CameraCharacteristics.LENS_FACING) == targetLens) {
                return id
            }
        }
        return manager.cameraIdList.firstOrNull()
    }

    @SuppressLint("MissingPermission")
    private fun openCamera(facing: String, result: MethodChannel.Result) {
        startBackgroundThread()
        val manager = cameraManager
        val cameraId = selectCameraId(facing)
        if (manager == null || cameraId == null) {
            result.success(
                mapOf(
                    "authorized" to false,
                    "simulator" to false,
                    "availableZooms" to listOf(1.0),
                    "minZoom" to 1.0,
                    "maxZoom" to 1.0,
                    "deviceModel" to Build.MODEL,
                    "error" to "No camera sensor available"
                )
            )
            return
        }

        val chars = manager.getCameraCharacteristics(cameraId)
        activeCameraId = cameraId
        activeCharacteristics = chars
        configureZoomMetadata(chars)

        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val outputSizes = map?.getOutputSizes(SurfaceTexture::class.java)
        previewSize = outputSizes
            ?.filter { it.width <= 1920 && it.height <= 1080 }
            ?.maxByOrNull { it.width * it.height }
            ?: Size(1280, 720)

        try {
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        cameraDevice = camera
                        createCaptureSession()
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "authorized" to true,
                                    "simulator" to false,
                                    "availableZooms" to availableZooms,
                                    "minZoom" to minZoom,
                                    "maxZoom" to maxZoom,
                                    "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}"
                                )
                            )
                        }
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        cameraDevice = null
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        cameraDevice = null
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "authorized" to false,
                                    "simulator" to false,
                                    "availableZooms" to listOf(1.0),
                                    "minZoom" to 1.0,
                                    "maxZoom" to 1.0,
                                    "deviceModel" to Build.MODEL,
                                    "error" to "Camera2 error code $error"
                                )
                            )
                        }
                    }
                },
                backgroundHandler
            )
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "authorized" to false,
                    "simulator" to false,
                    "availableZooms" to listOf(1.0),
                    "minZoom" to 1.0,
                    "maxZoom" to 1.0,
                    "deviceModel" to Build.MODEL,
                    "error" to (e.message ?: "Failed to open camera")
                )
            )
        }
    }

    private fun configureZoomMetadata(chars: CameraCharacteristics) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val range = chars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
            if (range != null) {
                minZoom = range.lower.toDouble()
                maxZoom = min(10.0, range.upper.toDouble())
            } else {
                minZoom = 1.0
                maxZoom = (chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4f)
                    .toDouble()
                    .coerceIn(1.0, 10.0)
            }
        } else {
            minZoom = 1.0
            maxZoom = (chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4f)
                .toDouble()
                .coerceIn(1.0, 10.0)
        }

        val presets = mutableListOf<Double>()
        if (minZoom <= 0.65) presets.add(0.5)
        presets.add(1.0)
        if (maxZoom >= 2.0) presets.add(2.0)
        if (maxZoom >= 3.0) presets.add(3.0)
        availableZooms = presets.distinct().sorted()
        currentZoom = 1.0.coerceIn(minZoom, maxZoom)
    }

    internal fun attachTextureView(textureView: TextureView) {
        activeTextureView = textureView
        if (textureView.isAvailable) {
            configureTransform(textureView, textureView.width, textureView.height)
            createCaptureSession()
        }
    }

    internal fun onSurfaceAvailable(textureView: TextureView, width: Int, height: Int) {
        activeTextureView = textureView
        configureTransform(textureView, width, height)
        createCaptureSession()
    }

    private fun configureTransform(textureView: TextureView, viewWidth: Int, viewHeight: Int) {
        if (viewWidth == 0 || viewHeight == 0) return
        val matrix = Matrix()
        val viewRect = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
        // Camera sensor output in portrait uses swapped dimensions.
        val bufferRect = RectF(0f, 0f, previewSize.height.toFloat(), previewSize.width.toFloat())
        val centerX = viewRect.centerX()
        val centerY = viewRect.centerY()
        bufferRect.offset(centerX - bufferRect.centerX(), centerY - bufferRect.centerY())
        matrix.setRectToRect(viewRect, bufferRect, Matrix.ScaleToFit.FILL)
        val scale = max(
            viewHeight.toFloat() / previewSize.width.toFloat(),
            viewWidth.toFloat() / previewSize.height.toFloat()
        )
        matrix.postScale(scale, scale, centerX, centerY)
        textureView.setTransform(matrix)
    }

    @Suppress("DEPRECATION")
    private fun createCaptureSession() {
        val device = cameraDevice ?: return
        val textureView = activeTextureView ?: return
        val surfaceTexture = textureView.surfaceTexture ?: return

        surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
        val previewSurface = Surface(surfaceTexture)

        imageReader?.close()
        val reader = ImageReader.newInstance(160, 120, ImageFormat.YUV_420_888, 2)
        reader.setOnImageAvailableListener({ r ->
            val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                val avgRgb = sampleYuvSpotToLinearRgb(image, spotX, spotY)
                synchronized(pixelLock) {
                    latestPixelRgb = avgRgb
                }
            } finally {
                image.close()
            }
        }, backgroundHandler)
        imageReader = reader

        try {
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(previewSurface)
                addTarget(reader.surface)
                set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_AUTO)
                set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                set(
                    CaptureRequest.CONTROL_AF_MODE,
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
                )
            }
            previewBuilder = builder

            device.createCaptureSession(
                listOf(previewSurface, reader.surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        captureSession = session
                        applyRepeatingRequest()
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {}
                },
                backgroundHandler
            )
        } catch (_: Exception) {
        }
    }

    private fun applyRepeatingRequest() {
        val session = captureSession ?: return
        val builder = previewBuilder ?: return
        val chars = activeCharacteristics

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, currentZoom.toFloat())
        } else if (chars != null) {
            val activeArray = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            if (activeArray != null && currentZoom > 1.0) {
                val cropW = (activeArray.width() / currentZoom).toInt()
                val cropH = (activeArray.height() / currentZoom).toInt()
                val left = (activeArray.width() - cropW) / 2
                val top = (activeArray.height() - cropH) / 2
                builder.set(
                    CaptureRequest.SCALER_CROP_REGION,
                    Rect(left, top, left + cropW, top + cropH)
                )
            } else if (activeArray != null) {
                builder.set(CaptureRequest.SCALER_CROP_REGION, activeArray)
            }
        }

        if (spotActive && chars != null) {
            val activeArray = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            val maxAeRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
            if (activeArray != null && maxAeRegions > 0) {
                val cx = (spotX * activeArray.width()).toInt().coerceIn(0, activeArray.width() - 1)
                val cy = (spotY * activeArray.height()).toInt().coerceIn(0, activeArray.height() - 1)
                val half = max(60, min(activeArray.width(), activeArray.height()) / 10)
                val rect = Rect(
                    (cx - half).coerceAtLeast(0),
                    (cy - half).coerceAtLeast(0),
                    (cx + half).coerceAtMost(activeArray.width()),
                    (cy + half).coerceAtMost(activeArray.height())
                )
                builder.set(
                    CaptureRequest.CONTROL_AE_REGIONS,
                    arrayOf(MeteringRectangle(rect, MeteringRectangle.METERING_WEIGHT_MAX))
                )
            }
        } else {
            builder.set(CaptureRequest.CONTROL_AE_REGIONS, null)
        }

        try {
            session.setRepeatingRequest(builder.build(), captureCallback, backgroundHandler)
        } catch (_: Exception) {
        }
    }

    private val captureCallback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult
        ) {
            val now = System.currentTimeMillis()
            if (now - lastEmitMs < 66L) return
            lastEmitMs = now

            val sink = eventSink ?: return
            val chars = activeCharacteristics

            val aperture = result.get(CaptureResult.LENS_APERTURE)?.toDouble()
                ?: chars?.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)
                    ?.firstOrNull()?.toDouble()
                ?: 1.8

            val exposureNs = result.get(CaptureResult.SENSOR_EXPOSURE_TIME) ?: 16_666_667L
            val exposureSeconds = max(1e-6, exposureNs / 1_000_000_000.0)
            val iso = (result.get(CaptureResult.SENSOR_SENSITIVITY) ?: 100).toDouble()

            val gains = result.get(CaptureResult.COLOR_CORRECTION_GAINS)
            val payload = mutableMapOf<String, Any>(
                "aperture" to aperture,
                "exposureSeconds" to exposureSeconds,
                "iso" to iso,
                "zoomFactor" to currentZoom,
                "minZoom" to minZoom,
                "maxZoom" to maxZoom,
                "availableZooms" to availableZooms,
                "timestampMs" to now
            )

            if (gains != null && gains.red > 0.05f && gains.blue > 0.05f) {
                payload["source"] = "androidCamera2"
                payload["rGain"] = gains.red.toDouble()
                payload["gEvenGain"] = gains.greenEven.toDouble()
                payload["gOddGain"] = gains.greenOdd.toDouble()
                payload["bGain"] = gains.blue.toDouble()

                val transform = result.get(CaptureResult.COLOR_CORRECTION_TRANSFORM)
                if (transform != null) {
                    val m = mutableListOf<Double>()
                    for (r in 0 until 3) {
                        for (c in 0 until 3) {
                            m.add(transform.getElement(c, r).toDouble())
                        }
                    }
                    payload["colorTransform"] = m
                }
            } else {
                val rgb = synchronized(pixelLock) { latestPixelRgb } ?: Triple(1.0, 1.0, 1.0)
                payload["source"] = "androidPixelFallback"
                payload["linR"] = rgb.first
                payload["linG"] = rgb.second
                payload["linB"] = rgb.third
            }

            mainHandler.post {
                sink.success(payload)
            }
        }
    }

    private fun sampleYuvSpotToLinearRgb(
        image: Image,
        normX: Double,
        normY: Double
    ): Triple<Double, Double, Double> {
        val w = image.width
        val h = image.height
        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        val cx = (normX * w).toInt().coerceIn(8, w - 9)
        val cy = (normY * h).toInt().coerceIn(8, h - 9)
        val radius = max(6, min(w, h) / 10)

        var rSum = 0.0
        var gSum = 0.0
        var bSum = 0.0
        var count = 0

        for (py in (cy - radius)..(cy + radius) step 2) {
            for (px in (cx - radius)..(cx + radius) step 2) {
                val yIdx = py * yPlane.rowStride + px * yPlane.pixelStride
                val uvX = px / 2
                val uvY = py / 2
                val uIdx = uvY * uPlane.rowStride + uvX * uPlane.pixelStride
                val vIdx = uvY * vPlane.rowStride + uvX * vPlane.pixelStride

                val yVal = (yBuf.get(yIdx).toInt() and 0xFF) - 16.0
                val uVal = (uBuf.get(uIdx).toInt() and 0xFF) - 128.0
                val vVal = (vBuf.get(vIdx).toInt() and 0xFF) - 128.0

                val rSrgb = ((1.164 * yVal + 1.596 * vVal) / 255.0).coerceIn(0.0, 1.0)
                val gSrgb = ((1.164 * yVal - 0.392 * uVal - 0.813 * vVal) / 255.0).coerceIn(0.0, 1.0)
                val bSrgb = ((1.164 * yVal + 2.017 * uVal) / 255.0).coerceIn(0.0, 1.0)

                rSum += rSrgb.pow(2.2)
                gSum += gSrgb.pow(2.2)
                bSum += bSrgb.pow(2.2)
                count++
            }
        }

        if (count == 0) return Triple(1.0, 1.0, 1.0)
        return Triple(
            max(0.001, rSum / count),
            max(0.001, gSum / count),
            max(0.001, bSum / count)
        )
    }

    private fun captureSnapshotToDisk(): String? {
        val textureView = activeTextureView ?: return null
        val bmp = textureView.bitmap ?: return null
        val maxDim = max(bmp.width, bmp.height)
        val scaled = if (maxDim > 720) {
            val ratio = 720.0 / maxDim
            Bitmap.createScaledBitmap(
                bmp,
                (bmp.width * ratio).toInt().coerceAtLeast(1),
                (bmp.height * ratio).toInt().coerceAtLeast(1),
                true
            )
        } else {
            bmp
        }

        return try {
            val dir = File(applicationContext.filesDir, "snapshots")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, "${UUID.randomUUID()}.jpg")
            FileOutputStream(file).use { out ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
            }
            file.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun stopCameraInternal() {
        try {
            captureSession?.close()
        } catch (_: Exception) {
        }
        captureSession = null
        try {
            cameraDevice?.close()
        } catch (_: Exception) {
        }
        cameraDevice = null
        try {
            imageReader?.close()
        } catch (_: Exception) {
        }
        imageReader = null
        stopBackgroundThread()
    }
}

private class CinePreviewFactory(
    private val plugin: CineCameraPlugin
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return CinePreviewPlatformView(context, plugin)
    }
}

private class CinePreviewPlatformView(
    context: Context,
    private val plugin: CineCameraPlugin
) : PlatformView {

    private val textureView: TextureView = TextureView(context).apply {
        surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(
                surface: SurfaceTexture,
                width: Int,
                height: Int
            ) {
                plugin.onSurfaceAvailable(this@apply, width, height)
            }

            override fun onSurfaceTextureSizeChanged(
                surface: SurfaceTexture,
                width: Int,
                height: Int
            ) {
                plugin.onSurfaceAvailable(this@apply, width, height)
            }

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean = true

            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {}
        }
    }

    init {
        plugin.attachTextureView(textureView)
    }

    override fun getView(): View = textureView

    override fun dispose() {}
}
