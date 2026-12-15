#!/usr/bin/env bash
# Builds the public Mobile release artifacts. By default it only builds; OSS
# upload/signing/publishing require explicit flags and credentials.
set -euo pipefail

ROOT=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
APP="$ROOT/app"
ANDROID=0
IOS=0
MODE=release
VERSION=''
BUILD_NUMBER=''
OUTPUT="$ROOT/dist/mobile"
UPLOAD=0
PUBLIC_ANDROID_URL=${MOBILE_ANDROID_URL:-https://aigc-oss.huacemedia.com/upload/wind-chat/install/mobile/windchat-buddy-mobile.apk}
ABI=all
COMPANION=1

usage() {
  cat <<'EOF'
usage: tooling/package-mobile.sh [--android|--ios|--all] [--debug|--release]
       [--version X.Y.Z] [--build-number N] [--abi arm64|x64|all]
       [--output DIR] [--upload] [--no-companion]

Default: Android release build only, no signing, upload or publish.
--upload is refused for debug builds and needs the AIGC backend OSS env.
iOS packaging requires Xcode signing; TestFlight upload is a separate explicit step.
EOF
}

while (($#)); do
  case "$1" in
    --android) ANDROID=1; shift ;;
    --ios) IOS=1; shift ;;
    --all) ANDROID=1; IOS=1; shift ;;
    --debug) MODE=debug; shift ;;
    --release) MODE=release; shift ;;
    --version) VERSION=${2:?}; shift 2 ;;
    --version=*) VERSION=${1#*=}; shift ;;
    --build-number) BUILD_NUMBER=${2:?}; shift 2 ;;
    --build-number=*) BUILD_NUMBER=${1#*=}; shift ;;
    --output) OUTPUT=${2:?}; shift 2 ;;
    --output=*) OUTPUT=${1#*=}; shift ;;
    --abi) ABI=${2:?}; shift 2 ;;
    --abi=*) ABI=${1#*=}; shift ;;
    --upload) UPLOAD=1; shift ;;
    --no-companion) COMPANION=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

((ANDROID || IOS)) || ANDROID=1
VERSION=${VERSION:-$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$APP/pubspec.yaml")}
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "invalid version: $VERSION" >&2; exit 2; }
if [[ -z $BUILD_NUMBER ]]; then
  BUILD_NUMBER=$(python3 "$ROOT/tooling/build_number.py")
fi
DEST="$OUTPUT/$VERSION"
mkdir -p "$DEST/android" "$DEST/ios"
MANIFEST=latest.json; [[ $MODE == debug ]] && MANIFEST=latest.debug.json
UPDATE_MANIFEST=update.json; [[ $MODE == debug ]] && UPDATE_MANIFEST=update.debug.json
[[ ! -e "$DEST/$MANIFEST" ]] || echo "warning: replacing $DEST/$MANIFEST; previous APK files remain intact" >&2

if ((ANDROID)); then
  [[ $ABI == arm64 || $ABI == x64 || $ABI == all ]] || { echo "invalid ABI: $ABI" >&2; exit 2; }
  args=(--"$MODE" -f "$ABI" --build-name "$VERSION" --build-number "$BUILD_NUMBER")
  ((COMPANION)) || args+=(--no-companion)
  "$ROOT/tooling/build-apk.sh" "${args[@]}"
  if [[ $ABI == arm64 || $ABI == all ]]; then
    cp "$APP/build/app/outputs/flutter-apk/app-arm64-$MODE.apk" "$DEST/android/windchat-buddy-mobile-$VERSION-arm64.apk"
  fi
  if [[ $ABI == x64 || $ABI == all ]]; then
    cp "$APP/build/app/outputs/flutter-apk/app-x64-$MODE.apk" "$DEST/android/windchat-buddy-mobile-$VERSION-x64.apk"
  fi
fi

if ((IOS)); then
  if [[ "$(uname -s)" != Darwin ]]; then
    echo "iOS packaging requires macOS" >&2
  else
    # flutter build ipa does not prepare this ignored build input itself. A
    # Release package without it silently loses 本机模式, so make preparation
    # part of the packaging command rather than an operator ritual.
    if [[ $MODE == release ]]; then
      bash "$ROOT/tooling/ios/prepare-engine.sh"
    fi
    if [[ ! -f "$APP/.dart_tool/package_config.json" ]]; then
      (cd "$APP" && flutter pub get --enforce-lockfile)
    fi
    python3 -B "$ROOT/tooling/ios/patch-pub-dependencies.py"
    ipa_args=(--"$MODE" --build-name "$VERSION" --build-number "$BUILD_NUMBER")
    if [[ $MODE == release ]]; then
      ipa_args+=(--export-options-plist "$ROOT/tooling/ios/ExportOptions.plist")
    fi
    (cd "$APP" && flutter build ipa "${ipa_args[@]}")
    ipa=$(find "$APP/build/ios/ipa" -maxdepth 1 -name '*.ipa' -print -quit)
    if [[ -n $ipa ]]; then
      python3 -I -B "$ROOT/tooling/ios/verify-engine-payload.py" "$ipa"
      cp "$ipa" "$DEST/ios/windchat-buddy-mobile-$VERSION.ipa"
    fi
  fi
