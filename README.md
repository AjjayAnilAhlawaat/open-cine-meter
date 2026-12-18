# Open Cine Meter

An open-source colour temperature (Kelvin / Tint) and cinema ND exposure meter for **iOS and Android**, inspired by mobile cinematography meters like CineTemp.

Point your phone camera at a window, practical fixture, or grey card to read live correlated colour temperature (CCT), green/magenta tint shift, and recommended Neutral Density (ND) stops for your cinema camera settings — completely offline, with no account or tracking.

## Features

- **Live Kelvin & Tint Meter**: Real-time CCT readout (e.g. `5,400K +0.7`) plotted along warm-to-cool (`2,000K–7,000K`) and green-to-magenta (`G+5` to `M-5`) spectrum bars.
- **Cinema ND & Exposure Bar**: Instant ND stop + optical density readout (e.g. `ND 7 (2.1)`) calculated from scene `EV100` against tappable `FPS`, `ISO`, `T-STOP`, and `Shutter Angle` presets.
- **Spot Targeting & Lens Zoom**: Tap anywhere on the viewfinder to spot-meter a window or LED fixture, and cycle multi-lens zoom (`0.5x`, `1x`, `2x`, `3x`) or pinch-to-zoom.
- **Hold & Quick Compare**: Freeze any reading (`Hold`) or lock a reference light (`↔`) to see live `ΔK`, `G+/M-` tint shift, and `ΔEV` stop differences side by side.
- **Offline Shot History**: Capture reference readings with notes, viewfinder thumbnails, and JSON clipboard export stored locally on device.
- **Calibration Offsets & Studio Simulator**: Dial in manual Kelvin (`±1,000K`), Tint (`±2.5`), and EV (`±3.0`) offsets against a hardware meter, or test offline in Studio Simulator mode.

## Architecture

```text
lib/
  core/
    color_science/   # Planckian locus CCT & Duv solver (CIE 1960 UCS) + mired EMA smoother
    exposure/        # APEX EV100 & cinema ND stop/density calculator
    compare/         # Reference vs live Kelvin/Mired/Tint/EV delta math
    models/          # Pure Dart telemetry, calibration, and shot reading models
  services/          # MethodChannel/EventChannel bridge, offline JSON storage, simulator
  state/             # MeterController (ChangeNotifier)
  theme/             # Three-tier design tokens (Primitives -> Semantic -> Component)
  ui/                # Viewfinder, InstrumentCard, spectrum bars, history/calibration/info sheets
ios/Runner/          # Native Swift AVFoundation bridge (deviceWhiteBalanceGains + exposure metadata)
android/.../         # Native Kotlin Camera2 bridge (COLOR_CORRECTION_GAINS + pixel fallback)
```

### How Hardware Metering Works

- **iOS (`AVFoundation`)**: Reads live `AVCaptureDevice.deviceWhiteBalanceGains`, converts via `temperatureAndTintValues(for:)` (negating AVFoundation's magenta-positive sign so `G+` is positive and `M-` is negative), and computes scene `EV100` from `lensAperture`, `exposureDuration`, and `iso`.
- **Android (`Camera2`)**: Reads `CaptureResult.COLOR_CORRECTION_GAINS` and `COLOR_CORRECTION_TRANSFORM`, inverts the AWB gains into illuminant linear RGB, and solves exact CCT and `Duv` against the Planckian locus in CIE 1960 `(u, v)`. Devices without `COLOR_CORRECTION_GAINS` (`LEGACY` hardware level) fall back to YUV spot-patch chromaticity sampling.

> **Accuracy note**: Smartphone sensors use broadband Bayer filters rather than narrowband spectroradiometers. Always calibrate against a grey card or reference meter on critical shoots using the in-app Kelvin/Tint/EV offsets.

## Getting Started

### Prerequisites

- Flutter `3.50+` / Dart `3.14+`
- For iOS: Xcode (no CocoaPods required — native sensor bridge has zero external native pod dependencies)
- For Android: Android SDK (`minSdk 24`)

### Run Locally

```bash
flutter pub get
flutter analyze
flutter test

# Run on a connected iPhone or Android phone
flutter run

# Build iOS without codesigning
flutter build ios --no-codesign

# Build Android debug APK
flutter build apk --debug
```

## Contributing

Pull requests are welcome! Please run `flutter analyze` and `flutter test` before opening a PR.

## Documentation & App Store Publishing

- **Privacy Policy**: [PRIVACY.md](PRIVACY.md) (`100%` offline, zero data collection)
- **App Store, Google Play & Samsung Galaxy Store Guide**: [STORE_PUBLISHING_GUIDE.md](STORE_PUBLISHING_GUIDE.md)

## License

MIT — see [LICENSE](LICENSE).
