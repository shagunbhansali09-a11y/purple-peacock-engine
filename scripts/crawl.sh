#!/usr/bin/env bash
# Run one crawl on the started phone. Results and diagnostics go to $WORK/out only;
# the workflow sends that folder to the private repo.
# Each location is crawled on its own, with the phone's GPS moved there first.
# Usage: crawl.sh <private repo folder> <folder with app files> <locations.tsv from locate.py>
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
  # An animated screen can make the dump fail, so remove the old file: never read a stale screen.
  rm -f "$OUT/$1.xml"
  for _ in 1 2 3; do
    sh_ rm -f /sdcard/w.xml > /dev/null; sh_ uiautomator dump /sdcard/w.xml > /dev/null
    timeout 30 adb pull /sdcard/w.xml "$OUT/$1.xml" > /dev/null 2>&1 && break
  done || true
}
finish() {
  adb logcat -d -t 3000 > "$OUT/logcat.txt" 2>/dev/null || true
  for f in $(sh_ ls /sdcard/Download | grep '^purple_peacock_run.*\.csv$' || true); do adb pull "/sdcard/Download/$f" "$OUT/" > /dev/null 2>&1 || true; done
  adb pull /sdcard/Android/data/com.purplepeacock/files/dumps "$OUT/dumps" > /dev/null 2>&1 || true
}
merge() {
  local f; echo "$HEADER" > "$OUT/results.csv"
  for f in "$OUT"/purple_peacock_run*.csv; do [ ! -f "$f" ] || tail -n +2 "$f" >> "$OUT/results.csv"; done
  [ ! -f "$OUT/skipped.csv" ] || cat "$OUT/skipped.csv" >> "$OUT/results.csv"
}
trap 'stop_gps; finish; merge' EXIT

# Tap the centre of the first element whose text or description is exactly $2, on saved screen $1.
tap() {
  local b
  b="$(grep -oE "<node[^>]*(text|content-desc)=\"$2\"[^>]*>" "$OUT/$1.xml" 2>/dev/null | grep -oE 'bounds="[^"]+"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')"
  [ -n "$b" ] || return 1
  # shellcheck disable=SC2086
  set -- $b; sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
}
HEADER='run_id,location_input,resolved_location,search_query,rank,name,pack_size,selling_price,mrp,discount_pct,in_stock,is_ad,status,error_message,scraped_at'
error_row() { printf '"","%s","","",0,"[ERROR]","",,,0,false,false,"ERROR","%s","%s"\n' "${1//\"/\"\"}" "$2" "$(TZ=Asia/Kolkata date +%FT%T)" >> "$OUT/skipped.csv"; }
# The phone only takes a GPS point while something is asking for it, so keep sending the current one.
GPS_PID=""
stop_gps() { [ -z "$GPS_PID" ] || { kill "$GPS_PID"; wait "$GPS_PID"; } 2>/dev/null || true; GPS_PID=""; }
set_gps() {  # <latitude> <longitude>
  stop_gps
  [[ "$(adb emu geo fix "$2" "$1" 2>/dev/null)" == OK* ]] || return 1
  while sleep 3; do adb emu geo fix "$2" "$1"; done > /dev/null 2>&1 &
  GPS_PID=$!
}
ends() { adb logcat -d -s PurplePeacockRun:I 2>/dev/null | grep -oE 'RUN_(DONE saved=[0-9]+ errors=[0-9]+|REFUSED_GPS|REFUSED)' || true; }
open_target() {
  sh_ am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$(sh_ cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$PKG" | tail -1)"
}
signin_screen() { grep -qiE 'enter (your )?(mobile|phone) number' "$OUT/$1.xml" 2>/dev/null; }

# The app reads the location as it opens, so the first usable place is set before that.
IFS=$'\t' read -r _ lat lon _ < <(awk -F'\t' '$2 != "-"' "$3")
set_gps "$lat" "$lon" || { echo "::error::Could not set the phone's GPS."; exit 1; }
t=$SECONDS
open_target > "$OUT/launch.txt"
log "Shopping app opened in $((SECONDS - t))s."
sleep 20; snap 1_opened
if signin_screen 1_opened; then
  log "The shopping app offers a sign-in; using its Skip button."
  cp "$OUT/1_opened.xml" "$OUT/1b_skipped.xml"
  # The first tap can be swallowed while the screen is still settling or a keyboard is open.
  for _ in 1 2 3; do
    tap 1b_skipped Skip || { log "No Skip button."; exit 4; }
    sleep 12; snap 1b_skipped
    # No readable screen means the app is busy drawing something new, so the sign-in is gone.
    signin_screen 1b_skipped || break
  done
  ! signin_screen 1b_skipped || { log "The shopping app insists on a sign-in."; exit 4; }
  sleep 10; snap 1c_home
fi

started=$SECONDS; limit=$(( ${CRAWL_TIMEOUT_MIN:-60} * 60 )); n=0; late=0
while IFS=$'\t' read -r place lat lon problem <&3; do
  n=$((n + 1))
  if [ "$lat" = "-" ]; then log "Location $n: skipped, no coordinates."; error_row "$place" "Skipped: $problem"; continue; fi
  if [ $((SECONDS - started)) -ge "$limit" ]; then log "Location $n: skipped, out of time."; error_row "$place" "Skipped: run was out of time"; late=1; continue; fi
  # Close the shopping app before moving, so it can't carry on with the previous place.
  sh_ am force-stop "$PKG"
  if ! set_gps "$lat" "$lon"; then stop_gps; log "Location $n: skipped, GPS not set."; error_row "$place" "Skipped: could not set the phone's GPS"; continue; fi
  before="$(ends | wc -l)"
  # 0x10008000 = new task + clear task, so the crawler always opens fresh and reads the new job.
  # It waits for the GPS to reach the place and refuses to crawl if it doesn't.
  sh_ "am start -f 0x10008000 -n com.purplepeacock/.MainActivity --ez autostart true --es pkg '$PKG' --es pincodes '${place//\'/}' --es skus '${PRODUCTS//\'/}' --ei scrolls ${SCROLLS:-1} --es lat $lat --es lon $lon" > /dev/null
  t=$SECONDS
  while :; do
    sleep 5
    all="$(ends)"
    if [ "$(printf '%s' "$all" | grep -c .)" -gt "$before" ]; then
      line="$(tail -1 <<< "$all")"; snap "2_location_$n"
      if [ "$line" = RUN_REFUSED_GPS ]; then log "Location $n: skipped, the phone's GPS did not get there."; error_row "$place" "Skipped: the phone's GPS did not reach this place"
      elif [ "$line" = RUN_REFUSED ]; then log "Location $n: the crawler refused to start."; error_row "$place" "Crawler refused to start"
      else log "Location $n: done in $((SECONDS - t))s, ${line#RUN_DONE }"; fi
      break
    fi
    if [ $((SECONDS - started)) -ge "$limit" ]; then
      snap "2_location_$n"; log "Location $n: stopped, out of time."; error_row "$place" "Not finished: run was out of time"; late=1; break
    fi
  done
done 3< "$3"
[ "$late" = 0 ] || { echo "::error::The run was out of time before every location was done."; exit 3; }