fi

android="$DEST/android/windchat-buddy-mobile-$VERSION-arm64.apk"
if [[ -f $android ]]; then
  SIGNER_SHA256=${MOBILE_SIGNER_SHA256:-}
  if [[ -z $SIGNER_SHA256 && $MODE == release ]]; then
    sdk_dir=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
    if [[ -z $sdk_dir ]]; then
      sdk_dir=$(sed -n 's/^sdk\.dir=//p' "$APP/android/local.properties" 2>/dev/null || true)
    fi
    apksigner=$(command -v apksigner || find "$sdk_dir/build-tools" -type f -name apksigner 2>/dev/null | sort -V | tail -n 1)
    if [[ -n $apksigner && -x $apksigner ]]; then
      SIGNER_SHA256=$("$apksigner" verify --print-certs "$android" 2>/dev/null | sed -n 's/^Signer #1 certificate SHA-256 digest: //p' | head -n 1 | tr 'A-F' 'a-f')
    fi
  fi
  if [[ -n $SIGNER_SHA256 && ! $SIGNER_SHA256 =~ ^[0-9a-f]{64}$ ]]; then
    echo "invalid Mobile signer SHA-256" >&2
    exit 2
  fi
  if ((UPLOAD)) && [[ -z $SIGNER_SHA256 ]]; then
    echo "--upload needs apksigner or MOBILE_SIGNER_SHA256 so update.json can bind the release key" >&2
    exit 2
  fi
  signer_args=()
  [[ -z $SIGNER_SHA256 ]] || signer_args+=(--signer-sha256 "$SIGNER_SHA256")
  python3 "$ROOT/tooling/write_mobile_manifests.py" \
    "$android" "$VERSION" "$BUILD_NUMBER" "$PUBLIC_ANDROID_URL" "$PUBLIC_ANDROID_URL" "$DEST" \
    --notes "${MOBILE_RELEASE_NOTES:-有风 Buddy Mobile $VERSION}" \
    --page "${MOBILE_PRODUCT_URL:-https://chat.huacemedia.com/product}" \
    --manifest-name "$MANIFEST" \
    --update-name "$UPDATE_MANIFEST" \
    --channel "$([[ $MODE == release ]] && echo oss_apk || echo debug)" \
    "${signer_args[@]}"
fi

python3 - "$DEST" <<'PY'
import hashlib, pathlib, sys
root = pathlib.Path(sys.argv[1])
entries = []
for file in root.rglob('*'):
    if file.is_file() and file.name not in {'SHA256SUMS', 'download-qr.png'}:
        entries.append((file, hashlib.sha256(file.read_bytes()).hexdigest()))
(root / 'SHA256SUMS').write_text(''.join(f'{digest}  {file.relative_to(root)}\n' for file, digest in entries))
PY

QR_MODULE=${MOBILE_QRCODE_MODULE:-"$ROOT/../windchat-buddy-plugins/dsh-windchat-buddy-mobile/node_modules/qrcode"}
if [[ -d $QR_MODULE ]]; then
  MOBILE_QRCODE_MODULE="$QR_MODULE" node "$ROOT/tooling/generate_qr.mjs" "$PUBLIC_ANDROID_URL" "$DEST/download-qr.png"
else
  echo "warning: qrcode module not found; download-qr.png was not generated" >&2
fi

if ((UPLOAD)); then
  [[ $MODE == release ]] || { echo "--upload refuses debug builds" >&2; exit 2; }
  [[ -f $DEST/latest.json && -f $DEST/update.json ]] || { echo "no Android release manifests to upload" >&2; exit 2; }
  backend=${AIGC_WIND_CHAT_BACKEND:-"$ROOT/../aigc-wind-chat/backend"}
  uploader="$ROOT/tooling/upload_mobile_oss.py"
  python=${AIGC_WIND_CHAT_PYTHON:-"$backend/.venv/bin/python"}
  [[ -x $python ]] || python=python3
  env_file=${AIGC_WIND_CHAT_ENV_FILE:-"$backend/docker/.env.prod"}
  upload() { "$python" "$uploader" --backend "$backend" --env-file "$env_file" "$1" "$2"; }
  upload "$DEST/android/windchat-buddy-mobile-$VERSION-arm64.apk" upload/wind-chat/install/mobile/windchat-buddy-mobile.apk
  upload "$DEST/android/windchat-buddy-mobile-$VERSION-arm64.apk" "upload/wind-chat/install/mobile/releases/$VERSION/windchat-buddy-mobile-$VERSION-arm64.apk"
  upload "$DEST/latest.json" upload/wind-chat/install/mobile/latest.json
  upload "$DEST/update.json" upload/wind-chat/install/mobile/update.json
  [[ -f $DEST/download-qr.png ]] && upload "$DEST/download-qr.png" upload/wind-chat/install/mobile/download-qr.png
fi

echo "mobile artifacts: $DEST"
find "$DEST" -maxdepth 2 -type f -print | sort
