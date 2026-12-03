# Build check of the SwiftPM migration actions

This page records the builds that verify the SwiftPM migration actions exercised by the three fixtures below.
Each fixture app starts with CocoaPods, gets hand edits in its `Podfile`, and is migrated by following the tool's report and Flutter's guide to removing CocoaPods.
The fixture builds ran on 2026-11-29.

## Environment

| Item       | Version                                          |
| ---------- | ------------------------------------------------ |
| Flutter    | 3.50.1 (stable), Dart 3.14.0                     |
| Xcode      | 26.6 (17F113)                                    |
| CocoaPods  | 1.17.0                                           |
| Tool rules | verified against Flutter 3.50.0 sources          |
| Plugin     | `shared_preferences` 2.5.6 (has `Package.swift`) |

## How a fixture starts with CocoaPods

Flutter 3.50 creates projects with Swift Package Manager already integrated: the `Runner.xcscheme` has the "Run Prepare Flutter Framework Script" pre-action and `project.pbxproj` references `FlutterGeneratedPluginSwiftPackage`.
An app made before Swift Package Manager was the default has neither, so the fixtures are created the same way:

1. `FLUTTER_SWIFT_PACKAGE_MANAGER=false flutter create --platforms ios,macos ...` (the environment override, not the global `flutter config`). The new scheme has no `xcode_backend.sh` and the project has no `FlutterGeneratedPluginSwiftPackage`.
2. `enable-swift-package-manager: false` under `flutter: config:` in the fixture's `pubspec.yaml`.
3. `flutter pub add shared_preferences`, so that a `Podfile` is needed.
4. `flutter build ios --config-only` and `flutter build macos --config-only`, which write the `Podfile` and run `pod install`.
5. The hand edits of the fixture, then `pod install` again through the same commands.

## Fixture A: flavors (iOS and macOS)

Setup: three flavors (`development`, `staging`, `production`) as Very Good CLI apps have them: build configurations `Debug-<flavor>`, `Profile-<flavor>`, `Release-<flavor>` copied from the base ones at project and target level, and one shared scheme per flavor.
Hand edits in both `Podfile` files: the nine flavor configurations in `project 'Runner', {...}`, `use_modular_headers!`, and a `platform` line above the Runner target (iOS `16.0` against `15.0`, macOS `13.0` against `12.0`); in the iOS `Podfile`, a `post_install` loop that raises pod deployment targets to `16.0`.

Report before the migration: 10 affected, 2 needs check, 3 not affected.

- affected: `platform` (iOS, macOS); every scheme without the pre-action (`Runner` and three flavors, on each platform).
- needs check: plugins must support Swift Package Manager (iOS, macOS).
- not affected: flavor configuration map (iOS, macOS), pod deployment target floor (iOS).
- `use_modular_headers!` gave no finding: the closest template (Flutter 3.10 to 3.27) has that line, so it is a template line. It goes away with the `Podfile` either way.

Steps, in report order:

1. Turn Swift Package Manager on (remove the `pubspec.yaml` setting).
2. Set Minimum Deployments of the Runner target to `16.0` (iOS) and `13.0` (macOS) in all 12 build configurations.
3. `flutter build <platform> --config-only` without a flavor and with each flavor: 8 runs, all exit 0.

Report after these steps: 0 affected, 2 needs check, 7 not affected; every scheme has the pre-action.
The remaining check: the only iOS and macOS plugin, `shared_preferences_foundation` 2.6.2, has `darwin/shared_preferences_foundation/Package.swift`.

Then CocoaPods was removed as Flutter's guide says: `pod deintegrate`, and `Podfile`, `Podfile.lock`, `Pods/`, `.symlinks/` deleted.
Report: 4 affected, all `#include? "Pods/Target Support Files/..."` on line 1 of `ios/Flutter/Debug.xcconfig`, `ios/Flutter/Release.xcconfig`, `macos/Flutter/Flutter-Debug.xcconfig` and `macos/Flutter/Flutter-Release.xcconfig`.
After removing those lines: 0 affected, 0 needs check.

Builds after `flutter clean` and `flutter pub get`, one at a time:

