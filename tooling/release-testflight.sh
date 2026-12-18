#!/usr/bin/env bash
# Build one iOS release IPA, upload it, wait for Apple to mark it VALID, and add
# it to the configured internal TestFlight group.
#
# Default: read the marketing version from app/pubspec.yaml, choose a unique
# timestamp build number, run the local-mode guards, prepare the DSH engine,
# build/export a signed App Store IPA, verify its metadata/payload/signature,
# validate it with altool, and upload it to App Store Connect.
#
# Authentication is loaded from the repository-local .env file, then checked
# before the long build. Automatic beta-group assignment requires an App Store
# Connect API key:
#   ASC_API_KEY_ID + ASC_API_ISSUER_ID (+ optional ASC_API_PRIVATE_KEY_PATH)
# Secrets are read from the invoking environment and are never printed.
#
# Usage:
#   ./tooling/release-testflight.sh
#   ./tooling/release-testflight.sh --version 0.1.4 --build-number 2030491000
#   ./tooling/release-testflight.sh --build-only
#   ./tooling/release-testflight.sh --check
#
# The script polls only for the exact uploaded build to become VALID so it can
# attach the configured beta group. It does not wait for tester invitations or
# any later TestFlight activity.
set -Eeuo pipefail
umask 077
# Release commands must be non-interactive. A user-level GIT_PAGER=less must not
# turn `git diff --check` or any nested Git command into a full-screen pager.
export PAGER=cat
export GIT_PAGER=cat
export MANPAGER=cat
export GIT_EDITOR=true
export GIT_SEQUENCE_EDITOR=true
export GIT_TERMINAL_PROMPT=0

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

PYTHON="${PYTHON:-python3}"

ROOT="$SCRIPT_ROOT"
APP="$ROOT/app"
BUNDLE_ID="com.huace.windchatbuddy.mobile"
EXPORT_OPTIONS="$ROOT/tooling/ios/ExportOptions.plist"
APPSTORE_APP_ID="${ASC_APP_ID:-}"
BETA_GROUP_ID="${ASC_BETA_GROUP_ID:-}"
BETA_GROUP_NAME="${ASC_BETA_GROUP_NAME:-}"
BETA_GROUP_TIMEOUT="${ASC_BETA_GROUP_TIMEOUT_SECONDS:-2700}"

VERSION=""
BUILD_NUMBER=""
OUTPUT_ROOT="$ROOT/dist/testflight"
FLUTTER_BIN="${FLUTTER_BIN:-}"
CHECK_ONLY=0
BUILD_ONLY=0
GROUP_ONLY=0
PUSH_VERSION=0
REQUIRE_CLEAN=0
BUMP=0
BUMP_ACTIVE=0
BUMP_COMMITTED=0
BUMP_BACKUP=""
BUMP_JSON=""
OLD_VERSION=""
RELEASE_COMMIT=""
RELEASE_TAG=""
PUSH_STATUS="not-requested"
IPA_TMP=""
MIN_FREE_GB="${DSH_IOS_MIN_FREE_GB:-15}"
SQLITE3_ASSET_CACHE="${SQLITE3_ASSET_CACHE:-$HOME/Library/Caches/windchat-ios-native-assets/sqlite3}"

