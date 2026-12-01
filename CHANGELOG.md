# Changelog

## Unreleased

- `spm`: reports the `$FirebaseAnalyticsWithoutAdIdSupport` global of firebase_analytics with the environment variable that `firebase_analytics` 12.4.3 to 13.1.0 from pub.dev reads instead under Swift Package Manager.
- `spm`: reports the `BYPASS_PERMISSION_LOCATION_ALWAYS` macro of geolocator with the environment variable that `geolocator_apple` 2.3.15 to 2.4.4 from pub.dev reads instead under Swift Package Manager.
- `spm`: reports the `PERMISSION_*` macros of permission_handler with what `permission_handler_apple` 9.6.2 to 9.6.5 from pub.dev does with them under Swift Package Manager, from the app's `Info.plist` keys.

## 0.1.0

- First release.
- `spm`: audits the iOS and macOS `Podfile` hand edits for the move from CocoaPods to Swift Package Manager, with Podfile templates up to Flutter 3.50.1.
- `edge-to-edge`: audits what a Flutter upgrade changes for Android system bars and edge-to-edge, for Flutter 3.24.x → 3.27.x, 3.32.x → 3.35.x, and 3.32.x → 3.50.x.
