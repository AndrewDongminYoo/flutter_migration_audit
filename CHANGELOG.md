# Changelog

## 0.1.2

- CLI: adds ANSI color output for text reports (`--[no-]color`), enabled automatically on terminals unless `NO_COLOR` is set. `--json` output and non-TTY streams stay plain.
- Docs: publishes a bilingual usage guide and interactive `edge-to-edge` command builder on GitHub Pages, linked from both READMEs.

## 0.1.1

- `edge-to-edge`: reads Android inputs from the app module and Dart code from `lib/` when present, ignoring nested example apps, tests, and build output.
- `edge-to-edge`: ignores commented Gradle declarations and asks you to check the build variant when its `targetSdk` is uncertain.
- `edge-to-edge`: reads styles from any XML file in `res/values*` and asks you to verify layout when isolated `SafeArea` or `SystemUiMode.edgeToEdge` clues cannot establish screen coverage.
- `spm`: reports the `$AppsFlyerStrictMode` and `$AppsFlyerPurchaseConnector` globals for verified AppsFlyer releases that require CocoaPods for those features.
- `spm`: reports the `$FirebaseAnalyticsWithoutAdIdSupport` global of firebase_analytics with the environment variable that `firebase_analytics` 12.4.3 to 13.1.0 from pub.dev reads instead under Swift Package Manager.
- `spm`: reports the `BYPASS_PERMISSION_LOCATION_ALWAYS` macro of geolocator with the environment variable that `geolocator_apple` 2.3.15 to 2.4.4 from pub.dev reads instead under Swift Package Manager.
- `spm`: reports how `permission_handler_apple` 9.6.2 to 9.6.5 reads the app's `Info.plist` keys under Swift Package Manager and scopes cache cleanup to the current project.
- `spm`: reports `needs check` when the input includes a Podfile without its Xcode project.

## 0.1.0

- First release.
- `spm`: audits the iOS and macOS `Podfile` hand edits for the move from CocoaPods to Swift Package Manager, with Podfile templates up to Flutter 3.50.1.
- `edge-to-edge`: audits what a Flutter upgrade changes for Android system bars and edge-to-edge, for Flutter 3.24.x → 3.27.x, 3.32.x → 3.35.x, and 3.32.x → 3.50.x.
