#!/usr/bin/env bash
# =============================================================================
#  android_project_builder.sh
#  Menu-driven Android project creator & build tool for openSUSE Tumbleweed
#  Author: Mark Harrington
#
#  Target hardware: 2x AMD Athlon(tm) II X2 215, openSUSE Tumbleweed
#                   Kernel 7.0.11-1-default (64-bit)
#
#  Features:
#    - Interactive menus for all project configuration
#    - Creates a complete Android project structure from scratch
#    - Generates layout XML suited to chosen screen size/form factor
#    - Configures Gradle wrapper (8.2) with hardware-appropriate settings
#    - Builds debug and/or release APKs via Gradle
#    - Optionally signs release APK with a generated keystore
#
#  Usage:
#    chmod +x android_project_builder.sh
#    ./android_project_builder.sh
# =============================================================================
set -euo pipefail

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
NC='\033[0m'

# ── Defaults (from SetupAndroidDev.sh) ────────────────────────────────────────
ANDROID_SDK_ROOT="${ANDROID_HOME:-$HOME/Android/Sdk}"
BUILD_TOOLS_VER="34.0.0"
GRADLE_VERSION="8.2"
PROJECTS_BASE="$HOME/Android_projects"

# ── Helpers ───────────────────────────────────────────────────────────────────
print_banner() {
    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║   Android Project Builder — openSUSE Tumbleweed          ║${NC}"
    echo -e "${CYAN}║   Mark Harrington                                        ║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

section() { echo -e "\n${BOLD}${CYAN}──────────────────────────────────────────${NC}"; echo -e "${BOLD}  $1${NC}"; echo -e "${CYAN}──────────────────────────────────────────${NC}"; }
ok()      { echo -e "  ${GREEN}✔${NC}  $1"; }
warn()    { echo -e "  ${YELLOW}⚠${NC}  $1"; }
err()     { echo -e "  ${RED}✖${NC}  $1"; }
info()    { echo -e "  ${CYAN}ℹ${NC}  $1"; }

prompt() {
    # prompt <variable_name> <question> [default]
    local var="$1" question="$2" default="${3:-}"
    if [ -n "$default" ]; then
        read -rp "  ${question} [${default}]: " _input
        printf -v "$var" '%s' "${_input:-$default}"
    else
        read -rp "  ${question}: " _input
        printf -v "$var" '%s' "$_input"
    fi
}

numbered_menu() {
    # numbered_menu <title> <result_var> <option1> <option2> ...
    local title="$1" result_var="$2"; shift 2
    local options=("$@")
    echo ""
    echo -e "  ${BOLD}${title}${NC}"
    local i=1
    for opt in "${options[@]}"; do
        echo "    $i) $opt"
        ((i++))
    done
    local choice
    while true; do
        read -rp "  Enter number [1-${#options[@]}]: " choice
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#options[@]} )); then
            printf -v "$result_var" '%s' "${options[$((choice-1))]}"
            return
        fi
        warn "Invalid choice. Please enter a number between 1 and ${#options[@]}."
    done
}

yes_no() {
    # yes_no <question> → returns 0 for yes, 1 for no
    local question="$1" default="${2:-y}"
    local yn
    read -rp "  ${question} [Y/n]: " yn
    yn="${yn:-$default}"
    [[ "$yn" =~ ^[Yy] ]]
}

# ── Pre-flight check ──────────────────────────────────────────────────────────
preflight_check() {
    section "Pre-flight checks"

    # Java
    if ! command -v java &>/dev/null; then
        err "Java not found. Run SetupAndroidDev.sh first."
        exit 1
    fi
    ok "Java: $(java -version 2>&1 | head -1)"

    # SDK manager
    local sdkm="$ANDROID_SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
    if [ ! -f "$sdkm" ]; then
        err "Android SDK not found at $ANDROID_SDK_ROOT. Run SetupAndroidDev.sh first."
        exit 1
    fi
    ok "Android SDK: $ANDROID_SDK_ROOT"

    # Build tools
    if [ ! -d "$ANDROID_SDK_ROOT/build-tools/$BUILD_TOOLS_VER" ]; then
        err "Build tools $BUILD_TOOLS_VER not found. Run SetupAndroidDev.sh first."
        exit 1
    fi
    ok "Build tools: $BUILD_TOOLS_VER"

    # Ensure ANDROID_HOME is exported for Gradle
    export ANDROID_HOME="$ANDROID_SDK_ROOT"
    export ANDROID_SDK_ROOT
    export PATH="$PATH:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin"
}

# ── Gather project info ───────────────────────────────────────────────────────
gather_project_info() {
    section "Project Configuration"

    # App name
    while true; do
        prompt APP_NAME "Application name (e.g. MyWeatherApp)"
        APP_NAME="${APP_NAME// /_}"   # spaces → underscores
        if [[ "$APP_NAME" =~ ^[A-Za-z][A-Za-z0-9_]+$ ]]; then break; fi
        warn "Name must start with a letter and contain only letters, digits, underscores."
    done

    # Package name
    local default_pkg
    default_pkg="com.mark.$(echo "${APP_NAME}" | tr '[:upper:]' '[:lower:]')"
    while true; do
        prompt PACKAGE_NAME "Package name" "$default_pkg"
        if [[ "$PACKAGE_NAME" =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){1,}$ ]]; then break; fi
        warn "Package must be lowercase dot-separated (e.g. com.mark.myapp)."
    done

    # Min SDK
    echo ""
    echo -e "  ${BOLD}Minimum SDK (oldest Android version to support):${NC}"
    echo "    1) API 24  — Android 7.0  Nougat   (~5%  of devices)"
    echo "    2) API 26  — Android 8.0  Oreo     (~8%  of devices)"
    echo "    3) API 28  — Android 9.0  Pie      (~14% of devices)"
    echo "    4) API 30  — Android 11   (R)       (~25% of devices)"
    echo "    5) API 33  — Android 13   (T)       (~40% of devices, small install base)"
    local sdk_choice
    read -rp "  Enter number [1-5, default 2]: " sdk_choice
    case "${sdk_choice:-2}" in
        1) MIN_SDK=24 ;;
        3) MIN_SDK=28 ;;
        4) MIN_SDK=30 ;;
        5) MIN_SDK=33 ;;
        *) MIN_SDK=26 ;;
    esac
    ok "Min SDK: API $MIN_SDK"

    # Target / Compile SDK
    echo ""
    echo -e "  ${BOLD}Target SDK (latest API to compile against):${NC}"
    echo "    1) API 34  — Android 14 (recommended)"
    echo "    2) API 33  — Android 13"
    echo "    3) API 35  — Android 15 (cutting-edge)"
    local tsdk_choice
    read -rp "  Enter number [1-3, default 1]: " tsdk_choice
    case "${tsdk_choice:-1}" in
        2) TARGET_SDK=33; COMPILE_SDK=33 ;;
        3) TARGET_SDK=35; COMPILE_SDK=35 ;;
        *) TARGET_SDK=34; COMPILE_SDK=34 ;;
    esac
    ok "Target / Compile SDK: API $TARGET_SDK"

    # Screen size / form factor
    echo ""
    numbered_menu "Screen size / form factor:" SCREEN_FACTOR \
        "Phone (portrait, ~360dp wide)" \
        "Large phone / small tablet (sw480dp)" \
        "Tablet (landscape, sw600dp)" \
        "Large tablet / TV (sw720dp)"

    # Orientation preference
    numbered_menu "Default orientation:" ORIENTATION \
        "portrait" \
        "landscape" \
        "sensor (follows device)"

    # Activity type
    numbered_menu "Main activity type:" ACTIVITY_TYPE \
        "Empty Activity (blank canvas)" \
        "Basic scrollable list (RecyclerView stub)" \
        "Settings-style activity (PreferenceScreen stub)"

    # Version info
    prompt VERSION_NAME "App version name" "1.0"
    prompt VERSION_CODE "App version code (integer)" "1"

    # Project location
    prompt PROJECT_DIR "Project root directory" "$PROJECTS_BASE/$APP_NAME"

    echo ""
    info "Summary:"
    echo "    App name     : $APP_NAME"
    echo "    Package      : $PACKAGE_NAME"
    echo "    Min SDK      : $MIN_SDK"
    echo "    Target SDK   : $TARGET_SDK"
    echo "    Screen       : $SCREEN_FACTOR"
    echo "    Orientation  : $ORIENTATION"
    echo "    Activity     : $ACTIVITY_TYPE"
    echo "    Version      : $VERSION_NAME ($VERSION_CODE)"
    echo "    Location     : $PROJECT_DIR"
    echo ""
    if ! yes_no "Proceed with these settings?"; then
        echo "Aborted."; exit 0
    fi
}

