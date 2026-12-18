import AVFoundation
import CoreImage
import Flutter
import UIKit

final class CineCameraPreviewView: NSObject, FlutterPlatformView {
  private let containerView: PreviewContainerView

  init(frame: CGRect, session: AVCaptureSession?, onLayerReady: (AVCaptureVideoPreviewLayer) -> Void) {
    self.containerView = PreviewContainerView(frame: frame, session: session, onLayerReady: onLayerReady)
    super.init()
  }

  func view() -> UIView {
    return containerView
  }
}

private final class PreviewContainerView: UIView {
  private var previewLayer: AVCaptureVideoPreviewLayer?

  init(
    frame: CGRect,
    session: AVCaptureSession?,
    onLayerReady: (AVCaptureVideoPreviewLayer) -> Void
  ) {
    super.init(frame: frame)
    backgroundColor = .black
    if let session = session {
      let layer = AVCaptureVideoPreviewLayer(session: session)
      layer.videoGravity = .resizeAspectFill
      layer.frame = bounds
      self.layer.addSublayer(layer)
      self.previewLayer = layer
      onLayerReady(layer)
    }
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    previewLayer?.frame = bounds
    if let connection = previewLayer?.connection, connection.isVideoOrientationSupported {
      connection.videoOrientation = .portrait
    }
  }
}

final class CineCameraPreviewFactory: NSObject, FlutterPlatformViewFactory {
  private weak var plugin: CineCameraPlugin?

  init(plugin: CineCameraPlugin) {
    self.plugin = plugin
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return CineCameraPreviewView(frame: frame, session: plugin?.captureSession) { [weak plugin] layer in
      plugin?.activePreviewLayer = layer
    }
  }
}

final class CineCameraPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, AVCaptureVideoDataOutputSampleBufferDelegate {
  private var eventSink: FlutterEventSink?
  private let sessionQueue = DispatchQueue(label: "com.opencinemeter.session")
  private let videoQueue = DispatchQueue(label: "com.opencinemeter.video")
  private let ciContext = CIContext()

  fileprivate let captureSession = AVCaptureSession()
  fileprivate weak var activePreviewLayer: AVCaptureVideoPreviewLayer?

  private let stateLock = NSLock()
  private var activeDevice: AVCaptureDevice?
  private var activeInput: AVCaptureDeviceInput?
  private var videoOutput: AVCaptureVideoDataOutput?

  private var currentFacing: String = "back"
  private var baseWideZoomFactor: Double = 1.0
  private var currentUiZoom: Double = 1.0
  private var minUiZoom: Double = 1.0
  private var maxUiZoom: Double = 4.0
  private var availableZoomPresets: [Double] = [1.0]
  private var shouldRunSession: Bool = false

