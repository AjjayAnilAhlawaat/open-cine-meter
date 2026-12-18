# Privacy Policy — Open Cine Meter

**Effective date:** 18 December 2026

Open Cine Meter is an open-source (MIT License) filmmaking light and colour temperature meter built for iOS and Android. Your privacy is straightforward: **the app does not collect, transmit, store off-device, or share any personal data.**

## 1. Camera Access

Open Cine Meter requests access to your device's camera (`NSCameraUsageDescription` on iOS and `android.permission.CAMERA` on Android) solely to display a live viewfinder and read real-time optical telemetry (white balance gains/temperature, green/magenta tint, aperture, shutter duration, and ISO).

- Live camera frames are processed exclusively on your device in volatile memory.
- Snapshots you explicitly capture for **Shot History** are saved locally inside the app's private storage container on your phone and can be deleted individually or cleared at any time from the History sheet.

## 2. Network, Analytics & Third-Party SDKs

- **Zero network requests:** Release builds of Open Cine Meter request no internet permission on Android and make no network calls.
- **Zero tracking:** The app contains no analytics SDKs, crash reporters, advertising networks, telemetry beacons, or account sign-in flows.

## 3. Data Export

When you tap **Copy JSON** in Shot History, the formatted reading metadata is copied to your device clipboard only when you trigger that action.

## 4. Open Source & Support

All source code is publicly auditable at:
- Repository: https://github.com/AjjayAnilAhlawaat/open-cine-meter
- Issues & support: https://github.com/AjjayAnilAhlawaat/open-cine-meter/issues
