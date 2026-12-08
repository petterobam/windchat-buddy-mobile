#!/usr/bin/env bash
# Build one iOS release IPA and upload it to TestFlight, then exit without polling.
#
# Default: read the marketing version from app/pubspec.yaml, choose a unique
# timestamp build number, run the local-mode guards, prepare the DSH engine,
# build/export a signed App Store IPA, verify its metadata/payload/signature,
# validate it with altool, and upload it to App Store Connect.
#
# Authentication is loaded from the repository-local .env file, then checked
# before the long build:
#   API key: ASC_API_KEY_ID + ASC_API_ISSUER_ID (+ optional ASC_API_PRIVATE_KEY_PATH)
#   Apple ID: ASC_USERNAME + ASC_PASSWORD
#   Keychain: ASC_USERNAME + ASC_KEYCHAIN_ITEM
# Secrets are read from the invoking environment and are never printed.
#
# Usage:
#   ./tooling/release-testflight.sh
#   ./tooling/release-testflight.sh --version 0.1.4 --build-number 2030491000
#   ./tooling/release-testflight.sh --build-only
#   ./tooling/release-testflight.sh --check
#
# This script intentionally does not pass altool --wait and does not poll
# App Store Connect. A successful exit means Apple accepted the upload; testers
# may still need to wait for processing in TestFlight.
set -Eeuo pipefail
umask 077

SCRIPT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
ENV_FILE="${RELEASE_TESTFLIGHT_ENV_FILE:-$SCRIPT_ROOT/.env}"
if [[ -f "$ENV_FILE" ]]; then
  env_mode="$(stat -f '%Lp' "$ENV_FILE")"
  (( (8#$env_mode & 077) == 0 )) || {
    printf 'error: %s is readable by group/others; run: chmod 600 %s\n' "$ENV_FILE" "$ENV_FILE" >&2
    exit 1
  }
  set -a
  . "$ENV_FILE"
  set +a
fi

ROOT="$SCRIPT_ROOT"
APP="$ROOT/app"
BUNDLE_ID="com.huace.windchatbuddy.mobile"
EXPORT_OPTIONS="$ROOT/tooling/ios/ExportOptions.plist"

VERSION=""
BUILD_NUMBER=""
OUTPUT_ROOT="$ROOT/dist/testflight"
FLUTTER_BIN="${FLUTTER_BIN:-}"
CHECK_ONLY=0
BUILD_ONLY=0
REQUIRE_CLEAN=0

usage() {
  cat <<'EOF'
Build one iOS release IPA and upload it to TestFlight, then exit without polling.

Usage:
  ./tooling/release-testflight.sh
  ./tooling/release-testflight.sh --version 0.1.4 --build-number 2030491000
  ./tooling/release-testflight.sh --build-only
  ./tooling/release-testflight.sh --check

Options:
  --version X.Y.Z          Marketing version; default: app/pubspec.yaml
  --build-number N        Unique CFBundleVersion; default: time-based build number
  --output-root DIR       Artifact root; default: dist/testflight
  --flutter PATH          Flutter executable; default: PATH or ~/tools/flutter
  --check                 Run preflight and local-mode guards only
  --build-only            Build and verify the IPA, but do not upload
  --require-clean         Fail when git status is not clean

Authentication (required for uploads; also checked by --check):
  API key: ASC_API_KEY_ID + ASC_API_ISSUER_ID
           optional ASC_API_PRIVATE_KEY_PATH
  Apple ID: ASC_USERNAME + ASC_PASSWORD or ASC_KEYCHAIN_ITEM

The script loads .env from the repository root before reading these variables.
Set RELEASE_TESTFLIGHT_ENV_FILE to use a different local env file.

The script never prints credentials and never waits for TestFlight processing.
EOF
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

note() {
  printf '\n==> %s\n' "$*"
}

while (($#)); do
  case "$1" in
    --version) VERSION=${2:?--version needs a value}; shift 2 ;;
    --version=*) VERSION=${1#*=}; shift ;;
    --build-number) BUILD_NUMBER=${2:?--build-number needs a value}; shift 2 ;;
    --build-number=*) BUILD_NUMBER=${1#*=}; shift ;;
    --output-root) OUTPUT_ROOT=${2:?--output-root needs a value}; shift 2 ;;
    --output-root=*) OUTPUT_ROOT=${1#*=}; shift ;;
    --flutter) FLUTTER_BIN=${2:?--flutter needs a path}; shift 2 ;;
    --flutter=*) FLUTTER_BIN=${1#*=}; shift ;;
    --check) CHECK_ONLY=1; shift ;;
    --build-only) BUILD_ONLY=1; shift ;;
    --require-clean) REQUIRE_CLEAN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (run --help)" ;;
  esac
done