  private var lastEmitTime: CFTimeInterval = 0
  private let pixelBufferLock = NSLock()
  private var latestPixelBuffer: CVPixelBuffer?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleInterruptionEnded(_:)),
      name: AVCaptureSession.interruptionEndedNotification,
      object: captureSession
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = CineCameraPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "open_cine_meter/methods",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "open_cine_meter/telemetry",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)

    let factory = CineCameraPreviewFactory(plugin: instance)
    registrar.register(factory, withId: "open_cine_meter/camera_preview")
  }

  @objc private func handleInterruptionEnded(_ notification: Notification) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.stateLock.lock()
      let shouldRun = self.shouldRunSession
      self.stateLock.unlock()
      if shouldRun && !self.captureSession.isRunning {
        self.captureSession.startRunning()
      }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]

    switch call.method {
    case "startCamera":
      let facing = args?["facing"] as? String ?? "back"
      startCamera(facing: facing, result: result)

    case "stopCamera":
      sessionQueue.async { [weak self] in
        guard let self = self else { return }
        self.stateLock.lock()
        self.shouldRunSession = false
        self.stateLock.unlock()
        if self.captureSession.isRunning {
          self.captureSession.stopRunning()
        }
      }
      result(nil)

    case "setZoom":
      let requested = (args?["zoomFactor"] as? NSNumber)?.doubleValue ?? 1.0
      setZoom(uiZoom: requested, result: result)

    case "setCameraFacing":
      let facing = args?["facing"] as? String ?? "back"
      switchCameraFacing(facing: facing, result: result)

    case "setSpotPoint":
      let x = (args?["x"] as? NSNumber)?.doubleValue ?? 0.5
      let y = (args?["y"] as? NSNumber)?.doubleValue ?? 0.5
      setSpotPoint(x: x, y: y, result: result)

    case "clearSpotPoint":
      resetSpotToCenter(result: result)

    case "captureSnapshot":
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let path = self?.captureSnapshotToDisk()
        DispatchQueue.main.async {
          result(path)
        }
      }

    case "getDocumentsPath":
      let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path
      result(path)

    case "setKeepScreenOn":
      let enabled = args?["enabled"] as? Bool ?? false
      DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = enabled
      }
      result(nil)

    case "openAppSettings":
      DispatchQueue.main.async {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
      }
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startCamera(facing: String, result: @escaping FlutterResult) {
    #if targetEnvironment(simulator)
    result([
      "authorized": false,
      "simulator": true,
      "availableZooms": [0.5, 1.0, 2.0, 3.0],
      "minZoom": 0.5,
      "maxZoom": 6.0,
      "deviceModel": UIDevice.current.model
    ])
    return
    #else
    stateLock.lock()
    currentFacing = facing
    stateLock.unlock()

    let status = AVCaptureDevice.authorizationStatus(for: .video)
    switch status {
    case .authorized:
      configureAndStartSession(facing: facing, result: result)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        if granted {
          self?.configureAndStartSession(facing: facing, result: result)
        } else {
          DispatchQueue.main.async {
            result([
              "authorized": false,
              "simulator": false,
              "availableZooms": [1.0],
              "minZoom": 1.0,
              "maxZoom": 4.0,
              "deviceModel": UIDevice.current.model,
              "error": "Camera permission denied"
            ])
          }
        }
      }
    default:
      result([
        "authorized": false,
        "simulator": false,
        "availableZooms": [1.0],
        "minZoom": 1.0,
        "maxZoom": 4.0,
        "deviceModel": UIDevice.current.model,
        "error": "Camera permission denied in iOS Settings"
      ])
    }
    #endif
  }

  private func switchCameraFacing(facing: String, result: @escaping FlutterResult) {
    #if targetEnvironment(simulator)
    result([
      "authorized": false,
      "simulator": true,
      "availableZooms": [1.0],
      "minZoom": 1.0,
      "maxZoom": 4.0,
      "deviceModel": UIDevice.current.model
    ])
    #else
    stateLock.lock()
    currentFacing = facing
    stateLock.unlock()
    configureAndStartSession(facing: facing, result: result)
    #endif
  }

  private func discoverDevice(facing: String) -> AVCaptureDevice? {
    if facing == "front" {
      let session = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInTrueDepthCamera, .builtInWideAngleCamera],
        mediaType: .video,
        position: .front
      )
      return session.devices.first
    }
    let session = AVCaptureDevice.DiscoverySession(
      deviceTypes: [
        .builtInTripleCamera,
        .builtInDualWideCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera
      ],
      mediaType: .video,
      position: .back
    )
    return session.devices.first
  }

  private func configureAndStartSession(facing: String, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      guard let device = self.discoverDevice(facing: facing) else {
        DispatchQueue.main.async {
          result([
            "authorized": false,
            "simulator": false,
            "availableZooms": [1.0],
            "minZoom": 1.0,
            "maxZoom": 1.0,
            "deviceModel": UIDevice.current.model,
            "error": "No camera device found"
          ])
        }
        return
      }

      self.captureSession.beginConfiguration()
      self.captureSession.sessionPreset = .high

      if let existingInput = self.activeInput {
        self.captureSession.removeInput(existingInput)
      }

      do {
        let input = try AVCaptureDeviceInput(device: device)
        if self.captureSession.canAddInput(input) {
          self.captureSession.addInput(input)
          self.activeInput = input
        }
      } catch {
        self.captureSession.commitConfiguration()
        DispatchQueue.main.async {
          result([
            "authorized": false,
            "simulator": false,
            "availableZooms": [1.0],
            "minZoom": 1.0,
            "maxZoom": 1.0,
            "deviceModel": UIDevice.current.model,
            "error": error.localizedDescription
          ])
        }
        return
      }

      if self.videoOutput == nil {
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
          kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: self.videoQueue)
        if self.captureSession.canAddOutput(output) {
          self.captureSession.addOutput(output)
          self.videoOutput = output
        }
      }

      self.captureSession.commitConfiguration()

      self.configureDeviceDefaults(device: device)

      self.stateLock.lock()
      self.activeDevice = device
      self.shouldRunSession = true
      let presets = self.availableZoomPresets
      let minZ = self.minUiZoom
      let maxZ = self.maxUiZoom
      self.stateLock.unlock()

      if !self.captureSession.isRunning {
        self.captureSession.startRunning()
      }

      let payload: [String: Any] = [
        "authorized": true,
        "simulator": false,
        "availableZooms": presets,
        "minZoom": minZ,
        "maxZoom": maxZ,
        "deviceModel": device.localizedName
      ]
      DispatchQueue.main.async {
        result(payload)
      }
    }
  }

  private func configureDeviceDefaults(device: AVCaptureDevice) {
    let switchOvers = device.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue }
    let hasUltraWide = device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera
    let baseWide = (hasUltraWide && !switchOvers.isEmpty) ? switchOvers[0] : 1.0

    var presets: [Double] = []
    if hasUltraWide && baseWide > 1.0 {
      presets.append((1.0 / baseWide * 10.0).rounded() / 10.0)
    }
    presets.append(1.0)
    if hasUltraWide {
      for factor in switchOvers.dropFirst() {
        presets.append((factor / baseWide * 10.0).rounded() / 10.0)
      }
    } else {
      for factor in switchOvers {
        presets.append((factor * 10.0).rounded() / 10.0)
      }
    }
    if presets.count == 1 {
      presets.append(2.0)
    }

    stateLock.lock()
    self.baseWideZoomFactor = baseWide
    self.availableZoomPresets = Array(Set(presets)).sorted()
    self.minUiZoom = Double(device.minAvailableVideoZoomFactor) / baseWide
    self.maxUiZoom = min(10.0, Double(device.maxAvailableVideoZoomFactor) / baseWide)
    self.currentUiZoom = 1.0
    stateLock.unlock()

    do {
      try device.lockForConfiguration()
      if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
        device.whiteBalanceMode = .continuousAutoWhiteBalance
      }
      if device.isExposureModeSupported(.continuousAutoExposure) {
        device.exposureMode = .continuousAutoExposure
      }
      if device.isFocusModeSupported(.continuousAutoFocus) {
        device.focusMode = .continuousAutoFocus
      }
      let initialNativeZoom = CGFloat(baseWide).clamped(
        to: device.minAvailableVideoZoomFactor...device.maxAvailableVideoZoomFactor
      )
      device.videoZoomFactor = initialNativeZoom
      device.unlockForConfiguration()
    } catch {}
  }

  private func setZoom(uiZoom: Double, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.stateLock.lock()
      let device = self.activeDevice
      let minZ = self.minUiZoom
      let maxZ = self.maxUiZoom
      let baseWide = self.baseWideZoomFactor
      self.stateLock.unlock()

      guard let activeDev = device else {
        DispatchQueue.main.async { result(uiZoom) }
        return
      }

      let clampedUi = uiZoom.clamped(to: minZ...maxZ)
      let nativeZoom = CGFloat(clampedUi * baseWide).clamped(
        to: activeDev.minAvailableVideoZoomFactor...activeDev.maxAvailableVideoZoomFactor
      )
      var updatedUiZoom = clampedUi
      do {
        try activeDev.lockForConfiguration()
        activeDev.videoZoomFactor = nativeZoom
        activeDev.unlockForConfiguration()
        updatedUiZoom = Double(nativeZoom) / baseWide
        self.stateLock.lock()
        self.currentUiZoom = updatedUiZoom
        self.stateLock.unlock()
      } catch {}

      DispatchQueue.main.async { result(updatedUiZoom) }
    }
  }

  private func setSpotPoint(x: Double, y: Double, result: @escaping FlutterResult) {
    let clampedX = x.clamped(to: 0.0...1.0)
    let clampedY = y.clamped(to: 0.0...1.0)

    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }

      let convertedPoint: CGPoint
      if let layer = self.activePreviewLayer, layer.bounds.width > 0, layer.bounds.height > 0 {
        let layerPoint = CGPoint(
          x: clampedX * layer.bounds.width,
          y: clampedY * layer.bounds.height
        )
        let devicePt = layer.captureDevicePointConverted(fromLayerPoint: layerPoint)
        convertedPoint = CGPoint(
          x: Double(devicePt.x).clamped(to: 0.0...1.0),
          y: Double(devicePt.y).clamped(to: 0.0...1.0)
        )
      } else {
        self.stateLock.lock()
        let facing = self.currentFacing
        self.stateLock.unlock()
        convertedPoint = facing == "front"
          ? CGPoint(x: clampedY, y: clampedX)
          : CGPoint(x: clampedY, y: 1.0 - clampedX)
      }

      self.applyDeviceSpotPoint(convertedPoint, result: result)
    }
  }

  private func resetSpotToCenter(result: @escaping FlutterResult) {
    applyDeviceSpotPoint(CGPoint(x: 0.5, y: 0.5), result: result)
  }

  private func applyDeviceSpotPoint(_ point: CGPoint, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.stateLock.lock()
      let device = self.activeDevice
      self.stateLock.unlock()

      guard let activeDev = device else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      do {
        try activeDev.lockForConfiguration()
        if activeDev.isExposurePointOfInterestSupported {
          activeDev.exposurePointOfInterest = point
          if activeDev.isExposureModeSupported(.continuousAutoExposure) {
            activeDev.exposureMode = .continuousAutoExposure
          }
        }
        if activeDev.isFocusPointOfInterestSupported {
          activeDev.focusPointOfInterest = point
          if activeDev.isFocusModeSupported(.continuousAutoFocus) {
            activeDev.focusMode = .continuousAutoFocus
          }
        }
        activeDev.unlockForConfiguration()
      } catch {}
      DispatchQueue.main.async { result(nil) }
    }
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    if let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
      pixelBufferLock.lock()
      latestPixelBuffer = buffer
      pixelBufferLock.unlock()
    }

    let now = CACurrentMediaTime()
    if now - lastEmitTime < 0.066 { return }
    lastEmitTime = now

    stateLock.lock()
    let device = activeDevice
    let uiZoom = currentUiZoom
    let minZ = minUiZoom
    let maxZ = maxUiZoom
    let presets = availableZoomPresets
    stateLock.unlock()

    guard let activeDev = device, let sink = eventSink else { return }

    let rawGains = activeDev.deviceWhiteBalanceGains
    let maxGain = max(1.0, activeDev.maxWhiteBalanceGain)
    let clampedGains = AVCaptureDevice.WhiteBalanceGains(
      redGain: rawGains.redGain.clamped(to: 1.0...maxGain),
      greenGain: rawGains.greenGain.clamped(to: 1.0...maxGain),
      blueGain: rawGains.blueGain.clamped(to: 1.0...maxGain)
    )
    let tempAndTint = activeDev.temperatureAndTintValues(for: clampedGains)

    let physicalCameraId: String
    var aperture = Double(activeDev.lensAperture)
    if #available(iOS 15.0, *), let constituent = activeDev.activePrimaryConstituent {
      physicalCameraId = constituent.localizedName
      let constituentAperture = Double(constituent.lensAperture)
      if constituentAperture > 0.5 {
        aperture = constituentAperture
      }
    } else {
      physicalCameraId = activeDev.localizedName
    }

    let exposureSeconds = max(1e-6, CMTimeGetSeconds(activeDev.exposureDuration))
    let iso = Double(activeDev.iso)
    let exposureTargetOffset = Double(activeDev.exposureTargetOffset)

    let payload: [String: Any] = [
      "source": "iosAvFoundation",
      "avTemperature": Double(tempAndTint.temperature),
      "avTint": Double(tempAndTint.tint),
      "aperture": aperture,
      "exposureSeconds": exposureSeconds,
      "iso": iso,
      "postRawBoost": 100,
      "physicalCameraId": physicalCameraId,
      "exposureTargetOffset": exposureTargetOffset,
      "zoomFactor": uiZoom,
      "minZoom": minZ,
      "maxZoom": maxZ,
      "availableZooms": presets,
      "timestampMs": Int(Date().timeIntervalSince1970 * 1000.0)
    ]

    DispatchQueue.main.async {
      sink(payload)
    }
  }

  private func captureSnapshotToDisk() -> String? {
    pixelBufferLock.lock()
    let buffer = latestPixelBuffer
    pixelBufferLock.unlock()

    stateLock.lock()
    let facing = currentFacing
    stateLock.unlock()

    guard let pixelBuffer = buffer else { return nil }
    var ciImage = CIImage(cvPixelBuffer: pixelBuffer)
    ciImage = ciImage.oriented(facing == "front" ? .leftMirrored : .right)

    let extent = ciImage.extent
    let maxDim = max(extent.width, extent.height)
    if maxDim > 720.0 {
      let scale = 720.0 / maxDim
      ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
      return nil
    }
    let uiImage = UIImage(cgImage: cgImage)
    guard let jpegData = uiImage.jpegData(compressionQuality: 0.82) else {
      return nil
    }

    guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
      return nil
    }
    let snapshotsDir = docs.appendingPathComponent("snapshots", isDirectory: true)
    try? FileManager.default.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)
    let filename = "\(UUID().uuidString).jpg"
    let fileUrl = snapshotsDir.appendingPathComponent(filename)
    do {
      try jpegData.write(to: fileUrl)
      return fileUrl.path
    } catch {
      return nil
    }
  }
}

private extension Comparable {
  func clamped(to range: ClosedRange<Self>) -> Self {
    return min(max(self, range.lowerBound), range.upperBound)
  }
}