# ── Derive screen-specific layout values ─────────────────────────────────────
derive_layout_params() {
    case "$SCREEN_FACTOR" in
        "Phone (portrait, ~360dp wide)")
            LAYOUT_WIDTH="match_parent"
            CONTENT_PADDING="16dp"
            TEXT_SIZE_TITLE="20sp"
            TEXT_SIZE_BODY="14sp"
            COLUMNS=1
            SMALLEST_WIDTH=""
            ;;
        "Large phone / small tablet (sw480dp)")
            LAYOUT_WIDTH="match_parent"
            CONTENT_PADDING="24dp"
            TEXT_SIZE_TITLE="22sp"
            TEXT_SIZE_BODY="15sp"
            COLUMNS=1
            SMALLEST_WIDTH="sw480dp"
            ;;
        "Tablet (landscape, sw600dp)")
            LAYOUT_WIDTH="600dp"
            CONTENT_PADDING="32dp"
            TEXT_SIZE_TITLE="24sp"
            TEXT_SIZE_BODY="16sp"
            COLUMNS=2
            SMALLEST_WIDTH="sw600dp"
            ;;
        "Large tablet / TV (sw720dp)")
            LAYOUT_WIDTH="720dp"
            CONTENT_PADDING="48dp"
            TEXT_SIZE_TITLE="28sp"
            TEXT_SIZE_BODY="18sp"
            COLUMNS=2
            SMALLEST_WIDTH="sw720dp"
            ;;
    esac

    case "$ORIENTATION" in
        "portrait")  SCREEN_ORIENTATION="portrait" ;;
        "landscape") SCREEN_ORIENTATION="landscape" ;;
        *)           SCREEN_ORIENTATION="sensor" ;;
    esac
}

# ── Generate layout XML ───────────────────────────────────────────────────────
generate_layout_xml() {
    local layout_file="$1"

    case "$ACTIVITY_TYPE" in
        "Empty Activity (blank canvas)")
            cat > "$layout_file" << XML
<?xml version="1.0" encoding="utf-8"?>
<!--
    activity_main.xml
    Screen: ${SCREEN_FACTOR}
    Generated by android_project_builder.sh
-->
<ScrollView
    xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:app="http://schemas.android.com/apk/res-auto"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:fillViewport="true"
    android:background="?android:attr/windowBackground">

    <LinearLayout
        android:layout_width="${LAYOUT_WIDTH}"
        android:layout_height="wrap_content"
        android:layout_gravity="center_horizontal"
        android:orientation="vertical"
        android:padding="${CONTENT_PADDING}">

        <!-- App title -->
        <TextView
            android:id="@+id/textTitle"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:text="${APP_NAME}"
            android:textSize="${TEXT_SIZE_TITLE}"
            android:textStyle="bold"
            android:textColor="?android:attr/textColorPrimary"
            android:layout_marginBottom="12dp" />

        <!-- Status / welcome text -->
        <TextView
            android:id="@+id/textStatus"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:text="Ready."
            android:textSize="${TEXT_SIZE_BODY}"
            android:textColor="?android:attr/textColorSecondary"
            android:layout_marginBottom="24dp" />

        <!-- Primary action button -->
        <Button
            android:id="@+id/buttonPrimary"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:text="Get Started"
            android:layout_gravity="start"
            android:layout_marginBottom="16dp" />

    </LinearLayout>
</ScrollView>
XML
            ;;

        "Basic scrollable list (RecyclerView stub)")
            cat > "$layout_file" << XML
<?xml version="1.0" encoding="utf-8"?>
<!--
    activity_main.xml — RecyclerView stub
    Screen: ${SCREEN_FACTOR}
    Generated by android_project_builder.sh