[[ "$(uname -s)" == Darwin ]] || die "TestFlight builds require macOS."
[[ -d "$APP/ios/Runner.xcodeproj" ]] || die "missing app/ios/Runner.xcodeproj"
[[ -f "$EXPORT_OPTIONS" ]] || die "missing tooling/ios/ExportOptions.plist"

if [[ -z "$FLUTTER_BIN" ]]; then
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER_BIN="$(command -v flutter)"
  elif [[ -x "$HOME/tools/flutter/bin/flutter" ]]; then
    FLUTTER_BIN="$HOME/tools/flutter/bin/flutter"
  else
    die "Flutter not found; set FLUTTER_BIN or pass --flutter /path/to/flutter"
  fi
fi
[[ -x "$FLUTTER_BIN" ]] || die "Flutter is not executable: $FLUTTER_BIN"

for command in xcodebuild xcrun security python3 plutil unzip codesign shasum; do
  command -v "$command" >/dev/null 2>&1 || die "required command not found: $command"
done

if [[ -z "$VERSION" ]]; then
  VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$APP/pubspec.yaml")"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || die "invalid marketing version: $VERSION"

if [[ -z "$BUILD_NUMBER" ]]; then
  BUILD_NUMBER="$(python3 "$ROOT/tooling/build_number.py")"
fi
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || die "build number must be numeric: $BUILD_NUMBER"

xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 || die "Xcode first-launch tasks are incomplete; run xcodebuild -runFirstLaunch."
xcrun --sdk iphoneos --show-sdk-version >/dev/null || die "iOS device SDK is not installed."
plutil -lint "$EXPORT_OPTIONS" >/dev/null || die "invalid ExportOptions.plist"
[[ "$(plutil -extract method raw -o - "$EXPORT_OPTIONS")" == app-store-connect ]] || die "ExportOptions method must be app-store-connect."
security find-identity -v -p codesigning 2>/dev/null | grep -q '"Apple Distribution:' || die "no Apple Distribution signing identity is available."

ALT_AUTH=()
AUTH_LABEL=""

