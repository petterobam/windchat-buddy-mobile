# One-command Android APK release

`tooling/release-android.sh` builds a signed arm64 release APK and publishes the
APK, versioned copy and latest manifest to the AIGC OSS.

The script loads release configuration from the repository-local `.env` file.
That file is ignored by Git; `.env.example` is the checked-in template.

## Required local files

- `app/android/key.properties` with the release keystore configuration
- `AIGC_WIND_CHAT_BACKEND`
- `AIGC_WIND_CHAT_ENV_FILE`
- `AIGC_WIND_CHAT_PYTHON`
- `MOBILE_ANDROID_URL`
- `MOBILE_LATEST_URL`

The current local `.env` already points at the AIGC backend and its production
OSS environment.

## Run

```sh
./tooling/release-android.sh --check
./tooling/release-android.sh
```

The default publishes an arm64 APK without the separately licensed whale-girl
companion pack. To include it:

```sh
export DSH_COMPANION_PACK="$HOME/keys/dsh-go/companion-pack-whale-girl.zip"
./tooling/release-android.sh --with-companion
```

Explicit version and build number:

```sh
./tooling/release-android.sh --version 0.1.4 --build-number 2030493000
```

Use `--build-only` to stop after local APK verification.

## Automatic patch version + commit + push

Use `--bump` instead of passing `--version`:

```sh
./tooling/release-android.sh --bump
```

It increments the patch version in `app/pubspec.yaml` (`0.1.4` → `0.1.5`),
uses a new timestamp build number, and after the build/upload/public-URL checks
succeed, commits only `app/pubspec.yaml` and runs `git push`.

Preview without changing files:

```sh
./tooling/release-android.sh --bump --check
```

If a build or upload fails before commit, the original `pubspec.yaml` is
restored. If the commit succeeds but push is rejected, the commit stays local
and the script exits with an explicit error; history is never rewritten.

## Output

Each run writes to `dist/android/<version>-<build>/`:

- the signed APK
- `latest.json`, QR image and checksums from `package-mobile.sh`
- `apksigner.txt`
- `release.json` with version, build, SHA-256, Git state and public URLs
- build and upload logs

The script validates the release key, APK signature, versionCode/versionName,
local DSH runtime payload, and both public URLs before reporting success.

## Build and deploy directly to a phone over Wi-Fi

Use `tooling/android-wireless-deploy.sh` for day-to-day device builds. It
builds an arm64 debug APK by default, reconnects adb over Wi-Fi, installs with
`adb install -r -g` so app data is kept, and launches the app.

```sh
# Already authorized wireless device
./tooling/android-wireless-deploy.sh --serial 192.168.3.129:41601

# USB device: enable tcpip, build, then reconnect to its Wi-Fi IP
./tooling/android-wireless-deploy.sh

# Android 11+ Wireless debugging (pair once, then use the connect endpoint)
./tooling/android-wireless-deploy.sh \
  --pair 192.168.3.129:37123 --pair-code 123456 \
  --host 192.168.3.129:41601

# Build a release APK for direct install without the companion pack
./tooling/android-wireless-deploy.sh --release --no-companion --serial 192.168.3.129:41601
```

The script uses the checked-in pub mirror when `PUB_HOSTED_URL` is unset so the
lockfile stays reproducible. Pairing codes are never printed.