-->
<LinearLayout
    xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="?android:attr/windowBackground">

    <!-- Toolbar / header area -->
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:padding="${CONTENT_PADDING}"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/textTitle"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="${APP_NAME}"
            android:textSize="${TEXT_SIZE_TITLE}"
            android:textStyle="bold"
            android:textColor="?android:attr/textColorPrimary" />

        <Button
            android:id="@+id/buttonAdd"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:text="+ Add" />
    </LinearLayout>

    <!-- Divider -->
    <View
        android:layout_width="match_parent"
        android:layout_height="1dp"
        android:background="?android:attr/listDivider" />

    <!-- Main list -->
    <androidx.recyclerview.widget.RecyclerView
        android:id="@+id/recyclerView"
        android:layout_width="${LAYOUT_WIDTH}"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:layout_gravity="center_horizontal"
        android:padding="${CONTENT_PADDING}"
        android:clipToPadding="false"
        android:scrollbars="vertical" />

    <!-- Empty state (show when list is empty) -->
    <TextView
        android:id="@+id/textEmpty"
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:gravity="center"
        android:text="Nothing here yet. Tap + Add to begin."
        android:textSize="${TEXT_SIZE_BODY}"
        android:textColor="?android:attr/textColorSecondary"
        android:visibility="gone" />

</LinearLayout>
XML
            ;;

        "Settings-style activity (PreferenceScreen stub)")
            cat > "$layout_file" << XML
<?xml version="1.0" encoding="utf-8"?>
<!--
    activity_main.xml — Settings/Preference container
    Screen: ${SCREEN_FACTOR}
    Generated by android_project_builder.sh
-->
<LinearLayout
    xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="?android:attr/windowBackground">

    <!-- Header -->
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:padding="${CONTENT_PADDING}"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/textTitle"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:text="Settings"
            android:textSize="${TEXT_SIZE_TITLE}"
            android:textStyle="bold"
            android:textColor="?android:attr/textColorPrimary" />
    </LinearLayout>

    <!-- PreferenceFragmentCompat container -->
    <FrameLayout
        android:id="@+id/settingsContainer"
        android:layout_width="${LAYOUT_WIDTH}"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:layout_gravity="center_horizontal" />

</LinearLayout>
XML
            ;;
    esac
}

# ── Generate additional resource files ────────────────────────────────────────
generate_strings_xml() {
    cat > "$1" << XML
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">${APP_NAME}</string>
    <string name="action_settings">Settings</string>
    <string name="btn_primary">Get Started</string>
    <string name="text_empty">Nothing here yet.</string>
</resources>
XML
}

generate_colors_xml() {
    cat > "$1" << XML
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="colorPrimary">#1976D2</color>
    <color name="colorPrimaryDark">#0D47A1</color>
    <color name="colorAccent">#FF5722</color>
    <color name="colorBackground">#FAFAFA</color>
    <color name="colorSurface">#FFFFFF</color>
    <color name="colorOnPrimary">#FFFFFF</color>
    <color name="colorOnBackground">#212121</color>
    <color name="colorSecondaryText">#757575</color>
</resources>
XML
}

generate_themes_xml() {
    cat > "$1" << XML
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="Theme.${APP_NAME}" parent="Theme.MaterialComponents.DayNight.DarkActionBar">
        <item name="colorPrimary">@color/colorPrimary</item>
        <item name="colorPrimaryDark">@color/colorPrimaryDark</item>
        <item name="colorAccent">@color/colorAccent</item>
        <item name="android:windowBackground">@color/colorBackground</item>
    </style>
</resources>
XML
}

# ── Permissions menu ─────────────────────────────────────────────────────────
#
#  SELECTED_PERMISSIONS is a space-separated list of internal tokens chosen
#  by the user.  generate_permission_xml() translates each token into the
#  correct <uses-permission> and <uses-feature> lines, taking MIN_SDK into
#  account where Android changed APIs between versions.
#
SELECTED_PERMISSIONS=""   # populated by gather_permissions()

