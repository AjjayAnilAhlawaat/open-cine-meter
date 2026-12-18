# App Store, Google Play & Samsung Galaxy Store Publishing Guide

Everything technical in the **Open Cine Meter** repository is already configured for release:

- Custom cinema-meter app icons (iOS `AppIcon.appiconset` with no alpha channel, Android adaptive + legacy `ic_launcher`, plus `assets/store/app_icon_1024.png` and `assets/store/play_icon_512.png`).
- `ios/Runner/Info.plist` with `NSCameraUsageDescription`, portrait-locked iPhone UI, and `ITSAppUsesNonExemptEncryption = false`.
- `android/app/build.gradle.kts` wired to sign release `.aab` / `.apk` binaries when your private upload keystore is present.
- GitHub Actions release workflow (`.github/workflows/release.yml`) that builds your signed `.aab` and `.apk` whenever you push a version tag such as `v1.0.0`.
- Privacy policy and support pages (`PRIVACY.md`, `docs/index.html`, `docs/privacy.html`) ready for GitHub Pages.

Because all three stores require your personal identity verification, tax/legal agreements, and card payment, only you can open the developer portals and click submit. Follow Steps 0–3 in order.

---

## Store Overview

| Store | Registration Fee | Typical Approval Timeline | Binary Built For It |
|---|---|---|---|
| **Apple App Store** | **\$99/year** | 1–3 days after account approval | `.ipa` built on your Mac (`flutter build ipa --release`) |
| **Google Play Store** | **\$25 one-time** | ID check (1–2 days) + **14-day closed test with 12 opted-in testers** (required for new personal accounts) | Signed `.aab` from `.github/workflows/release.yml` |
| **Samsung Galaxy Store** | **Free** | Seller review (1–3 days) + App review (2–5 days) | Signed `.apk` from `.github/workflows/release.yml` (same upload key as Google Play) |

**Permanent Bundle / Application IDs** (already set in the repo — confirm you want to keep these before your first upload, as stores lock them forever once published):
- **iOS Bundle Identifier:** `com.opencinemeter.openCineMeter`
- **Android / Samsung Application ID:** `com.opencinemeter.open_cine_meter`

---

## Step 0 — One-Time Repo & Signing Setup (10 Minutes)

### 0A. Turn On GitHub Pages (Privacy & Support URLs)
1. Open your repository on GitHub: `https://github.com/AjjayAnilAhlawaat/open-cine-meter`
2. Click **Settings → Pages** (left sidebar).
3. Under **Build and deployment → Source**, choose **Deploy from a branch**.
4. Under **Branch**, select **`main`** and folder **`/docs`**, then click **Save**.
5. Wait ~1 minute and open both URLs to verify they load:
   - **Support / Marketing URL:** `https://ajjayanilahlawaat.github.io/open-cine-meter/`
   - **Privacy Policy URL:** `https://ajjayanilahlawaat.github.io/open-cine-meter/privacy.html`

### 0B. Create Your Private Android Upload Keystore
Run this once in Terminal on your Mac. **Keep the `.jks` file and passwords backed up safely outside the repo (e.g. in your password manager / iCloud Drive) — never commit them to Git.**

```bash
keytool -genkey -v \
  -keystore ~/open-cine-meter-upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```

Follow the prompts to choose a keystore password, key password (press Enter to use the same password), and your name/city/country.

### 0C. Add the 4 GitHub Secrets for Automated Signed Builds
Copy the base64 string of your keystore to your clipboard on macOS:

```bash
base64 -i ~/open-cine-meter-upload-keystore.jks | pbcopy
```

Then in GitHub go to **Settings → Secrets and variables → Actions → New repository secret** and create these four secrets:

| Secret Name | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Paste from clipboard (`pbcopy` output above) |
| `ANDROID_KEY_ALIAS` | `upload` |
| `ANDROID_KEY_PASSWORD` | The key password you chose |
| `ANDROID_STORE_PASSWORD` | The keystore password you chose |

### 0D. Build Your Signed Android `.aab` & `.apk` Automatically
Once the four secrets are added, push tag `v1.0.0`:

