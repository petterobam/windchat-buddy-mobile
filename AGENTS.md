# windchat-buddy-mobile repository rules

This repository owns the 有风 Buddy iOS/Android mobile application.

## Scope

- Mobile product UI, routing, state, protocol client, native modules, offline cache, notifications, meeting audio and app release configuration belong here.
- Desktop Host plugin, device pairing transport on the desktop side, Desktop settings, push-event production and Desktop integration tests belong in `windchat-buddy`.
- Do not copy Desktop Electron code or DSH kernel code into this repository.

## Platforms

- iOS and Android are first-class targets.
- Do not treat a web/PWA-only implementation as equivalent to a native iOS or Android implementation.
- New features must state their iOS and Android support and test status.
- Keep shared Dart protocol/state packages platform-neutral; put native behavior behind typed adapters.

## Required baseline

- Flutter 3.50.1 for the mobile application
- Dart `^3.13.4`
- JDK 21 and Android SDK/NDK for Android
- Xcode and CocoaPods/Swift Package Manager for iOS
- Node.js `^24.22.3 || >=26.13.1` and Yarn `4.18.0` only for upstream tooling

## Security

- Never commit API keys, signing credentials, provisioning profiles, keystores, push credentials or device private keys.
- Device credentials belong in iOS Keychain / Android Keystore-backed storage.
- Do not bypass TLS certificate validation. Private CA/local network trust must be explicit and reviewed.
- DSH launch tokens and browser Cookies are not long-lived mobile credentials.
- Owner-device and share-viewer permissions must remain separate.

## Verification

Before merging:

- `flutter analyze --no-fatal-infos`
- targeted Flutter/Dart unit tests
- Android debug build
- iOS Simulator build
- protocol/security tests for changed auth, transport or approval paths
- `git diff --check`

Do not run release signing, notarization, TestFlight upload or store publishing without a new explicit user instruction for that release.