gather_permissions() {
    section "Permissions"
    echo ""
    info "Select permission groups to include (enter numbers separated by spaces)."
    info "You can also enter  0  to skip permissions entirely."
    echo ""

    # ── Category list ────────────────────────────────────────────────────────
    echo -e "  ${BOLD}Connectivity${NC}"
    echo "    1)  Bluetooth (classic + BLE scan/connect)"
    echo "    2)  Wi-Fi state & scan"
    echo "    3)  Internet access (network socket)"
    echo "    4)  NFC"
    echo ""
    echo -e "  ${BOLD}Location${NC}"
    echo "    5)  Fine location (GPS)"
    echo "    6)  Coarse location (network/cell)"
    echo "    7)  Background location (runs while app is not visible)"
    echo ""
    echo -e "  ${BOLD}Camera & media input${NC}"
    echo "    8)  Camera"
    echo "    9)  Microphone / audio recording"
    echo "   10)  Infrared (IR blaster)   — uses-feature only, not all devices"
    echo ""
    echo -e "  ${BOLD}Storage & files${NC}"
    echo "   11)  Read media — images  (handles API split at 33)"
    echo "   12)  Read media — video   (handles API split at 33)"
    echo "   13)  Read media — audio   (handles API split at 33)"
    echo "   14)  Write to external storage (API ≤ 28 only; 29+ scoped by default)"
    echo "   15)  Manage all files  (MANAGE_EXTERNAL_STORAGE — requires Play approval)"
    echo ""
    echo -e "  ${BOLD}Telephony / SIM${NC}"
    echo "   16)  Read phone state (IMEI, network info)"
    echo "   17)  Read phone numbers (own SIM number)"
    echo "   18)  Send SMS"
    echo "   19)  Receive SMS"
    echo "   20)  Call phone"
    echo ""
    echo -e "  ${BOLD}Contacts & calendar${NC}"
    echo "   21)  Read contacts"
    echo "   22)  Write contacts"
    echo "   23)  Read calendar"
    echo "   24)  Write calendar"
    echo ""
    echo -e "  ${BOLD}Sensors & hardware${NC}"
    echo "   25)  Body sensors (heart rate, step counter)"
    echo "   26)  Activity recognition (step detection, vehicle detection)"
    echo "   27)  Use biometric / fingerprint prompt"
    echo ""
    echo -e "  ${BOLD}Notifications & background${NC}"
    echo "   28)  Post notifications (required API 33+)"
    echo "   29)  Receive boot completed (start on device boot)"
    echo "   30)  Foreground service"
    echo "   31)  Wake lock (keep CPU on)"
    echo ""
    echo -e "  ${BOLD}Other${NC}"
    echo "   32)  Vibrate"
    echo "   33)  Flashlight (camera torch)"
    echo "   34)  Set alarm / schedule exact alarm"
    echo "   35)  Use biometric hardware (unlock)"
    echo ""

    local raw_input
    read -rp "  Enter numbers (e.g.  1 3 8 11  or  0  to skip): " raw_input

    if [[ "$raw_input" == "0" || -z "$raw_input" ]]; then
        info "No permissions selected."
        SELECTED_PERMISSIONS=""
        return
    fi

    # Map numbers → tokens
    local tokens=""
    for num in $raw_input; do
        case "$num" in
            1)  tokens="$tokens BLUETOOTH" ;;
            2)  tokens="$tokens WIFI" ;;
            3)  tokens="$tokens INTERNET" ;;
            4)  tokens="$tokens NFC" ;;
            5)  tokens="$tokens LOCATION_FINE" ;;
            6)  tokens="$tokens LOCATION_COARSE" ;;
            7)  tokens="$tokens LOCATION_BACKGROUND" ;;
            8)  tokens="$tokens CAMERA" ;;
            9)  tokens="$tokens MICROPHONE" ;;
            10) tokens="$tokens INFRARED" ;;
            11) tokens="$tokens MEDIA_IMAGES" ;;
            12) tokens="$tokens MEDIA_VIDEO" ;;
            13) tokens="$tokens MEDIA_AUDIO" ;;
            14) tokens="$tokens WRITE_STORAGE" ;;
            15) tokens="$tokens MANAGE_FILES" ;;
            16) tokens="$tokens PHONE_STATE" ;;
            17) tokens="$tokens PHONE_NUMBERS" ;;
            18) tokens="$tokens SEND_SMS" ;;
            19) tokens="$tokens RECEIVE_SMS" ;;
            20) tokens="$tokens CALL_PHONE" ;;
            21) tokens="$tokens READ_CONTACTS" ;;
            22) tokens="$tokens WRITE_CONTACTS" ;;
            23) tokens="$tokens READ_CALENDAR" ;;
            24) tokens="$tokens WRITE_CALENDAR" ;;
            25) tokens="$tokens BODY_SENSORS" ;;
            26) tokens="$tokens ACTIVITY_RECOGNITION" ;;
            27) tokens="$tokens BIOMETRIC_PROMPT" ;;
            28) tokens="$tokens POST_NOTIFICATIONS" ;;
            29) tokens="$tokens RECEIVE_BOOT" ;;
            30) tokens="$tokens FOREGROUND_SERVICE" ;;
            31) tokens="$tokens WAKE_LOCK" ;;
            32) tokens="$tokens VIBRATE" ;;
            33) tokens="$tokens FLASHLIGHT" ;;
            34) tokens="$tokens SCHEDULE_ALARM" ;;
            35) tokens="$tokens USE_BIOMETRIC" ;;
            *)  warn "Unknown option: $num — ignored." ;;
        esac
    done

    SELECTED_PERMISSIONS="$tokens"

    echo ""
    ok "Permissions selected:"
    for tok in $SELECTED_PERMISSIONS; do
        echo "      • $tok"
    done
    echo ""

    # Warn about permissions that need Play Store justification
    for tok in $SELECTED_PERMISSIONS; do
        case "$tok" in
            MANAGE_FILES)
                warn "MANAGE_EXTERNAL_STORAGE requires a Play Store declaration/approval." ;;
            LOCATION_BACKGROUND)
                warn "ACCESS_BACKGROUND_LOCATION requires an additional Play Store approval since 2020." ;;
            PHONE_STATE)
                warn "READ_PHONE_STATE is flagged as sensitive — justify its use in Play Console." ;;
        esac
    done
}