| Platform | Flavor      | `--config-only` | `xcodebuild build` (Debug-flavor) | Seconds |
| -------- | ----------- | --------------- | --------------------------------- | ------- |
| iOS      | development | exit 0          | BUILD SUCCEEDED                   | 34      |
| iOS      | staging     | exit 0          | BUILD SUCCEEDED                   | 24      |
| iOS      | production  | exit 0          | BUILD SUCCEEDED                   | 24      |
| macOS    | development | exit 0          | BUILD SUCCEEDED                   | 28      |
| macOS    | staging     | exit 0          | BUILD SUCCEEDED                   | 18      |
| macOS    | production  | exit 0          | BUILD SUCCEEDED                   | 18      |

iOS builds used `-destination 'generic/platform=iOS Simulator'` and `CODE_SIGNING_ALLOWED=NO`.
The build log lists `FlutterGeneratedPluginSwiftPackage` under "Resolved source packages", runs the "Run Prepare Flutter Framework Script" pre-action, and compiles `shared_preferences_foundation`.

Control: in a copy of the migrated app, the pre-action was removed from `staging.xcscheme`, and `xcodebuild` was run with that scheme without a Flutter command first.
It failed with `unable to resolve module dependency: 'Flutter'` in `SharedPreferencesPlugin.swift`.
The tool reported that scheme as affected; after its action, `flutter build ios --config-only --flavor staging`, the scheme had the pre-action and the same `xcodebuild` succeeded.

## Fixture B: app extension with a pod (iOS)

Setup: a notification service extension target `ImageNotification` embedded in Runner, whose code imports Alamofire.
Hand edit: `target 'ImageNotification' do`, `use_frameworks!`, `pod 'Alamofire', '~> 5.10'`, `end`.
Xcode needs "Embed Foundation Extensions" above "Run Script" in the Runner build phases, as Flutter's app extension guide says; without it the build stops with "Cycle inside Runner".
Before the migration the Runner scheme built with CocoaPods.

Report: 1 affected (pods that only CocoaPods gives to `ImageNotification`: Alamofire), 1 needs check (plugins).
Steps: add the Swift package `https://github.com/Alamofire/Alamofire.git` (product `Alamofire`) to the `ImageNotification` target, turn Swift Package Manager on, run `flutter build ios --config-only`, remove CocoaPods, and remove the two `Pods/` includes that the report then listed.
Report after the steps: 0 affected, 0 needs check.

| Build                                 | Result                                                               |
| ------------------------------------- | -------------------------------------------------------------------- |
| Runner scheme, Debug, after the steps | BUILD SUCCEEDED (Alamofire 5.12.2 resolved by Swift Package Manager) |
| Control: same, without the package    | BUILD FAILED: `unable to resolve module dependency: 'Alamofire'`     |

## Fixture C: a pod in the Runner target (iOS)

Setup: `AppDelegate.swift` imports Alamofire and calls it; hand edit `pod 'Alamofire', '~> 5.10'` inside `target 'Runner' do`.
Before the migration the Runner scheme built with CocoaPods.

Report: 1 affected (pods that only CocoaPods gives to `Runner`: Alamofire), 1 needs check (plugins).
Steps: add the Swift package `https://github.com/Alamofire/Alamofire.git` (product `Alamofire`) to the `Runner` target, turn Swift Package Manager on, run `flutter build ios --config-only`, remove CocoaPods, and remove the two `Pods/` includes that the report then listed.
Report after the steps: 0 affected, 0 needs check.

| Build                                 | Result                                                               |
| ------------------------------------- | -------------------------------------------------------------------- |
| Runner scheme, Debug, after the steps | BUILD SUCCEEDED (Alamofire 5.12.2 resolved by Swift Package Manager) |
| Control: same, without the package    | BUILD FAILED: `unable to resolve module dependency: 'Alamofire'`     |

## What this check does not cover

- Rules with `needs check` and no action (preprocessor macros, `xcodeproj` scripts, unknown hand edits): there is no action to build.
- Which Swift package provides a pod: the developer picks it from the pod's documentation; the fixture used Alamofire, which ships both.
- Other generators' templates, other Flutter and Xcode versions, real devices, and archive or release builds.
- Plugin Swift Package Manager support beyond one plugin.
- The later rules for `permission_handler_apple`, `geolocator_apple`, `firebase_analytics`, and `appsflyer_sdk`.
  These rules were checked against the plugin sources for the versions they cover.
