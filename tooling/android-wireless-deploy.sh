#!/usr/bin/env bash
# Build an Android APK, reconnect adb over Wi-Fi, install it without clearing
# app data, and launch 有风 Buddy.
#
# Usage:
#   tooling/android-wireless-deploy.sh
#   tooling/android-wireless-deploy.sh --host 192.168.3.129
#   tooling/android-wireless-deploy.sh --host 192.168.3.129:37123
#   tooling/android-wireless-deploy.sh --pair 192.168.3.129:37123 --pair-code 123456
#   tooling/android-wireless-deploy.sh --release --no-companion
#   tooling/android-wireless-deploy.sh --no-build --apk path/to/app.apk
#
# The default is a debug arm64 build. With a USB-connected, authorized device
# and no --host, the script runs `adb tcpip 5555`, builds, then reconnects to the
# phone's current Wi-Fi address. With Android 11+ Wireless debugging, pass the
# pairing endpoint/code once (or omit --pair after the phone is already paired)
# and use --host or let adb mDNS discovery find the connect endpoint.
#
# Environment fallbacks:
#   ADB                         adb executable
#   ANDROID_HOME / ANDROID_SDK_ROOT
#   ANDROID_DEPLOY_HOST         default --host
#   ANDROID_DEPLOY_PORT         default 5555
#   ANDROID_DEPLOY_SERIAL       default --serial
#   PUB_HOSTED_URL              keeps the checked-in lockfile registry when unset
#
# Options:
#   --debug | --release         Build mode; default debug
#   -f, --flavor arm64|x64      ABI flavor; default arm64
#   -s, --serial SERIAL         Existing authorized adb device
#   --host HOST[:PORT]          Wireless endpoint; port defaults to 5555
#   --port PORT                 Port used with a bare --host or USB tcpip setup
#   --pair HOST:PORT            Android 11+ wireless-debugging pairing endpoint
#   --pair-code CODE            Six-digit wireless-debugging pairing code
#   --apk PATH                  Existing APK for --no-build
#   --no-build                  Skip the APK build
#   --no-install                Connect only; do not install
#   --no-launch                 Install without launching the app
#   --no-companion              Do not bundle the companion pack in a release
#   --dry-run                   Print build and adb commands without changing devices
set -Eeuo pipefail

ROOT=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
APP="$ROOT/app"
APP_ID=com.huace.windchatbuddy.mobile
MODE=debug
FLAVOR=arm64
SERIAL=${ANDROID_DEPLOY_SERIAL:-}
HOST=${ANDROID_DEPLOY_HOST:-}
PORT=${ANDROID_DEPLOY_PORT:-5555}
PAIR_TARGET=
PAIR_CODE=
APK=
DO_BUILD=1
DO_INSTALL=1
DO_LAUNCH=1
NO_COMPANION=0
DRY_RUN=0
WAIT_SECONDS=${ANDROID_DEPLOY_WAIT_SECONDS:-20}

usage() {
  awk 'NR > 1 && /^set -Eeuo pipefail$/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"
}
die() { printf 'android-wireless-deploy: %s\n' "$*" >&2; exit 1; }
note() { printf '\n==> %s\n' "$*" >&2; }

