#!/usr/bin/env bash
# Keep the phone's disk (which holds the shopping app sign-in) in the PRIVATE repo between runs.
#   phone_state.sh restore | save     (needs GH_TOKEN and GH_REPO; PHONE_STATE_KEY encrypts it)
set -euo pipefail
ROOT="${ANDROID_AVD_HOME:-$HOME/.android/avd}"; TAG=phone-state; F=phone.tar.zst.enc
[ -n "${PHONE_STATE_KEY:-}" ] || { echo "::error::PHONE_STATE_KEY secret is missing."; exit 1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
case "${1:-}" in
  restore)
    gh release download "$TAG" -p "$F.*" -D "$tmp" > /dev/null 2>&1 || { echo "No saved sign-in yet."; exit 4; }
    mkdir -p "$ROOT"; rm -rf "$ROOT/pp.avd"
    cat "$tmp/$F".* | openssl enc -d -aes-256-cbc -pbkdf2 -pass env:PHONE_STATE_KEY | zstd -dq | tar -C "$ROOT" --sparse -xf - \
      || { echo "::error::Could not open the saved phone."; exit 1; }
    printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=android-34\n' "$ROOT/pp.avd" > "$ROOT/pp.ini"
    echo "Saved phone restored." ;;
  save)
    ! pgrep -f "avd pp" > /dev/null || { echo "::error::Stop the phone first."; exit 1; }
    tar -C "$ROOT" --sparse --exclude='*.lock' --exclude=snapshots -cf - pp.avd | zstd -T0 -6 -q \
      | openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:PHONE_STATE_KEY | split -b 1900M -d -a 2 - "$tmp/$F."
    gh release view "$TAG" > /dev/null 2>&1 || gh release create "$TAG" --prerelease -n "Encrypted phone disk used by crawl runs. Do not delete." > /dev/null
    gh release upload "$TAG" "$tmp"/* --clobber > /dev/null
    echo "Phone saved." ;;
  *) exit 2 ;;
esac