cleanup() {
  if [[ -n "$IPA_TMP" ]]; then rm -rf "$IPA_TMP"; fi
  if (( BUMP_ACTIVE && ! BUMP_COMMITTED )) && [[ -n "$BUMP_BACKUP" && -f "$BUMP_BACKUP" ]]; then
    cp "$BUMP_BACKUP" "$APP/pubspec.yaml"
  fi
  [[ -z "$BUMP_BACKUP" ]] || rm -f "$BUMP_BACKUP"
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Build one iOS release IPA, upload it, and add it to the configured TestFlight group.

Usage:
  ./tooling/release-testflight.sh
  ./tooling/release-testflight.sh --bump
  ./tooling/release-testflight.sh --version 0.1.4 --build-number 2030491000
  ./tooling/release-testflight.sh --build-only
  ./tooling/release-testflight.sh --group-only --build-number 2030491000
  ./tooling/release-testflight.sh --push-version --build-number 2030491000
  ./tooling/release-testflight.sh --check

Options:
  --version X.Y.Z          Marketing version; default: app/pubspec.yaml
  --build-number N        Unique CFBundleVersion; default: time-based build number
  --output-root DIR       Artifact root; default: dist/testflight
  --flutter PATH          Flutter executable; default: PATH or ~/tools/flutter
  --bump                  Increment patch version, commit pubspec.yaml, tag it, and push after success
  --check                 Run preflight and local-mode guards only
  --build-only            Build and verify the IPA, but do not upload
  --group-only            Resume only the TestFlight group assignment for an uploaded build
  --push-version          Push an existing local release bump/tag without rebuilding or uploading
  --require-clean         Fail when git status is not clean

Authentication (required for uploads; also checked by --check):
  ASC_API_KEY_ID + ASC_API_ISSUER_ID
  optional ASC_API_PRIVATE_KEY_PATH

Automatic TestFlight group assignment requires API-key authentication and:
  ASC_APP_ID
  ASC_BETA_GROUP_ID
  ASC_BETA_GROUP_NAME
  ASC_BETA_GROUP_TIMEOUT_SECONDS (optional; default 2700)

The script loads .env from the repository root before reading these variables.
Set RELEASE_TESTFLIGHT_ENV_FILE to use a different local env file.

--bump cannot be combined with --version. It changes only app/pubspec.yaml,
commits that file after a successful build/upload, creates the matching vX.Y.Z
tag, and atomically pushes the release branch and tag. It fails without rewriting
history if the push is rejected.

The script never prints credentials. It waits only until the new build is VALID,
adds the group, verifies the association, and exits.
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
    --bump) BUMP=1; shift ;;
    --check) CHECK_ONLY=1; shift ;;
    --build-only) BUILD_ONLY=1; shift ;;
    --group-only) GROUP_ONLY=1; shift ;;
    --push-version) PUSH_VERSION=1; shift ;;
    --require-clean) REQUIRE_CLEAN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (run --help)" ;;
  esac
done

if (( GROUP_ONLY )); then
  (( ! CHECK_ONLY && ! BUILD_ONLY && ! BUMP && ! PUSH_VERSION )) || die "--group-only cannot be combined with --check, --build-only, --bump or --push-version."
  [[ -n "$BUILD_NUMBER" ]] || die "--group-only requires --build-number."
fi
if (( PUSH_VERSION )); then
  (( ! CHECK_ONLY && ! BUILD_ONLY && ! BUMP && ! GROUP_ONLY )) || die "--push-version cannot be combined with --check, --build-only, --bump or --group-only."
fi

[[ "$(uname -s)" == Darwin ]] || die "TestFlight builds require macOS."
[[ -d "$APP/ios/Runner.xcodeproj" ]] || die "missing app/ios/Runner.xcodeproj"
[[ -f "$EXPORT_OPTIONS" ]] || die "missing tooling/ios/ExportOptions.plist"

if (( ! GROUP_ONLY && ! PUSH_VERSION )); then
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
fi

if (( GROUP_ONLY || PUSH_VERSION )); then
  for command in xcrun python3; do
    command -v "$command" >/dev/null 2>&1 || die "required command not found: $command"
  done
else
  for command in xcodebuild xcrun security python3 plutil unzip codesign shasum; do
    command -v "$command" >/dev/null 2>&1 || die "required command not found: $command"
  done
fi

if [[ -z "$BUILD_NUMBER" ]]; then
  (( PUSH_VERSION == 0 )) || die "--push-version requires --build-number."
  BUILD_NUMBER="$(python3 "$ROOT/tooling/build_number.py")"
fi
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || die "build number must be numeric: $BUILD_NUMBER"
[[ "$MIN_FREE_GB" =~ ^[0-9]+$ ]] || die "DSH_IOS_MIN_FREE_GB must be a non-negative integer"

free_kb() {
  df -Pk "$ROOT" | awk 'NR == 2 { print $4 }'
}

clean_stale_build_outputs() {
  local before after app_real workspace
  before="$(free_kb)"
  note "Cleaning stale Flutter and Xcode build outputs"
  # A failed App Store archive can leave tens of gigabytes behind. These are
  # generated build products only; source, credentials, release ledgers and
  # uploaded IPAs are not touched.
  (cd "$APP" && "$FLUTTER_BIN" clean >/dev/null) || die "flutter clean failed"
  app_real="$(cd "$APP" && pwd -P)"
  for workspace in "$HOME/Library/Developer/Xcode/DerivedData"/Runner-*; do
    [[ -d "$workspace" ]] || continue
    info_workspace="$(plutil -extract WorkspacePath raw -o - "$workspace/info.plist" 2>/dev/null || true)"
    if [[ "$info_workspace" == "$app_real/ios/Runner.xcworkspace" ]]; then
      /bin/rm -rf "$workspace"
    fi
  done
  after="$(free_kb)"
  printf 'Free space after cleanup: %s GB\n' "$(awk -v kb="$after" 'BEGIN { printf "%.1f", kb / 1024 / 1024 }')"
}

