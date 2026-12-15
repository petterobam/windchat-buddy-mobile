#!/usr/bin/env bash
# Build one signed Android arm64 release APK, publish it to the AIGC OSS, and
# write local release evidence. Credentials and OSS configuration come from the
# repository-local .env file, which is ignored by Git.
#
# Usage:
#   ./tooling/release-android.sh
#   ./tooling/release-android.sh --version 0.1.4 --build-number 2030493000
#   ./tooling/release-android.sh --build-only
#   ./tooling/release-android.sh --check
#
# The default is a public arm64 APK without the separately licensed whale-girl
# companion pack. Pass --with-companion after making DSH_COMPANION_PACK point
# to that pack when it should be bundled.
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
ENV_FILE="${RELEASE_ANDROID_ENV_FILE:-$SCRIPT_ROOT/.env}"
if [[ -f "$ENV_FILE" ]]; then
  env_mode="$(stat -f '%Lp' "$ENV_FILE" 2>/dev/null || stat -c '%a' "$ENV_FILE")"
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
VERSION=""
BUILD_NUMBER=""
OUTPUT_ROOT="$ROOT/dist/android"
FLUTTER_BIN="${FLUTTER_BIN:-}"
ABI=arm64
CHECK_MODE=0
BUILD_ONLY=0
REQUIRE_CLEAN=0
WITH_COMPANION=0
BUMP=0
BUMP_ACTIVE=0
BUMP_COMMITTED=0
BUMP_BACKUP=""
OLD_VERSION=""
RELEASE_COMMIT=""
RELEASE_TAG=""
PUSH_STATUS="not-requested"

cleanup() {
  if (( BUMP_ACTIVE && ! BUMP_COMMITTED )) && [[ -n "$BUMP_BACKUP" && -f "$BUMP_BACKUP" ]]; then
    cp "$BUMP_BACKUP" "$APP/pubspec.yaml"
  fi
  [[ -z "$BUMP_BACKUP" ]] || rm -f "$BUMP_BACKUP"
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Build and publish a signed Android arm64 release APK.

Usage:
  ./tooling/release-android.sh
  ./tooling/release-android.sh --bump
  ./tooling/release-android.sh --version 0.1.4 --build-number 2030493000
  ./tooling/release-android.sh --build-only
  ./tooling/release-android.sh --check

Options:
  --version X.Y.Z          Marketing version; default: app/pubspec.yaml
  --build-number N        Unique versionCode; default: time-based build number
  --output-root DIR       Artifact root; default: dist/android
  --flutter PATH          Flutter executable; default: PATH or ~/tools/flutter
  --abi arm64|all         APK ABI set; default: arm64
  --with-companion        Bundle the separately licensed companion pack
  --bump                  Increment patch version, commit pubspec.yaml, tag it, and push after success
  --check                 Validate toolchain, signing, runtime and upload config
  --build-only            Build and verify locally without uploading
  --require-clean         Fail when git status is not clean

Required .env values for upload:
  AIGC_WIND_CHAT_BACKEND
  AIGC_WIND_CHAT_ENV_FILE
  AIGC_WIND_CHAT_PYTHON
  MOBILE_ANDROID_URL
  MOBILE_LATEST_URL

--bump cannot be combined with --version. It changes only app/pubspec.yaml,
commits that file after a successful build/upload, creates the matching vX.Y.Z
tag, and atomically pushes the release branch and tag. It fails without rewriting
history if the push is rejected. The script does not poll any remote processing;
a successful exit means every upload call completed and the public URL returned
HTTP 200.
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
    --output-root) OUTPUT_ROOT=${2:?--output-root needs a path}; shift 2 ;;
    --output-root=*) OUTPUT_ROOT=${1#*=}; shift ;;
    --flutter) FLUTTER_BIN=${2:?--flutter needs a path}; shift 2 ;;
    --flutter=*) FLUTTER_BIN=${1#*=}; shift ;;
    --abi) ABI=${2:?--abi needs arm64 or all}; shift 2 ;;
    --abi=*) ABI=${1#*=}; shift ;;
    --with-companion) WITH_COMPANION=1; shift ;;
    --bump) BUMP=1; shift ;;
    --check) CHECK_MODE=1; shift ;;
    --build-only) BUILD_ONLY=1; shift ;;
    --require-clean) REQUIRE_CLEAN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (run --help)" ;;
  esac
