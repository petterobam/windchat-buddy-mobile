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

## Remote connection stability is a release-blocking invariant

- The canonical incident record and mandatory regression matrix are in [docs/mobile-remote-connection-stability/07-critical-lessons.md](docs/mobile-remote-connection-stability/07-critical-lessons.md). Read it before changing remote transport, Relay, reconnect, pairing transport, in-band upgrade, host compatibility, diagnostics, or TestFlight versioning.
- Relay is the control baseline. A failed LAN/P2P/TURN probe or upgrade must never tear down a usable Relay link.
- Gateway/Server code forwards opaque Relay ciphertext and must tolerate bounded counter reordering. It must not treat `counter < highest` as an immediate fatal error. Exact duplicate ciphertext may be ignored; same-counter different ciphertext, wrong target/connection, and out-of-window jumps must still fail closed.
- Mobile and the Desktop Host plugin own the final Noise ordering decision. Keep bounded reorder buffers, gap timeouts, duplicate/out-of-order rejection, and secure-channel fail-closed behavior.
- Every remote-transport change must add or run the early-frame, duplicate, late-frame, counter-reuse, out-of-window, Relay-fallback, and cross-WiFi real-device checks listed in the canonical document. A LAN-only or Relay-only happy-path test is not sufficient.
- Never reintroduce a TestFlight build that omits `DSH_APP_VERSION`; server version logs and the diagnostics bundle must agree with the installed build.

## Local DSH mode is a blocking product invariant

- 「本机」 is a first-class, release-blocking mode on iOS and Android. It must stay visible and usable in every debug, Simulator, device, TestFlight and release build. A remote-only package is never an acceptable fallback.
- Never silently build an iOS app without the local runtime. Use `tooling/ios/build.sh`; it prepares `app/ios/Engine/` before invoking Flutter. A direct Flutter/Xcode build must first run `tooling/ios/prepare-engine.sh`, and `tooling/ios/embed-engine.sh` must fail closed when that input is missing.
- Do not introduce an opt-out, catch, environment flag or configuration that converts a missing local runtime into a successful remote-only build. Debugging convenience never outranks the local-mode invariant.
- Changes touching the runtime, onboarding, host selection, routing, shell, profile composition, native bootstrap, dependencies, iOS project settings, runtime payloads, packaging or release scripts must run all of these gates before being reported complete:
  1. `python3 -B tooling/ios/test-channel-contract.py -v`
  2. `python3 -B tooling/ios/test-guest-embedding.py -v`
  3. `python3 -B tooling/ios/test-local-mode-contract.py -v`
  4. `tooling/ios/build.sh --simulator --debug`
  5. `(cd app && flutter test integration_test/ios_local_ui_check.dart -d <booted-ios-simulator>)`
  6. `python3 -B tooling/ios/verify-engine-payload.py app/build/ios/iphonesimulator/Runner.app`
- The UI gate must prove that the first-run 「本机」 option is present and the embedded DSH reaches `running`; a compile-only build, a remote-host test or a mocked runtime is not local-mode evidence.
- For Android local-mode changes, verify a release APK with the bundled runtime. A debug APK without runtime assets is not evidence and must not be used to declare local mode working.
- If any local-mode gate fails or cannot run, do not claim completion. Record the exact failed/skipped gate as the blocker for the owning task.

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

- The supported one-command TestFlight build/upload path is `tooling/release-testflight.sh`. It must verify the local DSH payload, upload with `altool`, wait only until the exact build is `VALID`, attach the configured internal beta group, verify the association, then exit.
