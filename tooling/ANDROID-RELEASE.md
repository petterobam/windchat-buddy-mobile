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

## Output

Each run writes to `dist/android/<version>-<build>/`:

- the signed APK
- `latest.json`, QR image and checksums from `package-mobile.sh`
- `apksigner.txt`
- `release.json` with version, build, SHA-256, Git state and public URLs
- build and upload logs

The script validates the release key, APK signature, versionCode/versionName,
local DSH runtime payload, and both public URLs before reporting success.