if (( ! CHECK_ONLY && ! GROUP_ONLY && ! PUSH_VERSION )); then
  clean_stale_build_outputs
  FREE_KB="$(free_kb)"
  MIN_FREE_KB="$(( MIN_FREE_GB * 1024 * 1024 ))"
  if (( FREE_KB < MIN_FREE_KB )); then
    die "not enough free space: need ${MIN_FREE_GB} GB, have $(awk -v kb="$FREE_KB" 'BEGIN { printf "%.1f", kb / 1024 / 1024 }') GB after cleaning generated build outputs; remove old IPAs under $OUTPUT_ROOT or free disk space"
  fi
fi

if (( BUMP )); then
  [[ -z "$VERSION" ]] || die "--bump cannot be combined with --version"
  if (( CHECK_ONLY )); then
    BUMP_JSON="$(python3 -B "$ROOT/tooling/bump_mobile_version.py" --pubspec "$APP/pubspec.yaml" --build-number "$BUILD_NUMBER" --dry-run)"
    OLD_VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["old_version"])')"
    VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["new_version"])')"
  else
    BUMP_BACKUP="$(mktemp "${TMPDIR:-/tmp}/windbuddy-pubspec.XXXXXX")"
    cp "$APP/pubspec.yaml" "$BUMP_BACKUP"
    BUMP_ACTIVE=1
    BUMP_JSON="$(python3 -B "$ROOT/tooling/bump_mobile_version.py" --pubspec "$APP/pubspec.yaml" --build-number "$BUILD_NUMBER")"
    OLD_VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["old_version"])')"
    VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["new_version"])')"
  fi
else
  if [[ -z "$VERSION" ]]; then
    VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$APP/pubspec.yaml")"
  fi
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || die "invalid marketing version: $VERSION"

if (( ! GROUP_ONLY && ! PUSH_VERSION )); then
  xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 || die "Xcode first-launch tasks are incomplete; run xcodebuild -runFirstLaunch."
  xcrun --sdk iphoneos --show-sdk-version >/dev/null || die "iOS device SDK is not installed."
  plutil -lint "$EXPORT_OPTIONS" >/dev/null || die "invalid ExportOptions.plist"
  [[ "$(plutil -extract method raw -o - "$EXPORT_OPTIONS")" == app-store-connect ]] || die "ExportOptions method must be app-store-connect."
  security find-identity -v -p codesigning 2>/dev/null | grep -q '"Apple Distribution:' || die "no Apple Distribution signing identity is available."
fi

ALT_AUTH=()
AUTH_LABEL=""
SELECTED_API_KEY_ID=""
SELECTED_API_ISSUER_ID=""
SELECTED_API_KEY_PATH=""

select_auth() {
  local api_key_id="${ASC_API_KEY_ID:-${APP_STORE_CONNECT_API_KEY_ID:-}}"
  local issuer="${ASC_API_ISSUER_ID:-${APP_STORE_CONNECT_API_ISSUER_ID:-}}"
  local key_path="${ASC_API_PRIVATE_KEY_PATH:-${APP_STORE_CONNECT_API_KEY_PATH:-}}"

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
    SELECTED_API_KEY_ID="$api_key_id"
    SELECTED_API_ISSUER_ID="$issuer"
    SELECTED_API_KEY_PATH="$key_path"
    return
  fi
  die "ASC_API_KEY_ID and ASC_API_ISSUER_ID are required for automatic TestFlight group assignment."
}

if (( ! BUILD_ONLY && ! PUSH_VERSION )); then
  select_auth
  [[ -n "$SELECTED_API_KEY_ID" ]] || die "automatic TestFlight group assignment requires App Store Connect API-key authentication."
  [[ -n "$APPSTORE_APP_ID" ]] || die "ASC_APP_ID is required for automatic TestFlight group assignment."
  [[ -n "$BETA_GROUP_ID" ]] || die "ASC_BETA_GROUP_ID is required for automatic TestFlight group assignment."
  [[ -n "$BETA_GROUP_NAME" ]] || die "ASC_BETA_GROUP_NAME is required for automatic TestFlight group assignment."
  [[ "$BETA_GROUP_TIMEOUT" =~ ^[1-9][0-9]*$ ]] || die "ASC_BETA_GROUP_TIMEOUT_SECONDS must be a positive integer."