# Build the XML block of permissions for insertion into the manifest
build_permission_xml() {
    # Returns multi-line XML string; caller captures it
    local xml=""
    local p

    for p in $SELECTED_PERMISSIONS; do
        case "$p" in

            BLUETOOTH)
                # API < 31: single BLUETOOTH permission
                # API 31+:  BLUETOOTH_SCAN + BLUETOOTH_CONNECT replace it
                if [ "$MIN_SDK" -lt 31 ]; then
                    xml="${xml}
    <!-- Bluetooth (classic) — required for API < 31 -->
    <uses-permission android:name=\"android.permission.BLUETOOTH\"
        android:maxSdkVersion=\"30\" />
    <uses-permission android:name=\"android.permission.BLUETOOTH_ADMIN\"
        android:maxSdkVersion=\"30\" />"
                fi
                xml="${xml}
    <!-- Bluetooth scan + connect — API 31+ -->
    <uses-permission android:name=\"android.permission.BLUETOOTH_SCAN\" />
    <uses-permission android:name=\"android.permission.BLUETOOTH_CONNECT\" />
    <uses-permission android:name=\"android.permission.BLUETOOTH_ADVERTISE\" />
    <uses-feature android:name=\"android.hardware.bluetooth\" android:required=\"false\" />
    <uses-feature android:name=\"android.hardware.bluetooth_le\" android:required=\"false\" />"
                ;;

            WIFI)
                xml="${xml}
    <!-- Wi-Fi state and scan -->
    <uses-permission android:name=\"android.permission.ACCESS_WIFI_STATE\" />
    <uses-permission android:name=\"android.permission.CHANGE_WIFI_STATE\" />
    <uses-permission android:name=\"android.permission.ACCESS_NETWORK_STATE\" />
    <uses-feature android:name=\"android.hardware.wifi\" android:required=\"false\" />"
                ;;

            INTERNET)
                xml="${xml}
    <!-- Internet / network sockets (normal permission — no runtime request needed) -->
    <uses-permission android:name=\"android.permission.INTERNET\" />"
                ;;

            NFC)
                xml="${xml}
    <!-- NFC -->
    <uses-permission android:name=\"android.permission.NFC\" />
    <uses-feature android:name=\"android.hardware.nfc\" android:required=\"false\" />"
                ;;

            LOCATION_FINE)
                xml="${xml}
    <!-- Fine location (GPS) -->
    <uses-permission android:name=\"android.permission.ACCESS_FINE_LOCATION\" />
    <uses-feature android:name=\"android.hardware.location.gps\" android:required=\"false\" />"
                ;;

            LOCATION_COARSE)
                xml="${xml}
    <!-- Coarse location (network / cell towers) -->
    <uses-permission android:name=\"android.permission.ACCESS_COARSE_LOCATION\" />
    <uses-feature android:name=\"android.hardware.location.network\" android:required=\"false\" />"
                ;;

            LOCATION_BACKGROUND)
                xml="${xml}
    <!-- Background location — requires Fine or Coarse to also be declared.
         Play Store requires a separate policy justification for this. -->
    <uses-permission android:name=\"android.permission.ACCESS_BACKGROUND_LOCATION\" />"
                ;;

            CAMERA)
                xml="${xml}
    <!-- Camera -->
    <uses-permission android:name=\"android.permission.CAMERA\" />
    <uses-feature android:name=\"android.hardware.camera\" android:required=\"false\" />
    <uses-feature android:name=\"android.hardware.camera.autofocus\" android:required=\"false\" />
    <uses-feature android:name=\"android.hardware.camera.front\" android:required=\"false\" />"
                ;;

            MICROPHONE)
                xml="${xml}
    <!-- Microphone / audio recording -->
    <uses-permission android:name=\"android.permission.RECORD_AUDIO\" />
    <uses-feature android:name=\"android.hardware.microphone\" android:required=\"false\" />"
                ;;

            INFRARED)
                xml="${xml}
    <!-- Infrared / IR blaster.  Not a runtime permission — hardware feature only.
         required=\"false\" so the app installs on devices without IR. -->
    <uses-feature android:name=\"android.hardware.consumerir\" android:required=\"false\" />"
                ;;

            MEDIA_IMAGES)
                if [ "$MIN_SDK" -lt 33 ]; then
                    xml="${xml}
    <!-- Read images from external storage — API < 33 -->
    <uses-permission android:name=\"android.permission.READ_EXTERNAL_STORAGE\"
        android:maxSdkVersion=\"32\" />"
                fi
                xml="${xml}
    <!-- Read images — API 33+ (scoped media permission) -->
    <uses-permission android:name=\"android.permission.READ_MEDIA_IMAGES\" />"
                ;;

            MEDIA_VIDEO)
                if [ "$MIN_SDK" -lt 33 ]; then
                    xml="${xml}
    <!-- Read video from external storage — API < 33 -->
    <uses-permission android:name=\"android.permission.READ_EXTERNAL_STORAGE\"
        android:maxSdkVersion=\"32\" />"
                fi
                xml="${xml}
    <!-- Read video — API 33+ -->
    <uses-permission android:name=\"android.permission.READ_MEDIA_VIDEO\" />"
                ;;

            MEDIA_AUDIO)
                if [ "$MIN_SDK" -lt 33 ]; then
                    xml="${xml}
    <!-- Read audio from external storage — API < 33 -->
    <uses-permission android:name=\"android.permission.READ_EXTERNAL_STORAGE\"
        android:maxSdkVersion=\"32\" />"
                fi
                xml="${xml}
    <!-- Read audio — API 33+ -->
    <uses-permission android:name=\"android.permission.READ_MEDIA_AUDIO\" />"
                ;;

            WRITE_STORAGE)
                xml="${xml}
    <!-- Write to external storage.
         Scoped storage (API 29+) makes this a no-op above API 28;
         maxSdkVersion keeps it off newer devices automatically. -->
    <uses-permission android:name=\"android.permission.WRITE_EXTERNAL_STORAGE\"
        android:maxSdkVersion=\"28\" />"
                ;;

            MANAGE_FILES)
                xml="${xml}
    <!-- Manage all files (API 30+).
         REQUIRES Play Store policy approval — do not ship without justification. -->
    <uses-permission android:name=\"android.permission.MANAGE_EXTERNAL_STORAGE\" />"
                ;;

            PHONE_STATE)
                xml="${xml}
    <!-- Read phone state: network operator, IMEI (API 29+: READ_PHONE_STATE
         no longer gives IMEI; use READ_PRIVILEGED_PHONE_STATE for that,
         which is system-app only). -->
    <uses-permission android:name=\"android.permission.READ_PHONE_STATE\" />
    <uses-feature android:name=\"android.hardware.telephony\" android:required=\"false\" />"
                ;;

            PHONE_NUMBERS)
                xml="${xml}
    <!-- Read own phone number(s) from SIM -->
    <uses-permission android:name=\"android.permission.READ_PHONE_NUMBERS\" />
    <uses-feature android:name=\"android.hardware.telephony\" android:required=\"false\" />"
                ;;

            SEND_SMS)
                xml="${xml}
    <!-- Send SMS -->
    <uses-permission android:name=\"android.permission.SEND_SMS\" />
    <uses-feature android:name=\"android.hardware.telephony\" android:required=\"false\" />"
                ;;

            RECEIVE_SMS)
                xml="${xml}
    <!-- Receive / read incoming SMS -->
    <uses-permission android:name=\"android.permission.RECEIVE_SMS\" />
    <uses-permission android:name=\"android.permission.READ_SMS\" />
    <uses-feature android:name=\"android.hardware.telephony\" android:required=\"false\" />"
                ;;

            CALL_PHONE)
                xml="${xml}
    <!-- Initiate phone calls directly (dangerous permission) -->
    <uses-permission android:name=\"android.permission.CALL_PHONE\" />
    <uses-feature android:name=\"android.hardware.telephony\" android:required=\"false\" />"
                ;;

            READ_CONTACTS)
                xml="${xml}
    <!-- Read device contacts -->
    <uses-permission android:name=\"android.permission.READ_CONTACTS\" />"
                ;;

            WRITE_CONTACTS)
                xml="${xml}
    <!-- Write / modify device contacts -->
    <uses-permission android:name=\"android.permission.WRITE_CONTACTS\" />"
                ;;

            READ_CALENDAR)
                xml="${xml}
    <!-- Read calendar events -->
    <uses-permission android:name=\"android.permission.READ_CALENDAR\" />"
                ;;

            WRITE_CALENDAR)
                xml="${xml}
    <!-- Write / create calendar events -->
    <uses-permission android:name=\"android.permission.WRITE_CALENDAR\" />"
                ;;

            BODY_SENSORS)
                xml="${xml}
    <!-- Body sensors: heart rate, step counter (wearables / fitness) -->
    <uses-permission android:name=\"android.permission.BODY_SENSORS\" />
    <uses-feature android:name=\"android.hardware.sensor.heartrate\" android:required=\"false\" />
    <uses-feature android:name=\"android.hardware.sensor.stepcounter\" android:required=\"false\" />"
                ;;

            ACTIVITY_RECOGNITION)
                xml="${xml}
    <!-- Physical activity recognition (API 29+) -->
    <uses-permission android:name=\"android.permission.ACTIVITY_RECOGNITION\" />"
                ;;

            BIOMETRIC_PROMPT)
                xml="${xml}
    <!-- Biometric prompt (fingerprint / face unlock) — no runtime permission,
         but USE_BIOMETRIC is required to call BiometricPrompt -->
    <uses-permission android:name=\"android.permission.USE_BIOMETRIC\" />
    <uses-feature android:name=\"android.hardware.fingerprint\" android:required=\"false\" />"
                ;;

            POST_NOTIFICATIONS)
                xml="${xml}
    <!-- Post notifications — runtime permission required on API 33+ -->
    <uses-permission android:name=\"android.permission.POST_NOTIFICATIONS\" />"
                ;;

            RECEIVE_BOOT)
                xml="${xml}
    <!-- Start app / service on device boot -->
    <uses-permission android:name=\"android.permission.RECEIVE_BOOT_COMPLETED\" />"
                ;;

            FOREGROUND_SERVICE)
                xml="${xml}
    <!-- Run a foreground service (shows persistent notification) -->
    <uses-permission android:name=\"android.permission.FOREGROUND_SERVICE\" />"
                ;;

            WAKE_LOCK)
                xml="${xml}
    <!-- Prevent CPU sleeping during background work -->
    <uses-permission android:name=\"android.permission.WAKE_LOCK\" />"
                ;;

            VIBRATE)
                xml="${xml}
    <!-- Control device vibrator (normal permission) -->
    <uses-permission android:name=\"android.permission.VIBRATE\" />"
                ;;

            FLASHLIGHT)
                xml="${xml}
    <!-- Camera torch / flashlight (normal permission) -->
    <uses-permission android:name=\"android.permission.FLASHLIGHT\" />
    <uses-feature android:name=\"android.hardware.camera.flash\" android:required=\"false\" />"
                ;;

            SCHEDULE_ALARM)
                xml="${xml}
    <!-- Schedule exact alarms (API 31+: user must grant via system settings) -->
    <uses-permission android:name=\"android.permission.SET_ALARM\" />
    <uses-permission android:name=\"android.permission.SCHEDULE_EXACT_ALARM\" />"
                ;;

            USE_BIOMETRIC)
                xml="${xml}
    <!-- Use biometric hardware for authentication -->
    <uses-permission android:name=\"android.permission.USE_BIOMETRIC\" />
    <uses-feature android:name=\"android.hardware.fingerprint\" android:required=\"false\" />"
                ;;

        esac
    done

    printf '%s' "$xml"
}

