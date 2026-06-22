# Android Project Setup Script
Script Setting up a complete build environment for android apps
# Android Project Builder
### Setup, Usage & Reference Guide

| | |
|---|---|
| **Author** | Mark Harrington |
| **Platform** | openSUSE Tumbleweed — Kernel 7.0.11 |
| **Hardware** | AMD Athlon II X2 215 (dual-core) |
| **Requires** | `SetupAndroidDev.sh` run first |
| **Version** | 1.0 — June 2026 |

---

This document describes the `android_project_builder.sh` script — a fully interactive, menu-driven tool that creates production-ready Android project scaffolding, configures the Gradle build system, manages Android permissions correctly across API levels, and compiles both debug and signed release APKs — all from a single terminal session on openSUSE Tumbleweed.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Quick Start](#2-quick-start)
3. [Menu Walkthrough](#3-menu-walkthrough)
4. [Generated Project Structure](#4-generated-project-structure)
5. [Permission API-Version Reference](#5-permission-api-version-reference)
6. [Gradle Build Reference](#6-gradle-build-reference)
7. [Troubleshooting](#7-troubleshooting)
8. [Quick Reference Card](#8-quick-reference-card)

---

## 1. Overview

`android_project_builder.sh` is a companion to `SetupAndroidDev.sh`. Where `SetupAndroidDev.sh` installs the Android SDK, Java 17, command-line tools, and Gradle wrapper onto the machine, `android_project_builder.sh` uses that installed toolchain to create, configure, and build individual Android applications.

The script is designed for the constraints of the target hardware — a dual-core AMD Athlon II X2 215 — and therefore caps Gradle JVM heap at 1536 MB and disables parallel compilation to prevent out-of-memory failures on modest systems.

### 1.1 What the script produces

- A complete Android project directory tree (src, res, manifests, Gradle files)
- A `MainActivity.java` and an `activity_main.xml` layout tailored to the chosen screen size
- An `AndroidManifest.xml` with all selected permissions and hardware features correctly declared
- A Gradle 8.2 wrapper (`gradlew` + `gradle-wrapper.jar` + `gradle-wrapper.properties`)
- A debug APK, a release APK, or both — compiled via Gradle
- Optionally: a signed and zipaligned release APK using a generated Java keystore

### 1.2 Prerequisites

The following must already be installed before running this script. Run `SetupAndroidDev.sh` if any item is missing.

| Requirement | Installed by |
|---|---|
| Java 17 (OpenJDK) | `SetupAndroidDev.sh` → `zypper install java-17-openjdk` |
| Android SDK cmdline-tools | `SetupAndroidDev.sh` → downloaded from dl.google.com |
| build-tools 34.0.0 | `SetupAndroidDev.sh` → sdkmanager |
| platforms;android-34 | `SetupAndroidDev.sh` → sdkmanager |
| wget, unzip, tar | `SetupAndroidDev.sh` → zypper |
| `ANDROID_HOME` in `~/.bashrc` | `SetupAndroidDev.sh` → environment block |

 **WARNING** — If `ANDROID_HOME` is not set in the current shell, run `source ~/.bashrc` or open a new terminal before running this script.

---

## 2. Quick Start

Copy both scripts to any convenient location. The order below is mandatory — `SetupAndroidDev.sh` must run to completion before `android_project_builder.sh` is used.

### Step 1 — Make executable

```bash
chmod +x SetupAndroidDev.sh
chmod +x android_project_builder.sh
```

### Step 2 — Install SDK (once per machine)

```bash
./SetupAndroidDev.sh
```

Follow the on-screen prompts. When complete, source the environment:

```bash
source ~/.bashrc
```

### Step 3 — Create and build a project

```bash
./android_project_builder.sh
```

The script walks through a series of menus. No command-line arguments are required.

**NOTE** — The script remembers nothing between runs. Each invocation creates a fresh project. To build again inside an existing project, `cd` into that directory and run: `bash gradlew assembleDebug`

---

## 3. Menu Walkthrough

The script runs through eight sequential stages. Each stage asks questions, shows a summary, and proceeds only after confirmation.

| Stage | What it does | Key inputs |
|---|---|---|
| **1  Pre-flight** | Checks Java, SDK, build-tools are present | None — reads environment |
| **2  Project config** | Collects name, package, SDK versions | App name, package, minSdk, targetSdk, version |
| **3  Permissions** | Multi-select permission groups (or skip with `0`) | Space-separated numbers 1–35 |
| **4  Layout params** | Derives padding, text size, column count | Screen size & orientation from stage 2 |
| **5  Scaffold** | Creates all project directories and source files | Project directory path |
| **6  Gradle wrapper** | Downloads `gradle-wrapper.jar`, writes `gradlew` | Gradle version (default 8.2) |
| **7  Build** | Runs `assembleDebug` and/or `assembleRelease` | Build choice menu |
| **8  Sign (optional)** | Generates keystore, zipaligns, apksigns release | keytool prompts for DN details |

### 3.1 Project Configuration (Stage 2)

The project configuration stage gathers all identity and SDK-version information needed before any files are written.

- **App name** — Letters, digits, and underscores only. Spaces are converted to underscores automatically.
- **Package name** — Defaults to `com.mark.<appname>`. Must follow Java reverse-domain convention (all lowercase, dot-separated).
- **Min SDK** — Numbered menu with real device-coverage percentages shown. Affects which permission lines are written.
- **Target / Compile SDK** — API 34 (Android 14) is the default. Required by Google Play since 2024.
- **Screen factor** — Phone, large phone, tablet (sw600dp), or large tablet/TV (sw720dp). Determines layout padding, text sizes, and resource directory names.
- **Orientation** — `portrait`, `landscape`, or `sensor`. Written directly into the `AndroidManifest` activity element.
- **Activity type** — Empty canvas, RecyclerView stub, or Settings/Preference stub.

### 3.2 Permissions (Stage 3)

The permissions stage presents 35 options across 9 groups. Enter any combination of numbers separated by spaces, or enter `0` to skip permissions entirely.

| Permission Group | Options | What it covers |
|---|---|---|
| **Connectivity** | 1–4 | Bluetooth (classic + BLE), Wi-Fi, Internet, NFC |
| **Location** | 5–7 | Fine GPS, coarse cell/network, background access |
| **Camera & Media Input** | 8–10 | Camera, microphone, IR blaster (feature only) |
| **Storage & Files** | 11–15 | Scoped media images/video/audio, write storage, manage all files |
| **Telephony / SIM** | 16–20 | Phone state, own number, send/receive SMS, call phone |
| **Contacts & Calendar** | 21–24 | Read/write contacts; read/write calendar events |
| **Sensors & Hardware** | 25–27 | Body sensors, activity recognition, biometric prompt |
| **Notifications & Background** | 28–31 | Post notifications, boot receiver, foreground service, wake lock |
| **Other** | 32–35 | Vibrate, flashlight/torch, schedule exact alarm, biometric auth |

 **NOTE** — All dangerous permissions (those requiring a runtime `requestPermissions()` call) are commented as such in the generated `AndroidManifest.xml`. The manifest comment block also reminds developers to call `ActivityCompat.requestPermissions()` at runtime.

### 3.3 Screen Layout Generation (Stages 4 & 5)

Based on the screen factor chosen, the script writes an `activity_main.xml` with values appropriate for that form factor:

| Screen Factor | Padding | Title Size | Body Size | Resource Dir |
|---|---|---|---|---|
| Phone (~360dp) | 16dp | 20sp | 14sp | `res/layout/` |
| Large phone (sw480dp) | 24dp | 22sp | 15sp | `res/layout/` + `res/layout-sw480dp/` |
| Tablet (sw600dp) | 32dp | 24sp | 16sp | `res/layout/` + `res/layout-sw600dp/` |
| Large tablet/TV (sw720dp) | 48dp | 28sp | 18sp | `res/layout/` + `res/layout-sw720dp/` |

### 3.4 Build Menu (Stage 7)

Four options are presented:

1. **Debug APK only** — runs `bash gradlew assembleDebug`
2. **Release APK only (unsigned)** — runs `bash gradlew assembleRelease`
3. **Both debug and release**
4. **Skip build** — set up files only, build manually later

All builds cap the Gradle JVM at `-Xmx1536m` with `org.gradle.parallel=false`, which is appropriate for the dual-core Athlon II X2 215. Output APKs are reported with their full paths at the end of the build.

### 3.5 APK Signing (Stage 8)

If a release APK was produced, the script offers to sign it. Signing uses the standard Android toolchain bundled with the SDK:

1. `keytool` generates a 2048-bit RSA keystore (valid 10,000 days) at `<project>/<AppName>.jks`
2. `zipalign` aligns the APK to 4-byte boundaries
3. `apksigner` signs the aligned APK and writes `<AppName>-release-signed.apk`

 **DANGER** — The generated `.jks` keystore is added to `.gitignore` automatically. **Never commit a keystore to version control** — losing it means you cannot publish updates to the same Play Store listing.

---

## 4. Generated Project Structure

After the script completes, the project directory contains a standard Android Gradle project:

```
<ProjectName>/
├── gradlew                           ← Gradle wrapper launcher
├── build.gradle                      ← Root build file (AGP plugin declaration)
├── settings.gradle                   ← Module inclusion + repository config
├── gradle.properties                 ← JVM heap cap, AndroidX, parallel=false
├── local.properties                  ← sdk.dir path (not committed to git)
├── .gitignore
├── gradle/
│   └── wrapper/
│       ├── gradle-wrapper.jar
│       └── gradle-wrapper.properties
└── app/
    ├── build.gradle                  ← App module: compileSdk, minSdk, deps
    ├── proguard-rules.pro
    └── src/
        ├── main/
        │   ├── AndroidManifest.xml   ← Permissions + activity declaration
        │   ├── java/<package>/
        │   │   └── MainActivity.java
        │   └── res/
        │       ├── layout/
        │       │   └── activity_main.xml
        │       ├── layout-sw600dp/   ← tablet variant (if tablet selected)
        │       ├── values/
        │       │   ├── strings.xml
        │       │   ├── colors.xml
        │       │   └── themes.xml
        │       └── mipmap-*/         ← Launcher icon directories
        └── debug/
            └── res/values/strings.xml  ← Overrides app name to "[DEBUG]"
```

---

## 5. Permission API-Version Reference

Android has changed several permission APIs across major versions. The script automatically emits the correct combination based on the `minSdk` chosen at configuration time.

| Permission / Feature | How the script handles the API split |
|---|---|
| **Bluetooth** | Writes `BLUETOOTH` + `BLUETOOTH_ADMIN` with `maxSdkVersion="30"` for pre-API 31 devices, then adds `BLUETOOTH_SCAN` / `BLUETOOTH_CONNECT` / `BLUETOOTH_ADVERTISE` for API 31+. Both blocks are emitted when `minSdk < 31`. |
| **Storage (media)** | `READ_EXTERNAL_STORAGE` with `maxSdkVersion="32"` is written when `minSdk < 33`. `READ_MEDIA_IMAGES` / `READ_MEDIA_VIDEO` / `READ_MEDIA_AUDIO` are always written for API 33+. |
| **Write storage** | `WRITE_EXTERNAL_STORAGE` is emitted with `maxSdkVersion="28"`. Android 10+ (API 29) uses scoped storage and ignores this permission automatically. |
| **IR blaster** | No runtime permission exists — only a `uses-feature` with `required="false"` is written, so the app installs on devices without IR hardware. |
| **Background location** | `ACCESS_BACKGROUND_LOCATION` is written as a separate permission (requires Fine or Coarse to also be declared). A Play Store policy warning is shown. |

 **NOTE** — `uses-feature` entries are always written with `required="false"` so that the app can install on devices without the relevant hardware (e.g. tablets without a SIM, phones without an IR blaster). Set `required="true"` only if the hardware is truly essential for the app to function.

### 5.1 Runtime permission requests

Declaring a permission in `AndroidManifest.xml` is not sufficient for dangerous permissions on Android 6.0 (API 23) and above. The app must also call `ActivityCompat.requestPermissions()` at runtime and handle the user's response in `onRequestPermissionsResult()`.

The following permission groups require runtime requests:

- `LOCATION_FINE`, `LOCATION_COARSE`, `LOCATION_BACKGROUND`
- `CAMERA`
- `MICROPHONE` (`RECORD_AUDIO`)
- `MEDIA_IMAGES`, `MEDIA_VIDEO`, `MEDIA_AUDIO` / `READ_EXTERNAL_STORAGE`
- `WRITE_STORAGE` (API ≤ 28 only)
- `PHONE_STATE`, `PHONE_NUMBERS`, `SEND_SMS`, `RECEIVE_SMS`, `CALL_PHONE`
- `READ_CONTACTS`, `WRITE_CONTACTS`, `READ_CALENDAR`, `WRITE_CALENDAR`
- `BODY_SENSORS`, `ACTIVITY_RECOGNITION`
- `POST_NOTIFICATIONS` (API 33+)
- `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT` (API 31+)

---

## 6. Gradle Build Reference

The Gradle wrapper (`gradlew`) must be used rather than a system-installed Gradle, because the wrapper ensures the correct version (8.2) is downloaded and used regardless of what is installed globally.

### 6.1 Common Gradle commands

| Command | Effect |
|---|---|
| `bash gradlew assembleDebug` | Compile and package a debug APK (signed with debug keystore) |
| `bash gradlew assembleRelease` | Compile and package a release APK (unsigned unless `signingConfig` set) |
| `bash gradlew clean` | Delete all build output directories |
| `bash gradlew dependencies` | Print the full dependency tree |
| `bash gradlew --stop` | Kill all running Gradle daemon processes |
| `bash gradlew tasks` | List all available tasks in the project |
| `bash gradlew lint` | Run Android lint checks |
| `bash gradlew test` | Run unit tests (if any are defined) |

### 6.2 gradle.properties settings

The generated `gradle.properties` contains the following, tuned for the target hardware:

```properties
android.useAndroidX=true
android.enableJetifier=true
org.gradle.jvmargs=-Xmx1536m -XX:MaxMetaspaceSize=256m
org.gradle.daemon=true
org.gradle.parallel=false
org.gradle.configureondemand=false
```

If the build machine is upgraded to one with more RAM (4 GB+), `-Xmx1536m` can be raised to `-Xmx2048m` or `-Xmx3072m` for faster builds.

---

## 7. Troubleshooting

| Problem | Solution |
|---|---|
| `ANDROID_HOME` not set | Run `source ~/.bashrc` or open a new terminal. `SetupAndroidDev.sh` writes the export to `~/.bashrc`. |
| `sdkmanager: command not found` | `SetupAndroidDev.sh` has not been run, or PATH was not refreshed. Run `source ~/.bashrc`. |
| Gradle daemon OOM / build hangs | Run `bash gradlew --stop` then retry. Consider adding a 4 GB swap file (instructions in `SetupAndroidDev.sh` output). |
| `gradle-wrapper.jar` corrupt | Delete `gradle/wrapper/gradle-wrapper.jar` and re-run the script; it will re-download the jar. |
| License not accepted (sdkmanager) | The script pipes `yes` to `sdkmanager --licenses`. If it still fails, run `yes \| sdkmanager --licenses` manually. |
| Release APK rejected by Play | Ensure the APK is signed (Stage 8) and that the signing key alias matches the original upload key. |
| Permission denied on `gradlew` | Run `chmod +x gradlew` inside the project directory. |
| Build fails: Unsupported class version | The `JAVA_HOME` in use is not Java 17. Run `java -version` and confirm. Update `JAVA_HOME` if needed. |

---

## 8. Quick Reference Card

### Full run, first time

```bash
chmod +x SetupAndroidDev.sh android_project_builder.sh
./SetupAndroidDev.sh
source ~/.bashrc
./android_project_builder.sh
# → follow menus → APK appears in app/build/outputs/apk/
```

### Re-build an existing project

```bash
cd ~/Android_projects/MyApp
bash gradlew assembleDebug
# Output: app/build/outputs/apk/debug/app-debug.apk
```

### Clean and rebuild

```bash
cd ~/Android_projects/MyApp
bash gradlew clean assembleRelease
```

### Sign an existing unsigned release APK manually

```bash
TOOLS=$ANDROID_HOME/build-tools/34.0.0
$TOOLS/zipalign -v 4 app-release-unsigned.apk app-release-aligned.apk
$TOOLS/apksigner sign \
    --ks MyApp.jks \
    --ks-key-alias MyApp \
    --out app-release-signed.apk \
    app-release-aligned.apk
```

 **NOTE** — Keep the `.jks` keystore backed up securely. If it is lost, a new APK signed with a different key cannot be published as an update to the same Play Store listing.

---

*`android_project_builder.sh` — Mark Harrington — openSUSE Tumbleweed — June 2026*
