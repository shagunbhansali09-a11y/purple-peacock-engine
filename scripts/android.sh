#!/usr/bin/env bash
# Virtual phone helpers. Logs of this repo are public: print states and counts only,
# never app names, screen text, addresses or results.
#   android.sh setup            install the emulator and create the phone
#   android.sh boot             start it and wait until it answers
#   android.sh install <dir>    install the app files found in <dir>/target and <dir>/crawler
#   android.sh stop             clean shutdown, so sign-ins are written to disk
set -euo pipefail
export ANDROID_HOME="${ANDROID_HOME:-/usr/local/lib/android/sdk}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
export ANDROID_SERIAL=emulator-5554
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
IMAGE="system-images;android-34;google_apis;x86_64"
AVD=pp
WORK="${WORK:-$PWD/work}"; mkdir -p "$WORK"
log() { printf '[%s] %s\n' "$(date -u +%T)" "$*"; }
die() { echo "::error::$*"; exit 1; }
sh_() { timeout 60 adb shell "$@" 2>/dev/null | tr -d '\r' || true; }

case "${1:-}" in
  setup)
    sudo chmod 666 /dev/kvm || die "No hardware acceleration on this machine."
    # The GitHub machine is short on disk; drop toolchains a crawl never uses.
    [ "${GITHUB_ACTIONS:-}" != true ] || sudo rm -rf /usr/share/dotnet /opt/ghc /usr/local/.ghcup /usr/share/swift
    yes 2>/dev/null | sdkmanager --licenses > /dev/null 2>&1 || true
    sdkmanager --install platform-tools emulator "$IMAGE" > "$WORK/sdk.log" 2>&1 || die "Android download failed."
    mkdir -p "$ANDROID_AVD_HOME"
    if [ ! -d "$ANDROID_AVD_HOME/$AVD.avd" ]; then
      echo no | avdmanager create avd -n "$AVD" -k "$IMAGE" -d pixel_5 > "$WORK/avd.log" 2>&1 || die "Could not create the phone."
      { echo "hw.ramSize=3584"; echo "disk.dataPartition.size=5G"; echo "hw.keyboard=yes"; } >> "$ANDROID_AVD_HOME/$AVD.avd/config.ini"
    fi
    log "Phone ready to start." ;;
  boot)
    t=$SECONDS
    nohup emulator -avd "$AVD" -port 5554 -no-window -no-audio -no-boot-anim -no-snapshot -camera-back none \
      -gpu swiftshader_indirect -timezone Asia/Kolkata > "$WORK/emulator.log" 2>&1 &
    sleep 5; pgrep -f "avd $AVD" > /dev/null || { cp "$WORK/emulator.log" "$WORK/emulator_failed.log"; die "The phone stopped right after starting."; }
    timeout 300 adb wait-for-device || die "The phone did not start."
    until [ "$(sh_ getprop sys.boot_completed)" = 1 ]; do
      [ $((SECONDS - t)) -lt 400 ] || die "The phone did not finish starting."; sleep 2
    done
    for k in window_animation_scale transition_animation_scale animator_duration_scale; do sh_ settings put global $k 0; done
    sh_ settings put global hide_error_dialogs 1
    sh_ cmd location set-location-enabled true
    # A smaller screen is less to draw; the crawler reads text, not pixels.
    sh_ wm size 720x1560; sh_ wm density 290
    sh_ svc power stayon true; sh_ wm dismiss-keyguard
    [ "$(sh_ cmd location is-location-enabled)" = true ] || echo "::warning::The phone's location is still off."
    # First-boot work keeps the phone busy; wait until it calms down (up to 2 minutes).
    for _ in $(seq 24); do
      l="$(sh_ cut -d. -f1 /proc/loadavg)"; [ "${l:-99}" -gt 6 ] || break; sleep 5
    done
    log "Phone started in $((SECONDS - t))s." ;;
  install)
    adb install-multiple -r -g "$2"/target/*.apk > "$WORK/install.log" 2>&1 || die "The shopping app did not install."
    # Each build has its own signing key, so replace the crawler instead of updating it.
    adb uninstall com.purplepeacock > /dev/null 2>&1 || true
    adb install -g "$2"/crawler/*.apk >> "$WORK/install.log" 2>&1 || die "The crawler did not install."
    sh_ settings put secure enabled_accessibility_services com.purplepeacock/com.purplepeacock.PurplePeacockService
    sh_ settings put secure accessibility_enabled 1
    sleep 3
    [[ "$(sh_ dumpsys accessibility)" == *purplepeacock* ]] || die "The crawler service did not turn on."
    log "Apps installed, crawler service on." ;;
  stop)
    sh_ sync; adb emu kill > /dev/null 2>&1 || true
    for _ in $(seq 90); do pgrep -f "avd $AVD" > /dev/null || break; sleep 1; done
    log "Phone stopped." ;;
  *) die "Unknown step." ;;
esac