generate_manifest() {
    local pkg_path
    pkg_path=$(echo "$PACKAGE_NAME" | tr '.' '/')

    # Build the permission block now so we can embed it as a variable
    local PERM_BLOCK=""
    if [ -n "$SELECTED_PERMISSIONS" ]; then
        PERM_BLOCK="$(build_permission_xml)"
    fi

    # Write manifest — permission block injected between manifest open tag
    # and <application>; here-doc uses double-quotes so variables expand.
    {
        echo '<?xml version="1.0" encoding="utf-8"?>'
        echo '<manifest xmlns:android="http://schemas.android.com/apk/res/android"'
        echo "    package=\"${PACKAGE_NAME}\">"
        if [ -n "$PERM_BLOCK" ]; then
            echo ""
            echo "    <!-- ═══════════════════════════════════════════════"
            echo "         Permissions — generated by android_project_builder.sh"
            echo "         Dangerous permissions (marked ★) require runtime"
            echo "         requests via ActivityCompat.requestPermissions()"
            echo "         ═══════════════════════════════════════════════ -->"
            printf '%s\n' "$PERM_BLOCK"
            echo ""
        fi
        cat << APPBLOCK

    <application
        android:allowBackup="true"
        android:icon="@mipmap/ic_launcher"
        android:label="@string/app_name"
        android:roundIcon="@mipmap/ic_launcher_round"
        android:supportsRtl="true"
        android:theme="@style/Theme.${APP_NAME}">

        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:screenOrientation="${SCREEN_ORIENTATION}">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

    </application>

</manifest>
APPBLOCK
    } > "$1"
}

generate_main_activity() {
    local pkg_path
    pkg_path=$(echo "$PACKAGE_NAME" | tr '.' '/')

    cat > "$1" << JAVA
package ${PACKAGE_NAME};

import android.os.Bundle;
import android.widget.Button;
import android.widget.TextView;
import androidx.appcompat.app.AppCompatActivity;

/**
 * MainActivity — generated by android_project_builder.sh
 * App: ${APP_NAME}
 * Screen: ${SCREEN_FACTOR}
 */
public class MainActivity extends AppCompatActivity {

    private TextView textStatus;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

        textStatus = findViewById(R.id.textStatus);

        Button btnPrimary = findViewById(R.id.buttonPrimary);
        if (btnPrimary != null) {
            btnPrimary.setOnClickListener(v -> {
                textStatus.setText("Button pressed!");
            });
        }
    }
}
JAVA
}

generate_build_gradle_app() {
    cat > "$1" << GRADLE
plugins {
    id 'com.android.application'
}

android {
    namespace '${PACKAGE_NAME}'
    compileSdk ${COMPILE_SDK}

    defaultConfig {
        applicationId '${PACKAGE_NAME}'
        minSdk ${MIN_SDK}
        targetSdk ${TARGET_SDK}
        versionCode ${VERSION_CODE}
        versionName '${VERSION_NAME}'
    }

    buildTypes {
        debug {
            applicationIdSuffix '.debug'
            versionNameSuffix '-debug'
            debuggable true
            minifyEnabled false
        }
        release {
            minifyEnabled true
            shrinkResources true
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
            // For a signed release, configure signingConfig here or via
            //   ./gradlew assembleRelease -PKEYSTORE_PATH=... etc.
        }
    }

    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
}

dependencies {
    implementation 'androidx.appcompat:appcompat:1.7.0'
    implementation 'com.google.android.material:material:1.12.0'
    implementation 'androidx.constraintlayout:constraintlayout:2.1.4'
    implementation 'androidx.recyclerview:recyclerview:1.3.2'
}
GRADLE
}

