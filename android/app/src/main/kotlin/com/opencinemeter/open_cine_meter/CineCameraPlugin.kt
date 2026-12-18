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
import android.hardware.camera2.params.ColorSpaceTransform
import android.hardware.camera2.params.MeteringRectangle
import android.media.Image
import android.media.ImageReader
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.util.Size
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.WindowManager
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
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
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
    private var isLegacyHardware: Boolean = false
    private var sensorOrientation: Int = 90
    private var isFrontFacing: Boolean = false

    private data class PhysicalCameraCalibration(
        val colorMatrix1: List<Double>?,
        val colorMatrix2: List<Double>?,
        val calibMatrix1: List<Double>?,
        val calibMatrix2: List<Double>?,
        val refIlluminant1: Int?,
        val refIlluminant2: Int?,
        val defaultAperture: Double?,
    )

    // Cached DNG calibration metadata for exact CCT/Duv calculation in Dart.
    private var logicalCalibration: PhysicalCameraCalibration? = null
    private var physicalCalibrations: Map<String, PhysicalCameraCalibration> = emptyMap()
    @Volatile private var lastDiagnosticLog: String = ""
    @Volatile private var pendingDiagnosticLogs: Int = 0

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
                pendingDiagnosticLogs = 2
                backgroundHandler?.post { applyRepeatingRequest() }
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
                backgroundHandler?.post { applyRepeatingRequest() }
                result.success(null)
            }
            "clearSpotPoint" -> {
                spotX = 0.5
                spotY = 0.5
                spotActive = false
                backgroundHandler?.post { applyRepeatingRequest() }
                result.success(null)
            }
            "captureSnapshot" -> {
                result.success(captureSnapshotToDisk())
            }
            "getDocumentsPath" -> {
                result.success(applicationContext.filesDir.absolutePath)
            }
            "setKeepScreenOn" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                activity?.runOnUiThread {
                    val window = activity?.window
                    if (enabled) {
                        window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(null)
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

    private fun extractColorMatrix(transform: ColorSpaceTransform?): List<Double>? {
        if (transform == null) return null
        val values = ArrayList<Double>(9)
        for (r in 0 until 3) {
            for (c in 0 until 3) {
                values.add(transform.getElement(c, r).toDouble())
            }
        }
        return values
    }

    private fun extractCalibration(chars: CameraCharacteristics): PhysicalCameraCalibration {
        return PhysicalCameraCalibration(
            colorMatrix1 = extractColorMatrix(chars.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM1)),
            colorMatrix2 = extractColorMatrix(chars.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM2)),
            calibMatrix1 = extractColorMatrix(chars.get(CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM1)),
            calibMatrix2 = extractColorMatrix(chars.get(CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM2)),
            refIlluminant1 = chars.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT1),
            refIlluminant2 = chars.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT2)
                ?.toInt()
                ?.and(0xFF),
            defaultAperture = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)
                ?.firstOrNull()
                ?.toDouble(),
        )
    }

    private fun aeStateName(state: Int?): String {
        return when (state) {
            CaptureResult.CONTROL_AE_STATE_INACTIVE -> "INACTIVE"
            CaptureResult.CONTROL_AE_STATE_SEARCHING -> "SEARCHING"
            CaptureResult.CONTROL_AE_STATE_CONVERGED -> "CONVERGED"
            CaptureResult.CONTROL_AE_STATE_LOCKED -> "LOCKED"
            CaptureResult.CONTROL_AE_STATE_FLASH_REQUIRED -> "FLASH_REQ"
            CaptureResult.CONTROL_AE_STATE_PRECAPTURE -> "PRECAPTURE"
            else -> "UNKNOWN"
        }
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
        isLegacyHardware = chars.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL) ==
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY
        sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        isFrontFacing = chars.get(CameraCharacteristics.LENS_FACING) ==
            CameraCharacteristics.LENS_FACING_FRONT

        logicalCalibration = extractCalibration(chars)
        val physMap = mutableMapOf<String, PhysicalCameraCalibration>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            for (physId in chars.physicalCameraIds) {
                try {
                    val physChars = manager.getCameraCharacteristics(physId)
                    physMap[physId] = extractCalibration(physChars)
                } catch (_: Exception) {
                }
            }
        }
        physicalCalibrations = physMap
        pendingDiagnosticLogs = 3

        configureZoomMetadata(chars)

        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val outputSizes = map?.getOutputSizes(SurfaceTexture::class.java)
        previewSize = outputSizes
            ?.filter { it.width <= 1920 && it.height <= 1080 }
            ?.maxByOrNull { it.width * it.height }
            ?: Size(1280, 720)

        val replied = AtomicBoolean(false)
        fun replyOnce(payload: Map<String, Any>) {
            if (replied.compareAndSet(false, true)) {
                mainHandler.post { result.success(payload) }
            }
        }

        try {
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        cameraDevice = camera
                        createCaptureSessionInternal()
                        replyOnce(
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

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        cameraDevice = null
                        replyOnce(
                            mapOf(
                                "authorized" to false,
                                "simulator" to false,
                                "availableZooms" to listOf(1.0),
                                "minZoom" to 1.0,
                                "maxZoom" to 1.0,
                                "deviceModel" to Build.MODEL,
                                "error" to "Camera disconnected"
                            )
                        )
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        cameraDevice = null
                        replyOnce(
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
                },
                backgroundHandler
            )
        } catch (e: Exception) {
            replyOnce(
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
            backgroundHandler?.post { createCaptureSessionInternal() }
        }
    }

    internal fun onSurfaceAvailable(textureView: TextureView, width: Int, height: Int) {
        activeTextureView = textureView
        configureTransform(textureView, width, height)
        backgroundHandler?.post { createCaptureSessionInternal() }
    }

    private fun configureTransform(textureView: TextureView, viewWidth: Int, viewHeight: Int) {
        if (viewWidth == 0 || viewHeight == 0) return
        val matrix = Matrix()
        val viewRect = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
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
    private fun createCaptureSessionInternal() {
        val device = cameraDevice ?: return
        val textureView = activeTextureView ?: return
        val surfaceTexture = textureView.surfaceTexture ?: return

        try {
            captureSession?.close()
        } catch (_: Exception) {
        }
        captureSession = null

        try {
            imageReader?.close()
        } catch (_: Exception) {
        }
        imageReader = null

        surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
        val previewSurface = Surface(surfaceTexture)
        val targets = mutableListOf(previewSurface)

        if (isLegacyHardware) {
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
            targets.add(reader.surface)
        }

        try {
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                for (surface in targets) {
                    addTarget(surface)
                }
                set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                // On LEGACY devices without AWB gains, lock AWB to Daylight (5500K)
                // so pixel chromaticity retains true colour shifts instead of grey-world AWB.
                set(
                    CaptureRequest.CONTROL_AWB_MODE,
                    if (isLegacyHardware) {
                        CaptureRequest.CONTROL_AWB_MODE_DAYLIGHT
                    } else {
                        CaptureRequest.CONTROL_AWB_MODE_AUTO
                    }
                )
                set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                set(
                    CaptureRequest.CONTROL_AF_MODE,
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
                )
            }
            previewBuilder = builder

            device.createCaptureSession(
                targets,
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

    private fun portraitToSensorCoords(normX: Double, normY: Double): Pair<Double, Double> {
        val px = if (isFrontFacing) 1.0 - normX else normX
        val py = normY
        return when (sensorOrientation) {
            90 -> Pair(py, 1.0 - px)
            270 -> Pair(1.0 - py, px)
            180 -> Pair(1.0 - px, 1.0 - py)
            else -> Pair(px, py)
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
            if (activeArray != null) {
                val (sx, sy) = portraitToSensorCoords(spotX, spotY)
                val cropW = (activeArray.width() / max(1.0, currentZoom)).toInt()
                val cropH = (activeArray.height() / max(1.0, currentZoom)).toInt()
                val cropLeft = (activeArray.width() - cropW) / 2
                val cropTop = (activeArray.height() - cropH) / 2

                val cx = (cropLeft + sx * cropW).toInt().coerceIn(0, activeArray.width() - 1)
                val cy = (cropTop + sy * cropH).toInt().coerceIn(0, activeArray.height() - 1)
                val half = max(48, min(cropW, cropH) / 10)
                val rect = Rect(
                    (cx - half).coerceAtLeast(0),
                    (cy - half).coerceAtLeast(0),
                    (cx + half).coerceAtMost(activeArray.width()),
                    (cy + half).coerceAtMost(activeArray.height())
                )
                val regions = arrayOf(MeteringRectangle(rect, MeteringRectangle.METERING_WEIGHT_MAX))

                val maxAe = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
                if (maxAe > 0) {
                    builder.set(CaptureRequest.CONTROL_AE_REGIONS, regions)
                }
                val maxAwb = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AWB) ?: 0
                if (maxAwb > 0) {
                    builder.set(CaptureRequest.CONTROL_AWB_REGIONS, regions)
                }
            }
        } else {
            builder.set(CaptureRequest.CONTROL_AE_REGIONS, null)
            builder.set(CaptureRequest.CONTROL_AWB_REGIONS, null)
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

            val activePhysicalId: String? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                result.get(CaptureResult.LOGICAL_MULTI_CAMERA_ACTIVE_PHYSICAL_ID)
            } else {
                null
            }
            val activeCal = activePhysicalId?.let { physicalCalibrations[it] } ?: logicalCalibration
            val dngCal = if (activeCal?.colorMatrix1 != null) activeCal else logicalCalibration

            val aperture = result.get(CaptureResult.LENS_APERTURE)?.toDouble()
                ?: activeCal?.defaultAperture
                ?: logicalCalibration?.defaultAperture
                ?: 1.8

            val exposureNs = result.get(CaptureResult.SENSOR_EXPOSURE_TIME) ?: 16_666_667L
            val exposureSeconds = max(1e-6, exposureNs / 1_000_000_000.0)
            val iso = (result.get(CaptureResult.SENSOR_SENSITIVITY) ?: 100).toDouble()
            val postRawBoost = result.get(CaptureResult.CONTROL_POST_RAW_SENSITIVITY_BOOST) ?: 100
            val aeState = aeStateName(result.get(CaptureResult.CONTROL_AE_STATE))
            val compIdx = result.get(CaptureResult.CONTROL_AE_EXPOSURE_COMPENSATION) ?: 0
            val compStep = chars?.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toDouble()
                ?: 0.0
            val exposureCompEv = compIdx * compStep
            val activeCameraLabel = if (activePhysicalId != null) {
                "cam$activeCameraId/phys$activePhysicalId"
            } else {
                "cam${activeCameraId ?: "?"}"
            }

            val gains = result.get(CaptureResult.COLOR_CORRECTION_GAINS)
            val payload = mutableMapOf<String, Any>(
                "aperture" to aperture,
                "exposureSeconds" to exposureSeconds,
                "iso" to iso,
                "postRawBoost" to postRawBoost,
                "physicalCameraId" to activeCameraLabel,
                "aeState" to aeState,
                "exposureCompEv" to exposureCompEv,
                "zoomFactor" to currentZoom,
                "minZoom" to minZoom,
                "maxZoom" to maxZoom,
                "availableZooms" to availableZooms,
                "timestampMs" to now
            )

            if (gains != null && gains.red > 0.05f && gains.blue > 0.05f && !isLegacyHardware) {
                payload["source"] = "androidCamera2"
                payload["rGain"] = gains.red.toDouble()
                payload["gEvenGain"] = gains.greenEven.toDouble()
                payload["gOddGain"] = gains.greenOdd.toDouble()
                payload["bGain"] = gains.blue.toDouble()

                dngCal?.colorMatrix1?.let { payload["colorMatrix1"] = it }
                dngCal?.colorMatrix2?.let { payload["colorMatrix2"] = it }
                dngCal?.calibMatrix1?.let { payload["calibrationMatrix1"] = it }
                dngCal?.calibMatrix2?.let { payload["calibrationMatrix2"] = it }
                dngCal?.refIlluminant1?.let { payload["refIlluminant1"] = it }
                dngCal?.refIlluminant2?.let { payload["refIlluminant2"] = it }

                extractColorMatrix(result.get(CaptureResult.COLOR_CORRECTION_TRANSFORM))?.let {
                    payload["colorTransform"] = it
                }
            } else {
                val rgb = synchronized(pixelLock) { latestPixelRgb } ?: Triple(1.0, 1.0, 1.0)
                payload["source"] = "androidPixelFallback"
                payload["linR"] = rgb.first
                payload["linG"] = rgb.second
                payload["linB"] = rgb.third
            }

            val diagLine = String.format(
                Locale.US,
                "cam=%s zoom=%.2f f=%.2f expNs=%d (1/%.0fs) iso=%.0f boost=%d ae=%s compEv=%.2f gains=[%.2f,%.2f,%.2f,%.2f] hasDng=%b",
                activeCameraLabel,
                currentZoom,
                aperture,
                exposureNs,
                1.0 / exposureSeconds,
                iso,
                postRawBoost,
                aeState,
                exposureCompEv,
                gains?.red?.toDouble() ?: 0.0,
                gains?.greenEven?.toDouble() ?: 0.0,
                gains?.greenOdd?.toDouble() ?: 0.0,
                gains?.blue?.toDouble() ?: 0.0,
                dngCal?.colorMatrix1 != null
            )
            lastDiagnosticLog = diagLine
            if (pendingDiagnosticLogs > 0 &&
                (aeState == "CONVERGED" || aeState == "LOCKED" || pendingDiagnosticLogs == 3)
            ) {
                pendingDiagnosticLogs -= 1
                Log.i("OpenCineMeter", diagLine)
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

        val (sx, sy) = portraitToSensorCoords(normX, normY)
        val cx = (sx * w).toInt().coerceIn(8, w - 9)
        val cy = (sy * h).toInt().coerceIn(8, h - 9)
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
        if (lastDiagnosticLog.isNotEmpty()) {
            Log.i("OpenCineMeter", "SNAPSHOT $lastDiagnosticLog")
        }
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