```bash
cd /Users/ajayahlawat/Code/open-cine-meter
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions (`Release Android (Play AAB & Galaxy APK)`) will verify tests, build signed release binaries, and create a **`v1.0.0` GitHub Release** containing:
- `app-release.aab` → upload to **Google Play Console**
- `app-release.apk` → upload to **Samsung Galaxy Store**

*(Optional: to also build a signed Android release locally on your Mac instead of GitHub Actions, copy `~/open-cine-meter-upload-keystore.jks` to `android/app/upload-keystore.jks` and create `android/key.properties` — both are already listed in `.gitignore`.)*

---

## Step 1 — Apple App Store (\$99/year)

### 1A. Enrol in the Apple Developer Program
1. Sign in at [developer.apple.com/programs](https://developer.apple.com/programs/) with the same Apple Account used on your Mac (`GZAV2HF9B3`).
2. Complete identity verification (usually via the Apple Developer app on your iPhone) and pay the \$99/year membership fee.
3. Wait for the confirmation email activating your paid Developer Team (~24–48 hours).

### 1B. Prepare Screenshots on Your iPhone 16 Pro
Take **3–5 clean vertical screenshots** on your iPhone 16 Pro (`Side Button + Volume Up`):
1. Live meter pointed at a window or practical light showing Kelvin (`5,400K`), Tint, and ND bar (`1x`).
2. Exposure tray open (`T-STOP` or `ISO` scroller).
3. Quick Compare (`↔`) active showing `ΔK` and `ΔEV`.
4. Shot History sheet showing saved snapshots + notes.
5. Info (`i`) or Calibration (`Match Camera`) sheet.

AirDrop those screenshots into a folder on your Mac (iPhone 16 Pro captures at **6.9-inch / 6.3-inch** resolution — if App Store Connect asks for a 6.7-inch or 6.5-inch slot, macOS Preview `Tools → Adjust Size` can export a copy at `1290 × 2796` or `1284 × 2778`).

### 1C. Create the App Store Connect Record
1. Sign in at [appstoreconnect.apple.com](https://appstoreconnect.apple.com).
2. Click **Apps → + → New App**:
   - **Platforms:** iOS
   - **Name:** `Open Cine Meter`
   - **Primary Language:** English (U.K.) or English (U.S.)
   - **Bundle ID:** `com.opencinemeter.openCineMeter` (select or register it at [developer.apple.com/account/resources/identifiers](https://developer.apple.com/account/resources/identifiers/list) if it doesn't appear yet)
   - **SKU:** `open-cine-meter-ios`
   - **User Access:** Full Access
3. Under **App Information**:
   - **Category:** Photo & Video (Secondary: Utilities)
   - **Age Rating:** Answer *No* to all objectionable content questions → **`4+`**
4. Under **App Privacy**:
   - Privacy Policy URL: `https://ajjayanilahlawaat.github.io/open-cine-meter/privacy.html`
   - Click **Get Started** → select **"No, we do not collect data from this app"** → Save → **Publish**.
5. Under **Pricing and Availability**: select **\$0.00 (Free)** across all regions.

### 1D. Upload the `.ipa` Build from Your Mac
```bash
cd /Users/ajayahlawat/Code/open-cine-meter
flutter build ipa --release
```
Then open **Transporter** (free on Mac App Store, or Xcode → **Window → Organizer → Distribute App → App Store Connect**) and upload `build/ios/ipa/open_cine_meter.ipa`.