fi

if (( GROUP_ONLY )); then
  GROUP_DIR="$OUTPUT_ROOT/group-$BUILD_NUMBER"
  mkdir -p "$GROUP_DIR"
  GROUP_RESULT="$GROUP_DIR/testflight-group.json"
  GROUP_LOG="$GROUP_DIR/testflight-group.log"
  note "Resuming TestFlight group assignment for build $BUILD_NUMBER"
  if ! "$PYTHON" -B "$ROOT/tooling/appstore_testflight_group.py" \
    --app-id "$APPSTORE_APP_ID" \
    --build-number "$BUILD_NUMBER" \
    --group-id "$BETA_GROUP_ID" \
    --group-name "$BETA_GROUP_NAME" \
    --key-id "$SELECTED_API_KEY_ID" \
    --issuer-id "$SELECTED_API_ISSUER_ID" \
    --key-path "$SELECTED_API_KEY_PATH" \
    --timeout-seconds "$BETA_GROUP_TIMEOUT" \
    --output "$GROUP_RESULT" 2>&1 | tee "$GROUP_LOG"; then
    die "TestFlight group assignment failed; see $GROUP_LOG. The uploaded build was not changed."
  fi
  printf '\nTestFlight build %s is in group %s (%s).\n' "$BUILD_NUMBER" "$BETA_GROUP_NAME" "$BETA_GROUP_ID"
  printf 'Group receipt: %s\n' "$GROUP_RESULT"
  exit 0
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

if (( BUMP )); then
  upstream="$(git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  [[ -n "$upstream" ]] || die "--bump needs an upstream branch so it can push the release commit."
  git -C "$ROOT" fetch --quiet || die "--bump could not fetch $upstream."
  RELEASE_TAG="v$VERSION"
  if git -C "$ROOT" rev-parse -q --verify "refs/tags/$RELEASE_TAG" >/dev/null; then
    die "release tag $RELEASE_TAG already exists locally; refusing to reuse or move it."
  fi
  remote="${upstream%%/*}"
  remote_tag="$(git -C "$ROOT" ls-remote --tags "$remote" "refs/tags/$RELEASE_TAG" 2>/dev/null || true)"
  [[ -z "$remote_tag" ]] || die "release tag $RELEASE_TAG already exists on $remote; refusing to reuse or move it."
  read -r ahead behind <<<"$(git -C "$ROOT" rev-list --left-right --count 'HEAD...@{u}')"
  if (( behind > 0 )); then
    if (( CHECK_ONLY )); then
      printf 'warning: --bump would fail to push: branch is behind %s by %s commit(s).\n' "$upstream" "$behind" >&2
    else
      die "branch is behind $upstream by $behind commit(s); sync it before --bump so the release commit can be pushed."
    fi
  fi
fi

if (( ! PUSH_VERSION )); then
  note "Running local-mode release guards"
  python3 -B "$ROOT/tooling/ios/test-channel-contract.py" -v
  python3 -B "$ROOT/tooling/ios/test-guest-embedding.py" -v
  python3 -B "$ROOT/tooling/ios/test-local-mode-contract.py" -v
  python3 -B "$ROOT/tooling/ios/test-engine-payload.py" -v
  git --no-pager -C "$ROOT" diff --check
fi

if (( CHECK_ONLY )); then
  note "Checking locked Flutter dependencies"
  if ! (cd "$APP" && "$FLUTTER_BIN" pub get --enforce-lockfile) 2>&1; then
    die "Flutter dependencies do not match app/pubspec.lock. Run 'cd app && flutter pub get', review app/pubspec.lock, then rerun."
  fi
  printf '\nTestFlight release preflight passed.\n'
  printf 'Version: %s\nBuild: %s\nBundle: %s\n' "$VERSION" "$BUILD_NUMBER" "$BUNDLE_ID"
  if (( BUMP )); then printf 'Version bump (dry run): %s -> %s\n' "$OLD_VERSION" "$VERSION"; fi
  if (( ! BUILD_ONLY )); then printf 'Authentication: %s\n' "$AUTH_LABEL"; fi
  printf 'Xcode: %s\nSDK: iOS %s\nFlutter: %s\n' \
    "$(xcodebuild -version | tr '\n' ' ')" \
    "$(xcrun --sdk iphoneos --show-sdk-version)" \
    "$("$FLUTTER_BIN" --version | head -n 1)"
  exit 0
