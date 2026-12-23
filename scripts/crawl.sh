#!/usr/bin/env bash
# Run one crawl on the started phone. Results and diagnostics go to $WORK/out only;
# the workflow sends that folder to the private repo.
# Usage: crawl.sh <private repo folder> <folder with app files>
# Exit codes: 0 finished, 3 did not finish in time, 4 the shopping app wants a sign-in.
set -euo pipefail
export ANDROID_SERIAL=emulator-5554
export PATH="${ANDROID_HOME:-/usr/local/lib/android/sdk}/platform-tools:$PATH"
WORK="${WORK:-$PWD/work}"; OUT="$WORK/out"; mkdir -p "$OUT"
# shellcheck disable=SC1091
source "$1/config/job.env"
AAPT="$(ls "${ANDROID_HOME:-/usr/local/lib/android/sdk}"/build-tools/*/aapt2 | tail -1)"
PKG="$("$AAPT" dump packagename "$2/target/base.apk")"
echo "::add-mask::$PKG"
log() { printf '[%s] %s\n' "$(date -u +%T)" "$*"; }
sh_() { timeout 60 adb shell "$@" 2>/dev/null | tr -d '\r' || true; }
snap() {
  timeout 30 adb exec-out screencap -p > "$OUT/$1.png" 2>/dev/null || true
  sh_ uiautomator dump /sdcard/w.xml > /dev/null; timeout 30 adb pull /sdcard/w.xml "$OUT/$1.xml" > /dev/null 2>&1 || true
}
finish() {
  adb logcat -d -t 3000 > "$OUT/logcat.txt" 2>/dev/null || true
  for f in $(sh_ ls /sdcard/Download | grep '^purple_peacock_run.*\.csv$' || true); do adb pull "/sdcard/Download/$f" "$OUT/" > /dev/null 2>&1 || true; done
  adb pull /sdcard/Android/data/com.purplepeacock/files/dumps "$OUT/dumps" > /dev/null 2>&1 || true
}
trap finish EXIT

t=$SECONDS
sh_ am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$(sh_ cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$PKG" | tail -1)" > "$OUT/launch.txt"
log "Shopping app opened in $((SECONDS - t))s."
sleep 20; snap 1_opened
# Tap the centre of the first element whose text or description is exactly $2, on saved screen $1.
tap() {
  local b
  b="$(grep -oE "<node[^>]*(text|content-desc)=\"$2\"[^>]*>" "$OUT/$1.xml" 2>/dev/null | grep -oE 'bounds="[^"]+"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')"
  [ -n "$b" ] || return 1
  # shellcheck disable=SC2086
  set -- $b; sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
}
signin_screen() { grep -qiE 'enter (your )?(mobile|phone) number' "$OUT/$1.xml" 2>/dev/null; }
if signin_screen 1_opened; then
  log "The shopping app offers a sign-in; using its Skip button."
  cp "$OUT/1_opened.xml" "$OUT/1b_skipped.xml"
  # The first tap can be swallowed while the screen is still settling or a keyboard is open.
  for _ in 1 2 3; do
    tap 1b_skipped Skip || { log "No Skip button."; exit 4; }
    sleep 12; snap 1b_skipped
    signin_screen 1b_skipped || break
  done
  ! signin_screen 1b_skipped || { log "The shopping app insists on a sign-in."; exit 4; }
  sleep 10; snap 1c_home
fi

adb logcat -c || true
sh_ "am start -n com.purplepeacock/.MainActivity --ez autostart true --es pkg '$PKG' --es pincodes '$PINCODES' --es skus '$PRODUCTS' --ei scrolls ${SCROLLS:-1}" > /dev/null
t=$SECONDS; limit=$(( ${CRAWL_TIMEOUT_MIN:-60} * 60 ))
while :; do
  line="$(adb logcat -d -s PurplePeacockRun:I 2>/dev/null | grep -oE 'RUN_(DONE saved=[0-9]+ errors=[0-9]+|REFUSED)' | tail -1 || true)"
  case "$line" in
    RUN_DONE*) snap 2_done; log "Crawl ended after $((SECONDS - t))s: ${line#RUN_DONE }"; exit 0 ;;
    RUN_REFUSED) snap 2_refused; echo "::error::The crawler refused to start."; exit 1 ;;
  esac
  [ $((SECONDS - t)) -lt "$limit" ] || { snap 2_timeout; echo "::error::Crawl did not finish in time."; exit 3; }
  sleep 5
done