generate_build_gradle_root() {
    cat > "$1" << GRADLE
// Top-level build file
plugins {
    id 'com.android.application' version '8.2.0' apply false
}
GRADLE
}

generate_settings_gradle() {
    cat > "$1" << GRADLE
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = '${APP_NAME}'
include ':app'
GRADLE
}

generate_gradle_properties() {
    cat > "$1" << PROPS
# Project-wide Gradle properties
# Tuned for: AMD Athlon II X2 215 (dual-core, limited RAM)
android.useAndroidX=true
android.enableJetifier=true
org.gradle.jvmargs=-Xmx1536m -XX:MaxMetaspaceSize=256m
org.gradle.daemon=true
org.gradle.parallel=false
org.gradle.configureondemand=false
PROPS
}

generate_gradlew() {
    cat > "$1" << 'GRADLEW'
#!/bin/sh
# Gradle wrapper launcher (generated by android_project_builder.sh)
set -e
APP_HOME="$(cd "$(dirname "$0")" && pwd -P)"
exec java \
  -classpath "$APP_HOME/gradle/wrapper/gradle-wrapper.jar" \
  "-Dorg.gradle.appname=gradlew" \
  org.gradle.wrapper.GradleWrapperMain "$@"
GRADLEW
    chmod +x "$1"
}

generate_wrapper_properties() {
    cat > "$1" << PROPS
distributionBase=GRADLE_USER_HOME
distributionPath=wrapper/dists
distributionUrl=https\://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip
zipStoreBase=GRADLE_USER_HOME
zipStorePath=wrapper/dists
PROPS
}

generate_proguard_rules() {
    cat > "$1" << RULES
# Add project-specific ProGuard rules here.
# By default, the flags in the AGP are applied.
-keepattributes *Annotation*
-keepattributes SourceFile,LineNumberTable
-keep public class * extends android.app.Activity
-keep public class * extends android.app.Application
RULES
}

# ── Create project structure ──────────────────────────────────────────────────
create_project_structure() {
    section "Creating project structure"

    local pkg_path
    pkg_path=$(echo "$PACKAGE_NAME" | tr '.' '/')
    local SRC="$PROJECT_DIR/app/src/main"
    local JAVA_SRC="$SRC/java/$pkg_path"
    local RES="$SRC/res"

    echo ""
    info "Creating directories..."

    mkdir -p "$JAVA_SRC"
    mkdir -p "$RES/layout"
    mkdir -p "$RES/values"
    mkdir -p "$RES/drawable"
    mkdir -p "$RES/mipmap-hdpi"
    mkdir -p "$RES/mipmap-mdpi"
    mkdir -p "$RES/mipmap-xhdpi"
    mkdir -p "$RES/mipmap-xxhdpi"
    mkdir -p "$PROJECT_DIR/app/src/debug/res/values"
    mkdir -p "$PROJECT_DIR/gradle/wrapper"

    # Screen-size–specific resource directories
    if [ -n "$SMALLEST_WIDTH" ]; then
        mkdir -p "$RES/layout-${SMALLEST_WIDTH}"
    fi

    ok "Directories created"

    echo ""
    info "Writing source files..."

    # Layout
    generate_layout_xml "$RES/layout/activity_main.xml"
    ok "res/layout/activity_main.xml"

    # If tablet/TV, also write a landscape variant
    if [ -n "$SMALLEST_WIDTH" ]; then
        generate_layout_xml "$RES/layout-${SMALLEST_WIDTH}/activity_main.xml"
        ok "res/layout-${SMALLEST_WIDTH}/activity_main.xml"
    fi

    # Resources
    generate_strings_xml "$RES/values/strings.xml"
    ok "res/values/strings.xml"

    generate_colors_xml "$RES/values/colors.xml"
    ok "res/values/colors.xml"

    generate_themes_xml "$RES/values/themes.xml"
    ok "res/values/themes.xml"

    # Debug resource overrides
    cat > "$PROJECT_DIR/app/src/debug/res/values/strings.xml" << XML
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">${APP_NAME} [DEBUG]</string>
</resources>
XML
    ok "src/debug/res/values/strings.xml (debug label)"

    # Manifest
    generate_manifest "$SRC/AndroidManifest.xml"
    ok "AndroidManifest.xml"

    # Java source
    generate_main_activity "$JAVA_SRC/MainActivity.java"
    ok "MainActivity.java"

    # Gradle files
    generate_build_gradle_app "$PROJECT_DIR/app/build.gradle"
    ok "app/build.gradle"

    generate_build_gradle_root "$PROJECT_DIR/build.gradle"
    ok "build.gradle (root)"

    generate_settings_gradle "$PROJECT_DIR/settings.gradle"
    ok "settings.gradle"

    generate_gradle_properties "$PROJECT_DIR/gradle.properties"
    ok "gradle.properties"

    generate_proguard_rules "$PROJECT_DIR/app/proguard-rules.pro"
    ok "proguard-rules.pro"

    # .gitignore
    cat > "$PROJECT_DIR/.gitignore" << 'GIT'
*.iml
.gradle/
/local.properties
/.idea/
.DS_Store
/build/
/app/build/
captures/
.externalNativeBuild/
.cxx/
*.jks
GIT
    ok ".gitignore"

    # local.properties (SDK path)
    echo "sdk.dir=$ANDROID_SDK_ROOT" > "$PROJECT_DIR/local.properties"
    ok "local.properties"
}

# ── Gradle wrapper download ───────────────────────────────────────────────────
setup_gradle_wrapper() {
    section "Gradle wrapper setup"

    generate_gradlew "$PROJECT_DIR/gradlew"
    ok "gradlew launcher"

    generate_wrapper_properties "$PROJECT_DIR/gradle/wrapper/gradle-wrapper.properties"
    ok "gradle-wrapper.properties"

    local JAR="$PROJECT_DIR/gradle/wrapper/gradle-wrapper.jar"
    local JAR_OK=false
    if [ -f "$JAR" ] && unzip -t "$JAR" >/dev/null 2>&1; then
        JAR_OK=true
    fi

    if [ "$JAR_OK" = false ]; then
        rm -f "$JAR"
        info "Downloading gradle-wrapper.jar..."
        wget -q --show-progress \
            "https://github.com/gradle/gradle/raw/v${GRADLE_VERSION}.0/gradle/wrapper/gradle-wrapper.jar" \
            -O "$JAR"
        if ! unzip -t "$JAR" >/dev/null 2>&1; then
            err "Download failed or corrupt jar."
            info "Manual download URL:"
            echo "    https://github.com/gradle/gradle/raw/v${GRADLE_VERSION}.0/gradle/wrapper/gradle-wrapper.jar"
            echo "    Place it at: $JAR"
            rm -f "$JAR"
            exit 1
        fi
        ok "gradle-wrapper.jar downloaded and verified"
    else
        ok "gradle-wrapper.jar already present"
    fi
}