select_auth() {
  local api_key_id="${ASC_API_KEY_ID:-${APP_STORE_CONNECT_API_KEY_ID:-}}"
  local issuer="${ASC_API_ISSUER_ID:-${APP_STORE_CONNECT_API_ISSUER_ID:-}}"
  local key_path="${ASC_API_PRIVATE_KEY_PATH:-${APP_STORE_CONNECT_API_KEY_PATH:-}}"
  local username="${ASC_USERNAME:-${APPLE_ID:-}}"
  local password_env=""
  if [[ -n "${ASC_PASSWORD:-}" ]]; then
    password_env=ASC_PASSWORD
  elif [[ -n "${APP_SPECIFIC_PASSWORD:-}" ]]; then
    password_env=APP_SPECIFIC_PASSWORD
  fi
  local keychain_item="${ASC_KEYCHAIN_ITEM:-}"

  if [[ -n "$api_key_id" || -n "$issuer" || -n "$key_path" ]]; then
    [[ -n "$api_key_id" ]] || die "ASC_API_KEY_ID is required for API-key authentication."
    [[ -n "$issuer" ]] || die "ASC_API_ISSUER_ID is required for API-key authentication."
    if [[ -z "$key_path" ]]; then
      for candidate in \
        "$ROOT/private_keys/AuthKey_$api_key_id.p8" \
        "$HOME/private_keys/AuthKey_$api_key_id.p8" \
        "$HOME/.private_keys/AuthKey_$api_key_id.p8" \
        "$HOME/.appstoreconnect/private_keys/AuthKey_$api_key_id.p8" \
        "${API_PRIVATE_KEYS_DIR:-}/AuthKey_$api_key_id.p8"; do
        if [[ -f "$candidate" ]]; then key_path="$candidate"; break; fi
      done
    fi
    [[ -n "$key_path" && -f "$key_path" ]] || die "App Store Connect API private key not found; set ASC_API_PRIVATE_KEY_PATH."
    local mode
    mode="$(stat -f '%Lp' "$key_path")"
    (( (8#$mode & 077) == 0 )) || die "API private key is readable by group/others; run: chmod 600 '$key_path'"
    ALT_AUTH=(--api-key "$api_key_id" --api-issuer "$issuer" --p8-file-path "$key_path")
    AUTH_LABEL="App Store Connect API key"
    return
  fi

  [[ -n "$username" ]] || die "set ASC_API_KEY_ID + ASC_API_ISSUER_ID, or ASC_USERNAME with ASC_PASSWORD/ASC_KEYCHAIN_ITEM."
  if [[ -n "$keychain_item" ]]; then
    ALT_AUTH=(-u "$username" -p "@keychain:$keychain_item")
    AUTH_LABEL="Apple ID + keychain item"
  elif [[ -n "$password_env" ]]; then
    ALT_AUTH=(-u "$username" -p "@env:$password_env")
    AUTH_LABEL="Apple ID + app-specific password"
  else
    die "ASC_PASSWORD or ASC_KEYCHAIN_ITEM is required for Apple-ID authentication."
  fi
}

if (( ! BUILD_ONLY )); then
  select_auth
fi

if [[ -d "$ROOT/.git" ]]; then
  DIRTY_STATUS="$(git -C "$ROOT" status --porcelain)"
  if [[ -n "$DIRTY_STATUS" ]]; then
    printf 'warning: building from a dirty worktree; the exact status will be saved in the release ledger.\n' >&2
    (( REQUIRE_CLEAN == 0 )) || die "worktree is dirty and --require-clean was requested."
  fi
else
  DIRTY_STATUS=""
fi

note "Running local-mode release guards"
python3 -B "$ROOT/tooling/ios/test-channel-contract.py" -v
python3 -B "$ROOT/tooling/ios/test-guest-embedding.py" -v
python3 -B "$ROOT/tooling/ios/test-local-mode-contract.py" -v
python3 -B "$ROOT/tooling/ios/test-engine-payload.py" -v
git -C "$ROOT" diff --check

if (( CHECK_ONLY )); then
  note "Checking locked Flutter dependencies"
  if ! (cd "$APP" && "$FLUTTER_BIN" pub get --enforce-lockfile) 2>&1; then
    die "Flutter dependencies do not match app/pubspec.lock. Run 'cd app && flutter pub get', review app/pubspec.lock, then rerun."
  fi
  printf '\nTestFlight release preflight passed.\n'
  printf 'Version: %s\nBuild: %s\nBundle: %s\n' "$VERSION" "$BUILD_NUMBER" "$BUNDLE_ID"
  if (( ! BUILD_ONLY )); then printf 'Authentication: %s\n' "$AUTH_LABEL"; fi
  printf 'Xcode: %s\nSDK: iOS %s\nFlutter: %s\n' \
    "$(xcodebuild -version | tr '\n' ' ')" \
    "$(xcrun --sdk iphoneos --show-sdk-version)" \
    "$("$FLUTTER_BIN" --version | head -n 1)"
  exit 0
fi

RELEASE_DIR="$OUTPUT_ROOT/$VERSION-$BUILD_NUMBER"
[[ ! -e "$RELEASE_DIR" ]] || die "release output already exists: $RELEASE_DIR (use a new build number)"
mkdir -p "$RELEASE_DIR"
BUILD_LOG="$RELEASE_DIR/flutter-build.log"
MARKER="$RELEASE_DIR/build-start.marker"
: >"$MARKER"

note "Preparing Flutter dependencies"
if ! (cd "$APP" && "$FLUTTER_BIN" pub get --enforce-lockfile) 2>&1 | tee "$RELEASE_DIR/pub-get.log"; then
  die "Flutter dependencies do not match app/pubspec.lock. Update the lock with 'cd app && flutter pub get', review the diff, then rerun."
fi

note "Preparing the bundled local DSH runtime"
bash "$ROOT/tooling/ios/prepare-engine.sh" 2>&1 | tee "$RELEASE_DIR/prepare-engine.log"

note "Building signed App Store IPA"
(
  cd "$APP"
  "$FLUTTER_BIN" build ipa --release --no-pub \
    --build-name "$VERSION" \
    --build-number "$BUILD_NUMBER" \
    --export-options-plist "$EXPORT_OPTIONS"
) 2>&1 | tee "$BUILD_LOG"

IPA_LIST="$(find "$APP/build/ios/ipa" -type f -name '*.ipa' -newer "$MARKER" -print)"
IPA_COUNT="$(printf '%s\n' "$IPA_LIST" | sed '/^$/d' | wc -l | tr -d ' ')"
[[ "$IPA_COUNT" == 1 ]] || die "expected exactly one new IPA, found $IPA_COUNT under app/build/ios/ipa"
IPA="$IPA_LIST"
cp "$IPA" "$RELEASE_DIR/WindBuddyMobile-$VERSION-$BUILD_NUMBER.ipa"
IPA="$RELEASE_DIR/WindBuddyMobile-$VERSION-$BUILD_NUMBER.ipa"

ARCHIVE="$APP/build/ios/archive/Runner.xcarchive"
[[ -d "$ARCHIVE" ]] || die "archive not found: $ARCHIVE"
ARCHIVE_VERSION="$(plutil -extract ApplicationProperties.CFBundleShortVersionString raw -o - "$ARCHIVE/Info.plist")"
ARCHIVE_BUILD="$(plutil -extract ApplicationProperties.CFBundleVersion raw -o - "$ARCHIVE/Info.plist")"
[[ "$ARCHIVE_VERSION" == "$VERSION" ]] || die "archive version $ARCHIVE_VERSION != $VERSION"
[[ "$ARCHIVE_BUILD" == "$BUILD_NUMBER" ]] || die "archive build $ARCHIVE_BUILD != $BUILD_NUMBER"

note "Verifying IPA metadata, signature and local DSH payload"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/windbuddy-ipa.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
unzip -q "$IPA" -d "$TMP"
APP_PATH="$TMP/Payload/Runner.app"
[[ -d "$APP_PATH" ]] || die "IPA has no Payload/Runner.app"
IPA_BUNDLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Info.plist")"
IPA_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Info.plist")"
IPA_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PATH/Info.plist")"
[[ "$IPA_BUNDLE" == "$BUNDLE_ID" ]] || die "IPA bundle id $IPA_BUNDLE != $BUNDLE_ID"
[[ "$IPA_VERSION" == "$VERSION" ]] || die "IPA version $IPA_VERSION != $VERSION"
[[ "$IPA_BUILD" == "$BUILD_NUMBER" ]] || die "IPA build $IPA_BUILD != $BUILD_NUMBER"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
python3 -B "$ROOT/tooling/ios/verify-engine-payload.py" "$IPA"

SHA256="$(shasum -a 256 "$IPA" | cut -d' ' -f1)"
SIZE="$(stat -f '%z' "$IPA")"
COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')"
BRANCH="$(git -C "$ROOT" branch --show-current 2>/dev/null || printf 'unknown')"
DIRTY=false
if [[ -n "$DIRTY_STATUS" ]]; then DIRTY=true; fi
BUILT_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '%s\n' "$DIRTY_STATUS" >"$RELEASE_DIR/git-status.txt"

write_ledger() {
  local upload_state="$1"
  python3 - "$RELEASE_DIR/release.json" "$VERSION" "$BUILD_NUMBER" "$BUNDLE_ID" "$IPA" \
    "$SHA256" "$SIZE" "$COMMIT" "$BRANCH" "$DIRTY" "$BUILT_AT" "$upload_state" \
    "$(xcodebuild -version | tr '\n' ' ')" "$(xcrun --sdk iphoneos --show-sdk-version)" <<'PY'
import json, pathlib, sys
out, version, build, bundle, ipa, sha, size, commit, branch, dirty, built_at, upload, xcode, sdk = sys.argv[1:]
data = {
    'schema': 1,
    'platform': 'iOS',
    'distribution': 'TestFlight',
    'bundle_id': bundle,
    'marketing_version': version,
    'build_number': build,
    'ipa': ipa,
    'sha256': sha,
    'bytes': int(size),
    'git_commit': commit,
    'git_branch': branch,
    'git_dirty': dirty == 'true',
    'built_at': built_at,
    'xcode': xcode,
    'ios_sdk': sdk,
    'upload_status': upload,
    'processing': 'not polled by request',
    'validation_log': str(pathlib.Path(out).parent / 'altool-validate.log'),
    'upload_log': str(pathlib.Path(out).parent / 'altool-upload.log'),
}
pathlib.Path(out).write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
PY
}

write_ledger "built-not-uploaded"

if (( BUILD_ONLY )); then
  note "Build complete (upload intentionally skipped)"
  printf 'IPA: %s\nSHA-256: %s\nLedger: %s\n' "$IPA" "$SHA256" "$RELEASE_DIR/release.json"
  exit 0
fi

note "Validating with App Store Connect ($AUTH_LABEL)"
if ! xcrun altool --validate-app -f "$IPA" "${ALT_AUTH[@]}" --output-format json 2>&1 | tee "$RELEASE_DIR/altool-validate.log"; then
  write_ledger "validation-failed"
  die "App Store Connect validation failed; see $RELEASE_DIR/altool-validate.log"
fi

note "Uploading to TestFlight (no processing poll)"
if ! xcrun altool --upload-package "$IPA" "${ALT_AUTH[@]}" --output-format json 2>&1 | tee "$RELEASE_DIR/altool-upload.log"; then
  write_ledger "upload-failed"
  die "TestFlight upload failed; see $RELEASE_DIR/altool-upload.log"
fi

write_ledger "uploaded"

printf '\nTestFlight upload accepted by altool.\n'
printf 'Version: %s\nBuild: %s\nBundle: %s\n' "$VERSION" "$BUILD_NUMBER" "$BUNDLE_ID"
printf 'IPA: %s\nSHA-256: %s\nLedger: %s\n' "$IPA" "$SHA256" "$RELEASE_DIR/release.json"
printf 'Processing was not polled; check TestFlight when convenient.\n'