### 1E. Complete Version Listing & Submit
1. Wait ~10–15 minutes for Apple to process the uploaded build, then attach it under **Build** on your `1.0` App Store Connect page.
2. Upload your iPhone screenshots, paste the copy from the [Appendix](#appendix--ready-to-paste-store-copy) below, set **Support URL** (`https://ajjayanilahlawaat.github.io/open-cine-meter/`) and **Copyright** (`2026 Ajay Ahlawat`), paste the **App Review Notes**, and click **Add for Review → Submit for Review**.

---

## Step 2 — Google Play Store (\$25 One-Time)

### 2A. Open Google Play Console
1. Sign up at [play.google.com/console](https://play.google.com/console) as a **Personal** account (\$25 one-time fee).
2. Complete government ID + address + D-U-N-S / verification steps required by Google.

### 2B. Create App & Store Listing
1. Click **Create app**:
   - **App name:** `Open Cine Meter`
   - **Default language:** English
   - **App or game:** App
   - **Free or paid:** Free
2. Under **Grow users → Store presence → Main store listing**:
   - Upload **App icon (512×512 PNG):** `assets/store/play_icon_512.png`
   - Upload **Feature graphic (1024×500 PNG/JPG):** create a quick 1024×500 dark banner using `assets/store/app_icon_1024.png` centred/left with the title `Open Cine Meter — Kelvin, Tint & Cinema ND Meter` (Canva/Figma)
   - Upload **3–5 screenshots** taken on your S23 Ultra
   - Paste **Short description** and **Full description** from the [Appendix](#appendix--ready-to-paste-store-copy)
   - **Category:** Photography (or Video Players & Editors)
   - **Email / Website:** your support email and `https://ajjayanilahlawaat.github.io/open-cine-meter/`

### 2C. Complete Policy & App Content Declarations
Under **Policy and programs → App content**:
1. **Privacy policy:** `https://ajjayanilahlawaat.github.io/open-cine-meter/privacy.html`
2. **App access:** *"All functionality in the app is available without any login or special access."*
3. **Ads:** *"No, my app does not contain ads."*
4. **Content rating (IARC):** Complete questionnaire (*No violence/user-generated content/purchases/data sharing*) → Rated **PEGI 3 / Everyone**.
5. **Target audience:** Select `18+` (or `13–15, 16–17, 18+` — avoiding under-13 "Designed for Families" checks).
6. **Data safety:**
   - *"Does your app collect or share any of the required user data types?"* → **No**
   - Review & Submit.

### 2D. Closed Testing Gate (New Personal Play Accounts) → Production
For personal developer accounts created after Nov 2023, Google requires a **Closed Test** before unlocking Production:
1. Go to **Test and release → Testing → Closed testing → Create track** (`Closed Beta`).
2. Upload **`app-release.aab`** downloaded from your `v1.0.0` GitHub Release.
3. Add **at least 12 testers** by Gmail address (friends/colleagues/film community) and share the opt-in link.
4. Make sure at least **12 testers opt in and remain opted in continuously for 14 days**.
5. Once the 14-day counter completes on your Dashboard, click **Apply for access to Production**, answer the brief questions honestly (it's a utility meter built on Camera2 tested on physical hardware with 12+ users), and submit to **Production**.

---

## Step 3 — Samsung Galaxy Store (Free)

### 3A. Register Samsung Seller Account
1. Sign up at [seller.samsungapps.com](https://seller.samsungapps.com) with a Samsung Account.
2. Choose **Private Seller** (Free app distribution requires no banking setup) and wait ~1–3 business days for seller approval.

### 3B. Create & Submit App
1. Click **Applications → Add New Application → Android**.
2. Fill **App Information**:
   - **Title:** `Open Cine Meter`
   - **Default Language:** English
   - **Category:** Photo / Photography & Video
   - **Age Restriction:** `All` (`0+`)
   - **Privacy Policy URL:** `https://ajjayanilahlawaat.github.io/open-cine-meter/privacy.html`
   - Paste **Description** from the [Appendix](#appendix--ready-to-paste-store-copy)
3. Under **Binary**:
   - Upload **`app-release.apk`** from your `v1.0.0` GitHub Release (already signed with the exact same release key as Google Play).
   - Confirm device compatibility (minSdk `24` / Android 7.0+).
4. Upload **`assets/store/play_icon_512.png`** and your S23 Ultra screenshots (2–4+ vertical `1440 × 3088` or `1080 × 2340` screenshots).
5. Click **Submit** for Samsung certification review.

---

## Appendix — Ready-to-Paste Store Copy

- **App Name:** `Open Cine Meter`
- **iOS Subtitle (30 / 30 chars):** `Kelvin, Tint & Cinema ND Meter`
- **Google Play Short Description (78 / 80 chars):** `Real-time Kelvin, green/magenta tint & cinema ND exposure meter. 100% offline.`
- **iOS Keywords (90 / 100 chars):** `kelvin,color meter,light meter,nd filter,cinema,filmmaking,tint,white balance,exposure,duv`
- **Privacy Policy URL:** `https://ajjayanilahlawaat.github.io/open-cine-meter/privacy.html`
- **Support / Website URL:** `https://ajjayanilahlawaat.github.io/open-cine-meter/`

### Full Description

```text
Open Cine Meter turns your phone into a dedicated colour temperature and cinema ND exposure meter — completely offline, open source, and free from accounts or tracking.

KEY FEATURES
• Live Kelvin & Tint Meter: Read real-time correlated colour temperature (2,000K–7,000K+) and green/magenta Duv shift (G+5 to M-5) directly from your camera sensor.
• Cinema ND Calculator: Dial in your cinema camera's FPS, ISO, T-Stop, and Shutter Angle to see the exact recommended ND filter stops and optical density (e.g. ND 5.3 / 1.6) in whole or 1/3-stop increments.
• Spot Metering & Multi-Lens Zoom: Tap anywhere in the frame to spot-meter a fixture, window, or grey card, and switch across your phone's optical lenses cleanly.
• Hold & Quick Compare: Freeze any reading with Hold, or lock a reference light with Quick Compare to see live ΔK, tint gel shift, and ΔEV stop differences side by side.
• Offline Shot History: Save reference snapshots with custom notes and export readings as JSON — stored privately on your device.
• Per-Lens Calibration & Match Camera: Fine-tune Kelvin, tint, and exposure offsets per physical lens, or enter a reference camera's aperture, shutter, and ISO to auto-calibrate in seconds.

NOTE ON ACCURACY
Smartphone sensors use broadband Bayer colour filters rather than narrowband spectrometers. For critical shoots, calibrate your active phone lens against a neutral grey card or reference camera under Settings → Match Camera.
```

### Release Notes (`v1.0.0`)

```text
Initial release of Open Cine Meter: live Kelvin & Duv tint metering, cinema ND stop calculator, tap-to-spot metering, Hold & Quick Compare, offline Shot History, Studio Simulator mode, and per-lens Match Camera calibration.
```

### Reviewer Notes (App Store Connect & Google Play)

```text
Open Cine Meter uses the device camera solely as a live optical sensor to display colour temperature (Kelvin/Tint) and cinema exposure (EV100 / ND stops). No account, login, internet connection, or backend server is required.

On headless review devices or simulators without camera hardware, tap Calibration & Settings (top-right gear icon) → enable "Studio Simulator Mode" to preview realistic preset lighting conditions across every screen and feature.
```