done

[[ "$ABI" == arm64 || "$ABI" == all ]] || die "--abi must be arm64 or all"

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
export PATH="$(dirname "$FLUTTER_BIN"):$PATH"

for command in python3 git java unzip shasum curl; do
  command -v "$command" >/dev/null 2>&1 || die "required command not found: $command"
done

if [[ -z "$BUILD_NUMBER" ]]; then
  BUILD_NUMBER="$(python3 "$ROOT/tooling/build_number.py")"
fi
python3 "$ROOT/tooling/build_number.py" --check "$BUILD_NUMBER" >/dev/null || die "invalid Android build number: $BUILD_NUMBER"

if (( BUMP )); then
  [[ -z "$VERSION" ]] || die "--bump cannot be combined with --version"
  if (( CHECK_MODE )); then
    BUMP_JSON="$(python3 -B "$ROOT/tooling/bump_mobile_version.py" --pubspec "$APP/pubspec.yaml" --build-number "$BUILD_NUMBER" --dry-run)"
    OLD_VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["old_version"])')"
    VERSION="$(printf '%s' "$BUMP_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["new_version"])')"
  else
    BUMP_BACKUP="$(mktemp "${TMPDIR:-/tmp}/windbuddy-android-pubspec.XXXXXX")"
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

KEY_PROPERTIES="$APP/android/key.properties"
[[ -f "$KEY_PROPERTIES" ]] || die "missing app/android/key.properties; release APKs must not use debug signing."
key_mode="$(stat -f '%Lp' "$KEY_PROPERTIES" 2>/dev/null || stat -c '%a' "$KEY_PROPERTIES")"
(( (8#$key_mode & 077) == 0 )) || die "app/android/key.properties is readable by group/others; run: chmod 600 '$KEY_PROPERTIES'"
python3 - "$KEY_PROPERTIES" "$APP/android" <<'PY'
from pathlib import Path
import sys
props, android = Path(sys.argv[1]), Path(sys.argv[2])
values = {}
for line in props.read_text(encoding='utf-8').splitlines():
    if '=' not in line or line.lstrip().startswith('#'):
        continue
    key, value = line.split('=', 1)
    values[key.strip()] = value.strip()
for key in ('storeFile', 'storePassword', 'keyAlias', 'keyPassword'):
    if not values.get(key):
        raise SystemExit(f'key.properties is missing {key}')
store = Path(values['storeFile']).expanduser()
if not store.is_absolute():
    candidates = (android / store, android / 'app' / store)
    store = next((path for path in candidates if path.is_file()), candidates[0])
if not store.is_file():
    raise SystemExit('key.properties storeFile does not exist')
PY

BACKEND=${AIGC_WIND_CHAT_BACKEND:-"$ROOT/../aigc-wind-chat/backend"}
BACKEND_ENV=${AIGC_WIND_CHAT_ENV_FILE:-"$BACKEND/docker/.env.prod"}
BACKEND_PYTHON=${AIGC_WIND_CHAT_PYTHON:-"$BACKEND/.venv/bin/python"}
PUBLIC_ANDROID_URL=${MOBILE_ANDROID_URL:-https://aigc-oss.huacemedia.com/upload/wind-chat/install/mobile/windchat-buddy-mobile.apk}
PUBLIC_LATEST_URL=${MOBILE_LATEST_URL:-https://aigc-oss.huacemedia.com/upload/wind-chat/install/mobile/latest.json}
PUBLIC_UPDATE_URL=${MOBILE_UPDATE_URL:-${PUBLIC_LATEST_URL%/*}/update.json}
VERSIONED_ANDROID_URL=${MOBILE_VERSIONED_ANDROID_URL:-${PUBLIC_ANDROID_URL%/*}/releases/$VERSION/$BUILD_NUMBER/windchat-buddy-mobile-$VERSION-arm64.apk}

if (( ! BUILD_ONLY )); then
  [[ -f "$BACKEND/app/oss.py" ]] || die "AIGC backend not found: $BACKEND (set AIGC_WIND_CHAT_BACKEND)"
  [[ -f "$BACKEND_ENV" ]] || die "AIGC backend env file not found: $BACKEND_ENV"
  [[ -x "$BACKEND_PYTHON" ]] || die "AIGC backend Python not found: $BACKEND_PYTHON"
  python3 - "$BACKEND_ENV" <<'PY'
from pathlib import Path
import sys
values = {}
for line in Path(sys.argv[1]).read_text(encoding='utf-8').splitlines():
    if '=' not in line or line.lstrip().startswith('#'):
        continue
    key, value = line.split('=', 1)
    values[key.strip()] = value.strip()
required = (
    'HUACE_AIGC_OSS_QINIU_ACCESS_KEY',
    'HUACE_AIGC_OSS_QINIU_SECRET_KEY',
    'HUACE_AIGC_OSS_QINIU_BUCKET',
    'HUACE_AIGC_OSS_QINIU_DOMAIN',
)
missing = [key for key in required if not values.get(key)]
if missing:
    raise SystemExit('AIGC backend OSS env is missing: ' + ', '.join(missing))
if values.get('HUACE_AIGC_OSS_QINIU_ENABLED', '').lower() not in ('1', 'true', 'yes', 'on'):
    raise SystemExit('AIGC backend OSS uploader is disabled')
PY
fi

if (( WITH_COMPANION )); then
  pack=${DSH_COMPANION_PACK:-"$HOME/keys/dsh-go/companion-pack-whale-girl.zip"}
  [[ -f "$pack" ]] || die "companion pack not found: $pack (or omit --with-companion)"
fi

sdk_dir=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
if [[ -z "$sdk_dir" ]]; then
  sdk_dir=$(sed -n 's/^sdk\.dir=//p' "$APP/android/local.properties" 2>/dev/null || true)
fi
APKSIGNER=$(command -v apksigner || find "$sdk_dir/build-tools" -type f -name apksigner 2>/dev/null | sort -V | tail -n 1)
AAPT2=$(command -v aapt2 || find "$sdk_dir/build-tools" -type f -name aapt2 2>/dev/null | sort -V | tail -n 1)
[[ -n "$APKSIGNER" && -x "$APKSIGNER" ]] || die "apksigner not found; install Android build-tools"
[[ -n "$AAPT2" && -x "$AAPT2" ]] || die "aapt2 not found; install Android build-tools"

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
    if (( CHECK_MODE )); then
      printf 'warning: --bump would fail to push: branch is behind %s by %s commit(s).\n' "$upstream" "$behind" >&2
    else
      die "branch is behind $upstream by $behind commit(s); sync it before --bump so the release commit can be pushed."
    fi
  fi
fi

note "Checking locked Flutter dependencies"
if ! (cd "$APP" && "$FLUTTER_BIN" pub get --enforce-lockfile) 2>&1; then
  die "Flutter dependencies do not match app/pubspec.lock. Run 'cd app && flutter pub get', review app/pubspec.lock, then rerun."
fi

note "Checking the Android local runtime bundle"
python3 -I "$ROOT/tooling/check_runtime_bundle.py" arm64
git --no-pager -C "$ROOT" diff --check

if (( CHECK_MODE )); then
  printf '\nAndroid release preflight passed.\n'
  printf 'Version: %s\nBuild: %s\nABI: %s\n' "$VERSION" "$BUILD_NUMBER" "$ABI"
  if (( BUMP )); then printf 'Version bump (dry run): %s -> %s\n' "$OLD_VERSION" "$VERSION"; fi
  printf 'Signing: app/android/key.properties (release key present)\n'
  if (( ! BUILD_ONLY )); then
    printf 'Upload: %s\n' "$PUBLIC_ANDROID_URL"
  fi
  printf 'Flutter: %s\n' "$("$FLUTTER_BIN" --version | head -n 1)"
  exit 0
fi

RELEASE_DIR="$OUTPUT_ROOT/$VERSION-$BUILD_NUMBER"
[[ ! -e "$RELEASE_DIR" ]] || die "release output already exists: $RELEASE_DIR (use a new build number)"
mkdir -p "$RELEASE_DIR"
BUILD_LOG="$RELEASE_DIR/android-build.log"

note "Building signed Android release APK"
package_args=(--android --release --abi "$ABI" --version "$VERSION" --build-number "$BUILD_NUMBER" --output "$RELEASE_DIR/package")
(( WITH_COMPANION )) || package_args+=(--no-companion)
if ! bash "$ROOT/tooling/package-mobile.sh" "${package_args[@]}" 2>&1 | tee "$BUILD_LOG"; then
  die "Android build failed; see $BUILD_LOG"
fi

PACKAGE_DIR="$RELEASE_DIR/package/$VERSION"
APK="$PACKAGE_DIR/android/windchat-buddy-mobile-$VERSION-arm64.apk"
LATEST_JSON="$PACKAGE_DIR/latest.json"
UPDATE_JSON="$PACKAGE_DIR/update.json"
[[ -f "$APK" ]] || die "arm64 APK not found: $APK"
[[ -f "$LATEST_JSON" ]] || die "latest.json not found: $LATEST_JSON"
[[ -f "$UPDATE_JSON" ]] || die "update.json not found: $UPDATE_JSON"

note "Verifying APK signature, version and local runtime"
"$APKSIGNER" verify --verbose --print-certs "$APK" 2>&1 | tee "$RELEASE_DIR/apksigner.txt"
if grep -q 'CN=Android Debug' "$RELEASE_DIR/apksigner.txt"; then
  die "APK is debug-signed; app/android/key.properties must point to the release key"
fi
python3 -I "$ROOT/tooling/check_apk_runtime.py" arm64 "$APK"
BADGING="$("$AAPT2" dump badging "$APK")"
[[ "$BADGING" == *"versionCode='$BUILD_NUMBER'"* ]] || die "APK versionCode does not match $BUILD_NUMBER"
[[ "$BADGING" == *"versionName='$VERSION'"* ]] || die "APK versionName does not match $VERSION"
PACKAGE_NAME="$(printf '%s\n' "$BADGING" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")"
[[ "$PACKAGE_NAME" == 'com.huace.windchatbuddy.mobile' ]] || die "unexpected APK package: ${PACKAGE_NAME:-unknown}"
SIGNER_SHA256="$(sed -n 's/^Signer #1 certificate SHA-256 digest: //p' "$RELEASE_DIR/apksigner.txt" | head -n 1 | tr 'A-F' 'a-f')"
[[ "$SIGNER_SHA256" =~ ^[0-9a-f]{64}$ ]] || die "apksigner did not report one SHA-256 signer certificate"

SHA256="$(shasum -a 256 "$APK" | cut -d' ' -f1)"
SIZE="$(stat -f '%z' "$APK" 2>/dev/null || stat -c '%s' "$APK")"
python3 "$ROOT/tooling/write_mobile_manifests.py" \
  "$APK" "$VERSION" "$BUILD_NUMBER" "$PUBLIC_ANDROID_URL" "$VERSIONED_ANDROID_URL" "$PACKAGE_DIR" \
  --notes "${MOBILE_RELEASE_NOTES:-有风 Buddy Mobile $VERSION}" \
  --page "${MOBILE_PRODUCT_URL:-https://chat.huacemedia.com/product}" \
  --package-name "$PACKAGE_NAME" \
  --signer-sha256 "$SIGNER_SHA256"
COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')"
BRANCH="$(git -C "$ROOT" branch --show-current 2>/dev/null || printf 'unknown')"
DIRTY=false
if [[ -n "$DIRTY_STATUS" ]]; then DIRTY=true; fi
BUILT_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '%s\n' "$DIRTY_STATUS" >"$RELEASE_DIR/git-status.txt"

write_ledger() {
  local upload_state="$1"
  python3 - "$RELEASE_DIR/release.json" "$VERSION" "$BUILD_NUMBER" "$APK" "$SHA256" "$SIZE" \
    "$COMMIT" "$BRANCH" "$DIRTY" "$BUILT_AT" "$upload_state" "$PUBLIC_ANDROID_URL" "$PUBLIC_LATEST_URL" "$PUBLIC_UPDATE_URL" \
    "$BUMP" "$OLD_VERSION" "$BUMP_COMMITTED" "$RELEASE_COMMIT" "$RELEASE_TAG" "$PUSH_STATUS" <<'PY'
import json, pathlib, sys
out, version, build, apk, sha, size, commit, branch, dirty, built_at, upload, public_url, latest_url, update_url, bump, old_version, bump_committed, release_commit, release_tag, push_status = sys.argv[1:]
data = {
    'schema': 1,
    'platform': 'Android',
    'distribution': 'public APK',
    'marketing_version': version,
    'build_number': build,
    'apk': apk,
    'sha256': sha,
    'bytes': int(size),
    'git_commit': commit,
    'git_branch': branch,
    'git_dirty': dirty == 'true',
    'built_at': built_at,
    'public_apk_url': public_url,
    'public_latest_url': latest_url,
    'public_update_url': update_url,
    'upload_status': upload,
    'version_bump': {
        'enabled': bump == '1',
        'old_version': old_version or None,
        'new_version': version,
        'committed': bump_committed == '1',
        'commit': release_commit or None,
        'tag': release_tag or None,
        'push': push_status,
    },
}
pathlib.Path(out).write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
PY
}

commit_release_version() {
  local success_state="$1"
  local branch upstream remote merge tag
  (( BUMP )) || return 0

  branch="$(git -C "$ROOT" branch --show-current)"
  upstream="$(git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  [[ -n "$branch" && -n "$upstream" ]] || die "--bump requires a checked-out branch with an upstream."
  remote="${upstream%%/*}"
  merge="$(git -C "$ROOT" config --get "branch.$branch.merge")"
  [[ -n "$remote" && -n "$merge" ]] || die "cannot resolve the upstream branch for $branch."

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
    write_ledger "${success_state}-tag-exists"
    die "release tag $tag already exists; refusing to move or overwrite it"
  fi
  note "Tagging release $tag"
  if ! git -C "$ROOT" tag -a "$tag" -m "Mobile release $VERSION+$BUILD_NUMBER"; then
    write_ledger "${success_state}-tag-failed"
    die "build succeeded and the version commit is local, but creating tag $tag failed"
  fi
  RELEASE_TAG="$tag"

  note "Atomically pushing release commit and tag to $remote/$branch"
  if ! git -C "$ROOT" push --atomic "$remote" "HEAD:$merge" "refs/tags/$tag"; then
    PUSH_STATUS="failed"
    write_ledger "${success_state}-push-failed"
    die "build succeeded; commit and tag are local, but the atomic push failed"
  fi
  PUSH_STATUS="pushed"
}

write_ledger "built-not-uploaded"

if (( BUILD_ONLY )); then
  commit_release_version "built"
  note "Android build complete (upload intentionally skipped)"
  printf 'APK: %s\nSHA-256: %s\nLedger: %s\n' "$APK" "$SHA256" "$RELEASE_DIR/release.json"
  if (( BUMP )); then printf 'Release commit: %s\nRelease tag: %s (pushed)\n' "$RELEASE_COMMIT" "$RELEASE_TAG"; fi
  exit 0
fi

note "Uploading APK and manifest"
UPLOAD_LOG="$RELEASE_DIR/upload.log"
upload() {
  local file=$1 key=$2 label=$3 url
  url=$("$BACKEND_PYTHON" "$ROOT/tooling/upload_mobile_oss.py" --backend "$BACKEND" --env-file "$BACKEND_ENV" "$file" "$key")
  printf '%s\t%s\t%s\n' "$label" "$key" "$url" | tee -a "$UPLOAD_LOG"
}

upload "$APK" "upload/wind-chat/install/mobile/windchat-buddy-mobile.apk" public-apk
upload "$APK" "upload/wind-chat/install/mobile/releases/$VERSION/$BUILD_NUMBER/windchat-buddy-mobile-$VERSION-arm64.apk" versioned-apk
upload "$LATEST_JSON" "upload/wind-chat/install/mobile/latest.json" latest-json
upload "$LATEST_JSON" "upload/wind-chat/install/mobile/releases/$VERSION/$BUILD_NUMBER/latest.json" versioned-latest-json
upload "$UPDATE_JSON" "upload/wind-chat/install/mobile/releases/$VERSION/$BUILD_NUMBER/update.json" versioned-update-json
upload "$UPDATE_JSON" "upload/wind-chat/install/mobile/update.json" update-json
if [[ -f "$PACKAGE_DIR/download-qr.png" ]]; then
  upload "$PACKAGE_DIR/download-qr.png" "upload/wind-chat/install/mobile/download-qr.png" download-qr
fi

note "Verifying public URLs"
APK_HTTP="$(curl -fsSL -o /dev/null -w '%{http_code}' "$PUBLIC_ANDROID_URL")"
LATEST_HTTP="$(curl -fsSL -o /dev/null -w '%{http_code}' "$PUBLIC_LATEST_URL")"
UPDATE_HTTP="$(curl -fsSL -o /dev/null -w '%{http_code}' "$PUBLIC_UPDATE_URL")"
[[ "$APK_HTTP" == 200 ]] || die "public APK URL returned HTTP $APK_HTTP: $PUBLIC_ANDROID_URL"
[[ "$LATEST_HTTP" == 200 ]] || die "public latest.json URL returned HTTP $LATEST_HTTP: $PUBLIC_LATEST_URL"
[[ "$UPDATE_HTTP" == 200 ]] || die "public update.json URL returned HTTP $UPDATE_HTTP: $PUBLIC_UPDATE_URL"
curl -fsSL "$PUBLIC_UPDATE_URL" -o "$RELEASE_DIR/public-update.json"
python3 - "$RELEASE_DIR/public-update.json" "$VERSION" "$BUILD_NUMBER" "$SHA256" "$PACKAGE_NAME" "$SIGNER_SHA256" <<'PY'
import json, pathlib, sys
path, version, build, sha, package, signer = sys.argv[1:]
manifest = json.loads(pathlib.Path(path).read_text(encoding='utf-8'))
asset = manifest['assets']['arm64']
assert manifest['version'] == f'{version}+{build}'
assert asset['sha256'] == sha
assert asset['packageName'] == package
assert asset['signerSha256'] == signer
PY

commit_release_version "uploaded"
write_ledger "uploaded"

printf '\nAndroid APK published.\n'
printf 'Version: %s\nBuild: %s\nAPK: %s\n' "$VERSION" "$BUILD_NUMBER" "$PUBLIC_ANDROID_URL"
if (( BUMP )); then printf 'Version bump: %s -> %s (%s, pushed)\nRelease tag: %s (pushed)\n' "$OLD_VERSION" "$VERSION" "$RELEASE_COMMIT" "$RELEASE_TAG"; fi
printf 'Manifest: %s\nUpdate feed: %s\nSHA-256: %s\nLedger: %s\n' \
  "$PUBLIC_LATEST_URL" "$PUBLIC_UPDATE_URL" "$SHA256" "$RELEASE_DIR/release.json"