fi

push_release_version_atomic() {
  local success_state="$1"
  local branch upstream remote merge tag attempt bump_commit bump_base remote_tip remote_tag
  branch="$(git -C "$ROOT" branch --show-current)"
  upstream="$(git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  [[ -n "$branch" && -n "$upstream" ]] || die "release push requires a checked-out branch with an upstream."
  remote="${upstream%%/*}"
  merge="$(git -C "$ROOT" config --get "branch.$branch.merge")"
  [[ -n "$remote" && -n "$merge" ]] || die "cannot resolve the upstream branch for $branch."

  tag="$RELEASE_TAG"
  bump_commit="$(git -C "$ROOT" rev-parse HEAD)"
  bump_base="$(git -C "$ROOT" rev-parse "$bump_commit^")"
  PUSH_STATUS="failed"
  for attempt in 1 2 3; do
    note "Atomically pushing release commit and tag to $remote/$branch (attempt $attempt/3)"
    if git -C "$ROOT" push --atomic "$remote" "HEAD:$merge" "refs/tags/$tag"; then
      PUSH_STATUS="pushed"
      COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
      RELEASE_COMMIT="$COMMIT"
      return 0
    fi

    (( attempt < 3 )) || break
    note "Push rejected; checking whether $remote/$branch advanced during the build"
    if ! git -C "$ROOT" fetch --quiet "$remote" "$branch"; then
      sleep 2
      continue
    fi
    remote_tip="$(git -C "$ROOT" rev-parse "$remote/$branch")"
    remote_tag="$(git -C "$ROOT" ls-remote --tags "$remote" "refs/tags/$tag" 2>/dev/null || true)"
    if [[ -n "$remote_tag" ]]; then
      [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-tag-conflict"
      die "release tag $tag already exists on $remote; refusing to move or overwrite it"
    fi
    if ! git -C "$ROOT" merge-base --is-ancestor "$bump_base" "$remote_tip"; then
      [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-diverged"
      die "$remote/$branch diverged from the release commit; refusing history rewrite"
    fi
    if [[ "$remote_tip" == "$bump_base" ]]; then
      sleep 2
      continue
    fi

    note "Rebasing only the release version commit onto $remote/$branch"
    if ! git -C "$ROOT" rebase --onto "$remote_tip" "$bump_base" "$bump_commit"; then
      git -C "$ROOT" rebase --abort >/dev/null 2>&1 || true
      [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-rebase-failed"
      die "could not rebase the release version commit onto $remote/$branch; local commit and tag were kept"
    fi
    bump_commit="$(git -C "$ROOT" rev-parse HEAD)"
    bump_base="$(git -C "$ROOT" rev-parse "$bump_commit^")"
    COMMIT="$bump_commit"
    RELEASE_COMMIT="$bump_commit"
    if ! git -C "$ROOT" tag -d "$tag" >/dev/null 2>&1; then
      [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-tag-rebind-failed"
      die "release commit was rebased, but the local tag $tag could not be replaced"
    fi
    if ! git -C "$ROOT" tag -a "$tag" -m "Mobile release $VERSION+$BUILD_NUMBER"; then
      [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-tag-rebind-failed"
      die "release commit was rebased, but recreating tag $tag failed"
    fi
  done
  [[ -z "${RELEASE_DIR:-}" ]] || write_ledger "${success_state}-push-failed"
  die "build succeeded; commit and tag are local, but the atomic push failed after retries. Run: $ROOT/tooling/release-testflight.sh --push-version --build-number $BUILD_NUMBER"
}

resume_release_push() {
  local tag tag_commit actual_version actual_build
  [[ -z "$(git -C "$ROOT" status --porcelain)" ]] || die "--push-version requires a clean worktree."
  [[ -n "$VERSION" && -n "$BUILD_NUMBER" ]] || die "--push-version requires --version and --build-number, or a valid pubspec."
  tag="v$VERSION"
  git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "local release tag $tag does not exist."
  tag_commit="$(git -C "$ROOT" rev-parse "$tag^{commit}")"
  COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
  [[ "$tag_commit" == "$COMMIT" ]] || die "local release tag $tag does not point at HEAD."
  actual_version="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$APP/pubspec.yaml")"
  actual_build="$(sed -n 's/^version:[[:space:]]*[^+]*+\([0-9][^[:space:]]*\).*/\1/p' "$APP/pubspec.yaml")"
  [[ "$actual_version" == "$VERSION" && "$actual_build" == "$BUILD_NUMBER" ]] || die "HEAD pubspec version $actual_version+$actual_build does not match --version $VERSION --build-number $BUILD_NUMBER."
  RELEASE_TAG="$tag"
  RELEASE_COMMIT="$COMMIT"
  note "Pushing existing release commit $COMMIT and tag $tag without rebuilding"
  push_release_version_atomic "push-version"
  printf 'Release commit: %s\nRelease tag: %s\n' "$RELEASE_COMMIT" "$RELEASE_TAG"
}

if (( PUSH_VERSION )); then
  resume_release_push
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

note "Seeding pinned sqlite3 iOS device asset"
if ! python3 -B "$ROOT/tooling/ios/seed_sqlite3_cache.py" \
  --config "$APP/.dart_tool/package_config.json" \
  --cache-root "$SQLITE3_ASSET_CACHE" 2>&1 | tee "$RELEASE_DIR/seed-sqlite3.log"; then
  die "could not seed the pinned sqlite3 iOS asset; cache it under $SQLITE3_ASSET_CACHE or restore GitHub access"
fi

note "Patching pinned Darwin dependencies"
python3 -B "$ROOT/tooling/ios/patch-pub-dependencies.py" | tee "$RELEASE_DIR/patch-pub-dependencies.log"

note "Preparing the bundled local DSH runtime"
bash "$ROOT/tooling/ios/prepare-engine.sh" 2>&1 | tee "$RELEASE_DIR/prepare-engine.log"

note "Building signed App Store IPA"
(
  cd "$APP"
  "$FLUTTER_BIN" build ipa --release --no-pub \
    --build-name "$VERSION" \
    --build-number "$BUILD_NUMBER" \
    "--dart-define=DSH_APP_VERSION=$VERSION+$BUILD_NUMBER" \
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
    "$(xcodebuild -version | tr '\n' ' ')" "$(xcrun --sdk iphoneos --show-sdk-version)" \
    "$PROCESSING_STATE" "$BETA_GROUP_ID" "$BETA_GROUP_NAME" "$GROUP_ASSIGNED" \
    "$BUMP" "$OLD_VERSION" "$BUMP_COMMITTED" "$RELEASE_COMMIT" "$RELEASE_TAG" "$PUSH_STATUS" <<'PY'
import json, pathlib, sys
out, version, build, bundle, ipa, sha, size, commit, branch, dirty, built_at, upload, xcode, sdk, processing, group_id, group_name, group_assigned, bump, old_version, bump_committed, release_commit, release_tag, push_status = sys.argv[1:]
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
    'processing': processing,
    'testflight_group': {
        'id': group_id,
        'name': group_name,
        'assigned': group_assigned == 'true',
    },
    'version_bump': {
        'enabled': bump == '1',
        'old_version': old_version or None,
        'new_version': version,
        'committed': bump_committed == '1',
        'commit': release_commit or None,
        'tag': release_tag or None,
        'push': push_status,
    },
    'validation_log': str(pathlib.Path(out).parent / 'altool-validate.log'),
    'upload_log': str(pathlib.Path(out).parent / 'altool-upload.log'),
    'group_log': str(pathlib.Path(out).parent / 'testflight-group.log'),
}
pathlib.Path(out).write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
PY
}

commit_release_version() {
  local success_state="$1"
  local tag tag_commit
  (( BUMP )) || return 0

  note "Committing version bump $OLD_VERSION -> $VERSION+$BUILD_NUMBER"
  git --no-pager -C "$ROOT" diff --check -- app/pubspec.yaml
  if ! git -C "$ROOT" commit --only -m "chore(release): mobile $VERSION+$BUILD_NUMBER" -- app/pubspec.yaml; then
    write_ledger "${success_state}-commit-failed"
    die "build succeeded, but committing the version bump failed"
  fi
  BUMP_COMMITTED=1
  COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
  RELEASE_COMMIT="$COMMIT"

  tag="$RELEASE_TAG"
  if git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    tag_commit="$(git -C "$ROOT" rev-parse "$tag^{commit}")"
    if [[ "$tag_commit" != "$COMMIT" ]]; then
      write_ledger "${success_state}-tag-exists"
      die "release tag $tag already exists at another commit; refusing to move or overwrite it"
    fi
    note "Reusing local release tag $tag from the interrupted push"
  else
    note "Tagging release $tag"
    if ! git -C "$ROOT" tag -a "$tag" -m "Mobile release $VERSION+$BUILD_NUMBER"; then
      write_ledger "${success_state}-tag-failed"
      die "build succeeded and the version commit is local, but creating tag $tag failed"
    fi
  fi
  RELEASE_TAG="$tag"
  push_release_version_atomic "$success_state"
}

PROCESSING_STATE="not-uploaded"
GROUP_ASSIGNED=false
write_ledger "built-not-uploaded"

if (( BUILD_ONLY )); then
  commit_release_version "built"
  note "Build complete (upload intentionally skipped)"
  printf 'IPA: %s\nSHA-256: %s\nLedger: %s\n' "$IPA" "$SHA256" "$RELEASE_DIR/release.json"
  if (( BUMP )); then printf 'Release commit: %s\nRelease tag: %s (pushed)\n' "$RELEASE_COMMIT" "$RELEASE_TAG"; fi
  exit 0
fi

note "Validating with App Store Connect ($AUTH_LABEL)"
if ! xcrun altool --validate-app -f "$IPA" "${ALT_AUTH[@]}" --output-format json 2>&1 | tee "$RELEASE_DIR/altool-validate.log"; then
  write_ledger "validation-failed"
  die "App Store Connect validation failed; see $RELEASE_DIR/altool-validate.log"
fi

note "Uploading to TestFlight"
if ! xcrun altool --upload-package "$IPA" "${ALT_AUTH[@]}" --output-format json 2>&1 | tee "$RELEASE_DIR/altool-upload.log"; then
  write_ledger "upload-failed"
  die "TestFlight upload failed; see $RELEASE_DIR/altool-upload.log"
fi

PROCESSING_STATE="processing"
commit_release_version "uploaded"
write_ledger "uploaded"

note "Waiting for build $BUILD_NUMBER and adding TestFlight group '$BETA_GROUP_NAME'"
GROUP_RESULT="$RELEASE_DIR/testflight-group.json"
if ! "$PYTHON" -B "$ROOT/tooling/appstore_testflight_group.py" \
  --app-id "$APPSTORE_APP_ID" \
  --build-number "$BUILD_NUMBER" \
  --group-id "$BETA_GROUP_ID" \
  --group-name "$BETA_GROUP_NAME" \
  --key-id "$SELECTED_API_KEY_ID" \
  --issuer-id "$SELECTED_API_ISSUER_ID" \
  --key-path "$SELECTED_API_KEY_PATH" \
  --timeout-seconds "$BETA_GROUP_TIMEOUT" \
  --output "$GROUP_RESULT" 2>&1 | tee "$RELEASE_DIR/testflight-group.log"; then
  write_ledger "uploaded-group-failed"
  die "build uploaded and version metadata persisted, but TestFlight group assignment failed; rerun group assignment with: $ROOT/tooling/release-testflight.sh --group-only --build-number $BUILD_NUMBER"
fi
PROCESSING_STATE="VALID"
GROUP_ASSIGNED=true
write_ledger "uploaded-and-grouped"

printf '\nTestFlight upload accepted and added to the test group.\n'
printf 'Version: %s\nBuild: %s\nBundle: %s\n' "$VERSION" "$BUILD_NUMBER" "$BUNDLE_ID"
printf 'TestFlight group: %s (%s)\n' "$BETA_GROUP_NAME" "$BETA_GROUP_ID"
if (( BUMP )); then printf 'Version bump: %s -> %s (%s, pushed)\nRelease tag: %s (pushed)\n' "$OLD_VERSION" "$VERSION" "$RELEASE_COMMIT" "$RELEASE_TAG"; fi
printf 'IPA: %s\nSHA-256: %s\nLedger: %s\n' "$IPA" "$SHA256" "$RELEASE_DIR/release.json"
printf 'Build state: VALID. Group assignment verified; tester invitations may process asynchronously.\n'
