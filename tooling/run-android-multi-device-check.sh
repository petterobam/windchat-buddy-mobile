#!/usr/bin/env bash
# Runs the Android multi-device acceptance harness in the side-build package
# (com.huace.windchatbuddy.mobile.test). The Flutter test tool may replace or
# uninstall the target package, so never point this script at the production
# application id.
set -euo pipefail

usage() {
  echo "usage: $0 <android-device-id> [hold-seconds] [device-name]"
  echo "required env: DSH_PAIRING_FETCH_URL DSH_PAIRING_CODE_REPORT_URL WINDCHAT_DEFINES_FILE"
}

device=${1:-}
hold=${2:-900}
name=${3:-Android acceptance client}
[[ -n $device ]] || { usage >&2; exit 2; }
: "${DSH_PAIRING_FETCH_URL:?set DSH_PAIRING_FETCH_URL}"
: "${DSH_PAIRING_CODE_REPORT_URL:?set DSH_PAIRING_CODE_REPORT_URL}"
: "${WINDCHAT_DEFINES_FILE:?set WINDCHAT_DEFINES_FILE}"
[[ -f $WINDCHAT_DEFINES_FILE ]] || { echo "missing defines file: $WINDCHAT_DEFINES_FILE" >&2; exit 2; }

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root/app"

DSH_SIDE_BUILD=1 flutter test integration_test/multi_device_pairing_check.dart \
  -d "$device" \
  --flavor arm64 \
  --no-uninstall \
  --dart-define=DSH_SIDE_BUILD=true \
  --dart-define="DSH_PAIRING_FETCH_URL=$DSH_PAIRING_FETCH_URL" \
  --dart-define="DSH_PAIRING_CODE_REPORT_URL=$DSH_PAIRING_CODE_REPORT_URL" \
  --dart-define=DSH_REMOTE_URL="${DSH_REMOTE_URL:-https://chat.huacemedia.com/remote}" \
  --dart-define="DSH_HOLD_SECONDS=$hold" \
  --dart-define="DSH_DEVICE_NAME=$name" \
  --dart-define-from-file="$WINDCHAT_DEFINES_FILE"