while (($#)); do
  case "$1" in
    --debug|--release) MODE=${1#--}; shift ;;
    -s|--serial) SERIAL=${2:?--serial needs a value}; shift 2 ;;
    --serial=*) SERIAL=${1#*=}; shift ;;
    --host) HOST=${2:?--host needs a value}; shift 2 ;;
    --host=*) HOST=${1#*=}; shift ;;
    --port) PORT=${2:?--port needs a value}; shift 2 ;;
    --port=*) PORT=${1#*=}; shift ;;
    --pair) PAIR_TARGET=${2:?--pair needs host:port}; shift 2 ;;
    --pair=*) PAIR_TARGET=${1#*=}; shift ;;
    --pair-code) PAIR_CODE=${2:?--pair-code needs a value}; shift 2 ;;
    --pair-code=*) PAIR_CODE=${1#*=}; shift ;;
    --apk) APK=${2:?--apk needs a path}; shift 2 ;;
    --apk=*) APK=${1#*=}; shift ;;
    --no-build) DO_BUILD=0; shift ;;
    --no-install) DO_INSTALL=0; shift ;;
    --no-launch) DO_LAUNCH=0; shift ;;
    --no-companion) NO_COMPANION=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -f|--flavor) FLAVOR=${2:?--flavor needs a value}; shift 2 ;;
    --flavor=*) FLAVOR=${1#*=}; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (run --help)" ;;
  esac
done

[[ "$MODE" == debug || "$MODE" == release ]] || die "--mode must be debug or release"
[[ "$FLAVOR" == arm64 || "$FLAVOR" == x64 ]] || die "--flavor must be arm64 or x64"
[[ "$PORT" =~ ^[0-9]+$ ]] && ((PORT > 0 && PORT < 65536)) || die "invalid port: $PORT"
[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] && ((WAIT_SECONDS > 0)) || die "invalid wait time: $WAIT_SECONDS"
[[ (-n "$PAIR_TARGET" && -n "$PAIR_CODE") || (-z "$PAIR_TARGET" && -z "$PAIR_CODE") ]] ||
  die "--pair and --pair-code must be supplied together"
[[ -z "$PAIR_TARGET" || "$PAIR_TARGET" == *:* ]] || die "--pair expects host:port"

find_adb() {
  if [[ -n ${ADB:-} ]]; then
    [[ -x "$ADB" ]] || die "ADB is not executable: $ADB"
    return
  fi
  if command -v adb >/dev/null 2>&1; then
    ADB=$(command -v adb)
    return
  fi
  local candidate
  for candidate in \
    "${ANDROID_HOME:-}/platform-tools/adb" \
    "${ANDROID_SDK_ROOT:-}/platform-tools/adb" \
    "$HOME/Library/Android/sdk/platform-tools/adb" \
    "$HOME/Android/Sdk/platform-tools/adb"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      ADB=$candidate
      return
    fi
  done
  die "adb not found; set ADB or ANDROID_HOME"
}

find_flutter() {
  local candidate
  if command -v flutter >/dev/null 2>&1; then return; fi
  for candidate in "$HOME/tools/flutter/bin/flutter" "$HOME/flutter/bin/flutter"; do
    if [[ -x "$candidate" ]]; then
      export PATH="$(dirname "$candidate"):$PATH"
      return
    fi
  done
  [[ -f "$ROOT/tooling/env.sh" ]] && source "$ROOT/tooling/env.sh"
  command -v flutter >/dev/null 2>&1 || die "flutter not found; set PATH or tooling/env.sh"
}

configure_pub_mirror() {
  if [[ -z ${PUB_HOSTED_URL:-} ]] && grep -q 'https://pub.flutter-io.cn' "$APP/pubspec.lock"; then
    export PUB_HOSTED_URL=https://pub.flutter-io.cn
  fi
}

adb_devices() {
  "$ADB" devices | tr -d '\r' | awk 'NR > 1 && NF >= 2 { print $1 "\t" $2 }'
}

authorized_devices() {
  adb_devices | awk -F '\t' '$2 == "device" { print $1 }'
}

device_state() {
  adb_devices | awk -F '\t' -v serial="$1" '$1 == serial { print $2; exit }'
}

pick_serial() {
  if [[ -n "$SERIAL" ]]; then
    local state
    state=$(device_state "$SERIAL")
    [[ "$state" == device ]] || die "device $SERIAL is not ready (state: ${state:-not connected})"
    return
  fi
  local found count
  found=$(authorized_devices)
  count=$(grep -c . <<<"$found" || true)
  if ((count == 1)); then
    SERIAL=$found
  elif ((count == 0)); then
    SERIAL=
  else
    die "more than one authorized device; choose one with --serial: $(tr '\n' ' ' <<<"$found")"
  fi
}

discover_device_ip() {
  local route ip
  route=$("$ADB" -s "$SERIAL" shell ip route 2>/dev/null | tr -d '\r' || true)
  ip=$(awk '/ src / { for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }' <<<"$route")
  if [[ -z "$ip" ]]; then
    ip=$("$ADB" -s "$SERIAL" shell ip -f inet addr show wlan0 2>/dev/null |
      tr -d '\r' | awk '/^[[:space:]]*inet / { sub(/\/.*/, "", $2); print $2; exit }' || true)
  fi
  [[ -n "$ip" ]] || die "cannot discover the phone's Wi-Fi IP; pass --host IP[:PORT]"
  printf '%s\n' "$ip"
}

discover_mdns_target() {
  "$ADB" mdns services 2>/dev/null | tr -d '\r' |
    awk '$2 ~ /^_adb-tls-connect\._tcp\.?$/ && $3 ~ /:[0-9]+$/ { print $3; exit }'
}

connect_target() {
  local target=$1 state
  state=$(device_state "$target")
  if [[ "$state" == device ]]; then
    printf '%s\n' "$target"
    return
  fi
  note "Connecting adb over Wi-Fi to $target"
  "$ADB" connect "$target" >/dev/null
  local i
  for ((i = 0; i < WAIT_SECONDS; i++)); do
    state=$(device_state "$target")
    [[ "$state" == device ]] && { printf '%s\n' "$target"; return; }
    [[ "$state" == unauthorized ]] && die "phone $target is unauthorized; confirm the RSA prompt on the phone"
    sleep 1
  done
  die "adb could not reach $target after ${WAIT_SECONDS}s"
}

prepare_target() {
  pick_serial
  if [[ -n "$HOST" ]]; then
    TARGET=$HOST
    [[ "$TARGET" == *:* ]] || TARGET="$TARGET:$PORT"
    return
  fi
  if [[ -n "$SERIAL" ]]; then
    if [[ "$SERIAL" == *:* || "$SERIAL" == adb-*_adb-tls-connect._tcp ]]; then
      TARGET=$SERIAL
      return
    fi
    local ip
    ip=$(discover_device_ip)
    TARGET="$ip:$PORT"
    note "Enabling adb TCP mode on $SERIAL before the build"
    "$ADB" -s "$SERIAL" tcpip "$PORT" >/dev/null
    sleep 2
    return
  fi
  TARGET=$(discover_mdns_target || true)
  [[ -n "$TARGET" ]] || die "no adb device found; connect USB once, or pass --host/--pair"
}

if [[ -n "$PAIR_TARGET" ]]; then
  find_adb
  note "Pairing with $PAIR_TARGET"
  if ((DRY_RUN)); then
    printf '+ adb pair %q <pair-code>\n' "$PAIR_TARGET"
  else
    "$ADB" pair "$PAIR_TARGET" "$PAIR_CODE"
    sleep 1
  fi
fi

if ((DO_BUILD)); then
  find_flutter
  configure_pub_mirror
  note "Building Android $MODE $FLAVOR APK"
  build_args=("--$MODE" -f "$FLAVOR")
  ((NO_COMPANION)) && build_args+=(--no-companion)
  ((DRY_RUN)) && build_args+=(--dry-run)
  bash "$ROOT/tooling/build-apk.sh" "${build_args[@]}"
  [[ -n "$APK" ]] || APK="$APP/build/app/outputs/flutter-apk/app-$FLAVOR-$MODE.apk"
else
  [[ -n "$APK" ]] || APK="$APP/build/app/outputs/flutter-apk/app-$FLAVOR-$MODE.apk"
fi
[[ "$DRY_RUN" == 1 || -f "$APK" ]] || die "APK not found: $APK"

find_adb
if ((DRY_RUN)); then
  target=${HOST:-${SERIAL:-<wireless-device>}}
  [[ "$target" == *:* || "$target" == '<wireless-device>' ]] || target="$target:$PORT"
  printf '+ adb connect %q\n' "$target"
  if ((DO_INSTALL)); then
    printf '+ adb -s %q install -r -g %q\n' "$target" "$APK"
  fi
  if ((DO_LAUNCH)); then
    printf '+ adb -s %q shell am force-stop %q\n' "$target" "$APP_ID"
    printf '+ adb -s %q shell monkey -p %q -c android.intent.category.LAUNCHER 1\n' "$target" "$APP_ID"
  fi
  exit 0
fi

prepare_target
WIRELESS_SERIAL=$(connect_target "$TARGET")

if ((DO_INSTALL)); then
  note "Installing $APK on $WIRELESS_SERIAL without clearing app data"
  install_output=$("$ADB" -s "$WIRELESS_SERIAL" install -r -g "$APK" 2>&1) || {
    printf '%s\n' "$install_output" >&2
    die "adb install failed; the phone may still contain the previous build"
  }
  printf '%s\n' "$install_output"
  grep -q 'Success' <<<"$install_output" || die "adb did not report install success"
fi

if ((DO_LAUNCH)); then
  note "Launching $APP_ID"
  "$ADB" -s "$WIRELESS_SERIAL" shell am force-stop "$APP_ID"
  "$ADB" -s "$WIRELESS_SERIAL" shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 >/dev/null
fi

version=$("$ADB" -s "$WIRELESS_SERIAL" shell dumpsys package "$APP_ID" 2>/dev/null |
  tr -d '\r' | sed -n 's/^ *versionName=//p' | head -n 1)
code=$("$ADB" -s "$WIRELESS_SERIAL" shell dumpsys package "$APP_ID" 2>/dev/null |
  tr -d '\r' | sed -n 's/^ *versionCode=//p' | head -n 1)

printf '\nAndroid wireless deploy complete.\n'
printf 'ADB: %s\nAPK: %s\nVersion: %s\n' "$WIRELESS_SERIAL" "$APK" "${version:-unknown} (${code:-unknown})"