# ── Build menu ────────────────────────────────────────────────────────────────
build_menu() {
    section "Build"

    numbered_menu "What would you like to build?" BUILD_CHOICE \
        "Debug APK only" \
        "Release APK only (unsigned)" \
        "Both Debug and Release" \
        "Skip build (set up files only)"

    cd "$PROJECT_DIR"

    # Stop stale daemons before build (important on low-RAM hardware)
    bash gradlew --stop 2>/dev/null || true

    case "$BUILD_CHOICE" in
        "Debug APK only")
            info "Building debug APK..."
            bash gradlew assembleDebug
            show_apk_location "debug"
            ;;
        "Release APK only (unsigned)")
            info "Building release APK (unsigned)..."
            bash gradlew assembleRelease
            show_apk_location "release"
            ;;
        "Both Debug and Release")
            info "Building debug APK..."
            bash gradlew assembleDebug
            info "Building release APK (unsigned)..."
            bash gradlew assembleRelease
            show_apk_location "both"
            ;;
        "Skip build (set up files only)")
            info "Skipping build. Run later with:"
            echo "    cd $PROJECT_DIR"
            echo "    bash gradlew assembleDebug"
            echo "    bash gradlew assembleRelease"
            ;;
    esac
}

show_apk_location() {
    local mode="$1"
    echo ""
    ok "Build complete! APK location(s):"
    if [[ "$mode" == "debug" || "$mode" == "both" ]]; then
        local debug_apk
        debug_apk=$(find "$PROJECT_DIR/app/build/outputs/apk/debug" -name "*.apk" 2>/dev/null | head -1)
        [ -n "$debug_apk" ] && echo "    Debug   : $debug_apk"
    fi
    if [[ "$mode" == "release" || "$mode" == "both" ]]; then
        local rel_apk
        rel_apk=$(find "$PROJECT_DIR/app/build/outputs/apk/release" -name "*.apk" 2>/dev/null | head -1)
        [ -n "$rel_apk" ] && echo "    Release : $rel_apk"
    fi
}

# ── Optional: sign release APK ────────────────────────────────────────────────
optional_sign_release() {
    local rel_apk
    rel_apk=$(find "$PROJECT_DIR/app/build/outputs/apk/release" -name "*.apk" 2>/dev/null | head -1)
    [ -z "$rel_apk" ] && return

    echo ""
    if yes_no "Sign the release APK with a keystore?"; then
        local KEYSTORE="$PROJECT_DIR/${APP_NAME}.jks"
        if [ ! -f "$KEYSTORE" ]; then
            info "Generating new keystore at $KEYSTORE ..."
            keytool -genkey -v \
                -keystore "$KEYSTORE" \
                -alias "$APP_NAME" \
                -keyalg RSA \
                -keysize 2048 \
                -validity 10000 \
                -dname "CN=${APP_NAME}, OU=Dev, O=Mark Harrington, L=Unknown, ST=Unknown, C=GB"
        else
            ok "Keystore already exists: $KEYSTORE"
        fi

        local SIGNED_APK
        SIGNED_APK="${rel_apk%.apk}-signed.apk"
        local ALIGNED_APK
        ALIGNED_APK="${rel_apk%.apk}-aligned.apk"
        local APKSIGNER="$ANDROID_SDK_ROOT/build-tools/$BUILD_TOOLS_VER/apksigner"
        local ZIPALIGN="$ANDROID_SDK_ROOT/build-tools/$BUILD_TOOLS_VER/zipalign"

        info "Aligning APK..."
        "$ZIPALIGN" -v 4 "$rel_apk" "$ALIGNED_APK"

        info "Signing APK..."
        "$APKSIGNER" sign \
            --ks "$KEYSTORE" \
            --ks-key-alias "$APP_NAME" \
            --out "$SIGNED_APK" \
            "$ALIGNED_APK"
        rm -f "$ALIGNED_APK"

        ok "Signed APK: $SIGNED_APK"
    fi
}

# ── Summary ───────────────────────────────────────────────────────────────────
print_summary() {
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║   ✅  ALL DONE                                           ║${NC}"
    echo -e "${GREEN}╠══════════════════════════════════════════════════════════╣${NC}"
    echo -e "${GREEN}║${NC}  Project  : ${APP_NAME}"
    echo -e "${GREEN}║${NC}  Package  : ${PACKAGE_NAME}"
    echo -e "${GREEN}║${NC}  Min SDK  : ${MIN_SDK}   |   Target: ${TARGET_SDK}"
    echo -e "${GREEN}║${NC}  Screen   : ${SCREEN_FACTOR}"
    echo -e "${GREEN}║${NC}  Location : ${PROJECT_DIR}"
    if [ -n "$SELECTED_PERMISSIONS" ]; then
        echo -e "${GREEN}╠══════════════════════════════════════════════════════════╣${NC}"
        echo -e "${GREEN}║${NC}  Permissions included:"
        for tok in $SELECTED_PERMISSIONS; do
            echo -e "${GREEN}║${NC}    • $tok"
        done
    fi
    echo -e "${GREEN}╠══════════════════════════════════════════════════════════╣${NC}"
    echo -e "${GREEN}║${NC}  Useful commands:"
    echo -e "${GREEN}║${NC}    cd $PROJECT_DIR"
    echo -e "${GREEN}║${NC}    bash gradlew assembleDebug      # debug build"
    echo -e "${GREEN}║${NC}    bash gradlew assembleRelease    # release build"
    echo -e "${GREEN}║${NC}    bash gradlew clean              # clean build dir"
    echo -e "${GREEN}║${NC}    bash gradlew dependencies       # show dep tree"
    echo -e "${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    print_banner
    preflight_check
    gather_project_info
    gather_permissions
    derive_layout_params
    create_project_structure
    setup_gradle_wrapper
    build_menu
    optional_sign_release
    print_summary
}

main "$@"
