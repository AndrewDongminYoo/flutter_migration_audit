# flutter_migration_audit

[사용법과 주요 사례](https://andrewdongminyoo.github.io/flutter_migration_audit/ko/)

[English](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/README.md) · 한국어

`flutter_migration_audit`는 Flutter 앱의 네이티브 파일을 읽고, 마이그레이션이나 업그레이드가 무엇을 바꾸는지 알려 주는 명령줄 도구입니다.
파일은 읽기만 하고 앱을 고치지 않습니다.

| 명령           | 점검하는 내용                                                                                    |
| -------------- | ------------------------------------------------------------------------------------------------ |
| `spm`          | 앱을 CocoaPods에서 Swift Package Manager로 옮길 때, iOS·macOS `Podfile`의 손 수정마다 해야 할 일 |
| `edge-to-edge` | Flutter 업그레이드가 Android 시스템 바와 edge-to-edge 동작을 바꾸는지                            |

## 설치

Dart 3.5 이상이 필요합니다. Dart는 Flutter에 함께 들어 있습니다.

```sh
dart pub global activate flutter_migration_audit
```

셸에서 `flutter_migration_audit` 명령을 찾지 못하면 Dart를 통해 실행하세요.

```sh
dart pub global run flutter_migration_audit --help
```

이 저장소를 체크아웃한 코드로 실행하려면, 체크아웃한 위치에서 `dart pub global activate --source path .`를 실행합니다.

## 사용법

```sh
flutter_migration_audit spm --input path/to/app
flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input path/to/app
```

| 옵션             | 뜻                                                                      |
| ---------------- | ----------------------------------------------------------------------- |
| `--input`, `-i`  | Flutter 앱 디렉터리입니다. 기본값은 현재 디렉터리입니다.                |
| `--json`         | 보고를 텍스트 대신 JSON으로 출력합니다.                                 |
| `--[no-]color`   | 텍스트 보고에 터미널 색상을 적용합니다(`NO_COLOR` 미설정 TTY에서 자동). |
| `--from`, `--to` | `edge-to-edge` 전용 필수 옵션으로, 현재 버전과 목표 버전입니다.         |
| `--help`, `-h`   | 도구나 명령의 사용법을 출력합니다.                                      |
| `--version`      | 도구의 버전을 출력합니다.                                               |

보고와 도움말은 영어입니다.

| 종료 코드 | 뜻                                                                        |
| --------- | ------------------------------------------------------------------------- |
| `0`       | 보고를 출력했습니다. 보고에 `affected` 판정이 있어도 종료 코드는 0입니다. |
| `64`      | 인자가 잘못되었거나, `edge-to-edge`가 지원하지 않는 버전 구간입니다.      |
| `66`      | 앱 디렉터리가 없습니다.                                                   |

## CocoaPods에서 Swift Package Manager로 (`spm`)

`flutter_migration_audit`는 Flutter 앱의 iOS·macOS 파일을 읽고, 앱을 CocoaPods에서 Swift Package Manager로 옮길 때 `Podfile`에 손으로 넣은 수정마다 무엇을 해야 하는지 줄 단위로 알려 줍니다.
Flutter 안내서는 `Podfile`에 손으로 넣은 수정을 "must be manually removed"라고만 말합니다. 이 도구는 수정마다 어디로 옮겨야 하는지, 무엇을 해야 하는지, 제대로 되었는지 어떻게 확인하는지를 알려 줍니다.
파일은 읽기만 하고 앱을 고치지 않습니다.

플랫폼 디렉터리와 Xcode 프로젝트가 들어 있는 Flutter 앱의 루트 디렉터리를 지정하세요.
Podfile에 대응하는 Xcode 프로젝트가 없으면 해당 플랫폼의 진단을 건너뛰고 `needs check`로 표시합니다.
요약의 판정 건수를 해석하기 전에 각 플랫폼의 진단 상태를 먼저 확인하세요.

아래의 플러그인별 검사 네 가지는 0.1.1부터 사용할 수 있습니다.

- `ios/Podfile`과 `macos/Podfile`에서 어떤 Flutter Podfile 템플릿에도 없는 줄. Flutter는 업그레이드할 때 기존 `Podfile`을 다시 만들지 않으므로, 이 도구는 첫 릴리스 태그(`v0.1.0`)부터 Flutter 3.50.1까지의 서로 다른 템플릿을 모두 싣고 앱의 `Podfile`을 가장 가까운 템플릿과 비교합니다.
- 앱 target의 Minimum Deployments와 비교한 `platform :ios` / `platform :osx`, flavor 빌드 구성 매핑, `use_modular_headers!`, pod 배포 대상 하한, 전처리기 매크로, `xcodeproj` 스크립트, 그리고 앱 확장 target이 CocoaPods로만 받는 pod.
- "Run Prepare Flutter Framework Script" 사전 작업이 없는 flavor 스킴. Flutter는 이 사전 작업을 실행하는 빌드의 스킴에만 추가하므로, Swift Package Manager를 켠 채로 한 번도 빌드하지 않은 flavor에는 이 사전 작업이 없습니다.
- CocoaPods를 지운 뒤에도 `Flutter/*.xcconfig`에 남아 `Pods/`를 가리키는 `#include` 줄.
- [`permission_handler`](https://pub.dev/packages/permission_handler)가 `ios/Podfile`에 넣게 하는 `PERMISSION_*` 매크로. Swift Package Manager에서는 이 플러그인의 `Package.swift`가 앱의 `Info.plist`에 있는 사용 목적 설명 키로 매크로를 대신 정합니다. pub.dev에서 받은 `permission_handler_apple` 9.6.2부터 9.6.5까지는, 도구가 `Package.swift`와 같은 방식으로 `Info.plist`를 찾고 매크로마다 권한이 `Podfile`에서 정한 대로 유지되는지, 아니라면 무엇을 바꿔야 하는지 알려 줍니다.
- [`geolocator`](https://pub.dev/packages/geolocator)가 `ios/Podfile`에 넣게 하는 `BYPASS_PERMISSION_LOCATION_ALWAYS` 매크로. Swift Package Manager에서는 이 플러그인의 `Package.swift`가 같은 이름의 환경 변수로 매크로를 대신 정합니다. pub.dev에서 받은 `geolocator_apple` 2.3.15부터 2.4.4까지는, 빌드할 때마다 그 환경 변수를 설정하라고 알려 줍니다.
- [`firebase_analytics`](https://pub.dev/packages/firebase_analytics)를 광고 식별자 없이 빌드하게 하는 `$FirebaseAnalyticsWithoutAdIdSupport` 전역 변수. Swift Package Manager에서는 이 플러그인의 `Package.swift`가 환경 변수 `FIREBASE_ANALYTICS_WITHOUT_ADID`로 이 선택을 대신 정합니다. pub.dev에서 받은 `firebase_analytics` 12.4.3부터 13.1.0까지는, 빌드할 때마다 그 환경 변수를 설정하라고 알려 줍니다.
- `ios/Podfile`의 `$AppsFlyerStrictMode`와 `$AppsFlyerPurchaseConnector` 전역 변수. pub.dev에서 받은 [`appsflyer_sdk`](https://pub.dev/packages/appsflyer_sdk)의 7.0.2+2와 7.0.4에서 Strict 모드가, 6.18.1, 7.0.2, 7.0.2+1, 7.0.2+2, 7.0.4에서 Purchase Connector가 Swift Package Manager로 전환하면 빠진다고 알려 줍니다. 이 버전에서 활성화한 기능을 유지하려면 앱 전체에 CocoaPods를 사용합니다. 6.18.0까지의 안정 버전에는 iOS `Package.swift`가 없어 Flutter가 이 플러그인을 계속 CocoaPods로 빌드합니다.

결과마다 판정(`affected`, `needs check`, `not affected`)과 입력 파일의 위치를 표시합니다.
확인한 근거가 있으면 할 일, 확인 방법, 인용문을 표시하며, 특정 커밋을 가리킬 수 있는 출처에는 해당 링크를 붙입니다.
할 일을 뒷받침하는 출처가 없으면 판정은 `needs check`이고, 대신 무엇을 알아봐야 하는지 알려 줍니다.
플러그인마다 Swift Package Manager를 지원하는지는 확인하지 않습니다. 이것은 [`flutter_spm_doctor`](https://pub.dev/packages/flutter_spm_doctor)가 확인합니다.

```sh
flutter_migration_audit spm --input path/to/app
flutter_migration_audit spm --input path/to/app --json
```

Flutter 연동 규칙은 Flutter 3.50.0의 소스를 기준으로 확인했고, 플러그인 규칙은 위에 나열한 버전의 소스를 확인했습니다.
실제 빌드로 확인한 마이그레이션 절차는 [SwiftPM 빌드 검증 기록](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/spm-check.md)(영어)에 있습니다.

## Android 시스템 바와 edge-to-edge (`edge-to-edge`)

`edge-to-edge` 명령은 Flutter 업그레이드가 내 앱의 Android 시스템 바와 edge-to-edge 동작을 바꾸는지 판단합니다. 현재·목표 Flutter 버전과 앱 디렉터리를 받아, 항목마다 다음 세 가지를 붙여 판단합니다.

- 앱에서 찾은 단서 (파일과 줄 번호)
- 목표 버전 시점의 공식 문서 근거 (인용문, 문서 판본, 커밋에 고정한 링크)
- 기기에서 직접 해 볼 테스트

판정은 `affected`(영향 있음), `not affected`(영향 없음), `needs check`(추가 확인 필요) 중 하나입니다. 입력이 부족하거나 목표 버전 문서에서 근거를 찾지 못하면 `needs check`로 멈추고 무엇을 확인해야 하는지 알려 줍니다. 앱 파일은 읽기만 하고 고치지 않습니다.

```sh
flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input path/to/app
flutter_migration_audit edge-to-edge --from 3.32.5 --to 3.50.1 --input path/to/app --json
```

### 범위

- 업그레이드 구간: Flutter 3.24.x → 3.27.x(`targetSdk` 기본값 34 → 35, Android 15), 그리고 3.32.x → 3.35.x 또는 3.32.x → 3.50.x(35 → 36, Android 16). `--from`과 `--to`는 정확히 이 minor 릴리스여야 합니다. 3.24 → 3.29, 3.32 → 3.38 같은 다른 버전과, 두 번의 `targetSdk` 변화에 걸친 업그레이드(예: 3.24 → 3.35)는 받지 않습니다.
- 주제: Android 시스템 바와 edge-to-edge (`targetSdk`, opt-out 스타일, `SystemUiMode`, `SafeArea`·`AppBar`, 시스템 바 색상)
- `--input`에는 Flutter 앱의 루트나 검사할 파일 일부를 담은 디렉터리를 지정하세요.
  앱 모듈의 `build.gradle(.kts)`, 소스 세트의 manifest, `res/values*` 아래 모든 XML 파일의 스타일을 읽습니다.
  `lib/`가 있으면 그 안의 Dart 코드를 읽고 테스트, 예제, 빌드 디렉터리는 건너뜁니다.
  파일 일부만 검사할 때는 Gradle 스크립트, manifest, Dart 파일을 지정한 디렉터리의 루트에 두고, 한정자가 있는 스타일은 `res/values*`에 두세요.
  필요한 입력이 빠졌거나 빌드 변형에 따라 `targetSdk`가 달라질 수 있으면 `needs check`로 표시할 수 있습니다.
- `SafeArea` 위젯이나 `SystemUiMode.edgeToEdge` 호출을 찾으면 관련 위치를 표시합니다.
  적용 범위를 판단할 수 없으면 보고서에서 화면별 확인을 안내합니다.
- 판단하는 테마: `AndroidManifest.xml`에서 FlutterActivity의 `NormalTheme` meta-data가 가리키는 스타일을 판단합니다. meta-data가 없으면 activity의 `android:theme`(없으면 application의 테마)를 판단합니다. 실행 화면 테마(`LaunchTheme`)의 opt-out 여부가 이 스타일과 다르면(다크 모드 같은 다른 기기 설정에서만 다른 경우 포함) `needs check`로 따로 알립니다. 3.32 → 3.35와 3.32 → 3.50 구간에서는 업그레이드 후 두 스타일의 opt-out이 모두 무시되므로, 실행 화면 테마에만 opt-out이 있어 실행 화면이 바뀌는 경우만 알립니다. manifest가 있는데 테마를 찾지 못하면 opt-out 항목을 `needs check`로 판단하고, manifest가 없으면 템플릿 기본값인 `NormalTheme`을 판단합니다. manifest가 여러 개이면 기본 소스 세트인 `src/main`의 manifest로 판단합니다(`src/main`이 없으면 먼저 읽은 manifest). 빌드 유형별 manifest(예: `src/debug`)가 다른 테마나 병합 지시(`tools:node` 등)를 담고 있으면 리포트에 메모로 알립니다. opt-out은 `src/main`(소스 세트가 없는 경로 포함)의 스타일로 판단하고, 빌드 유형별 소스 세트의 스타일이 같은 이름의 main 스타일과 opt-out 항목이나 부모 스타일이 다르면 메모로 알립니다. NormalTheme meta-data가 있는 activity가 여럿이면 실행(LAUNCHER) activity를 판단하고, 실행 activity를 정할 수 없으면 opt-out 항목을 `needs check`로 판단합니다.
- 제외: GitHub 연동, 코드 자동 수정, 위 구간 밖의 업그레이드

### 목표 버전 문서의 근거

근거는 모두 정해 둔 판본의 Flutter 문서에서 인용한 문장입니다. 목표 버전 시점의 문서 사이트 스냅샷(`flutter/website` 커밋)이거나, 목표 버전 릴리스 태그의 API 문서입니다. 생성기 `tool/extract_evidence.dart`가 이 커밋과 태그의 문서에서 인용문을 추출하고, 인용문은 `lib/src/data/edge_to_edge_evidence.g.dart`로 패키지에 들어 있습니다. [`data/manifest/`](https://github.com/AndrewDongminYoo/flutter_migration_audit/tree/main/data/manifest)는 생성기가 읽는 커밋, 릴리스 태그, 문서 목록을 기록하며, 이 인용문의 출처 기록입니다. 실행할 때는 네트워크가 필요 없습니다.

판본끼리는 비슷해 보여도 같은 말을 하지 않습니다. 고정해 둔 판본에는 edge-to-edge 마이그레이션 문서의 판본이 다섯 가지 있습니다. 3.27 출시 전 판본, 3.27·3.32·3.35 시점 판본, 그리고 Android 16 크래시 회피 안내까지 추가된 현재 판본입니다. 판본 사이의 차이는 몇 문장에 불과하지만, 3.27 판본이 아닌 판본을 근거로 쓰면 답이 달라집니다. 3.27 판본은 opt-out이 "Android SDK 15+를 실행하는 기기"에 적용된다고 썼지만, 3.32 판본부터는 이를 "SDK 15"로 좁혔습니다. Android 16(API 36)을 대상으로 하는 앱은 Android 16 기기에서 opt-out할 수 없기 때문입니다. 그래서 근거마다 필요한 판본을 정해 두고, 다른 판본의 문장은 같은 문장이어도 쓰지 않습니다.

예외는 두 가지입니다. 3.27 판본이 빠뜨린 다크 모드 스타일(`values-night`) 안내와, 3.35 판본 이후인 2026년 2월에 추가된 Android 16 크래시 위험 안내입니다. 이 두 경우에만 이후 판본을 인용하고, 보고에 "corrected after the target release"(목표 버전 이후에 고쳐진 내용)라고 표시합니다. 3.50 판본에는 두 내용이 이미 들어 있으므로, 목표 버전이 3.50이면 이 표시 없이 목표 판본에서 인용합니다.

더 새로운 Flutter 릴리스를 지원하려면 새 근거가 필요하고, 스펙과 고정한 판본이 그 릴리스를 다루게 되면 생성기가 이것을 추출합니다. 그때까지는 위의 구간만 지원합니다.

이 점검의 이전 Python 버전은 태그 [`python-rag-final`](https://github.com/AndrewDongminYoo/flutter_migration_audit/tree/python-rag-final)에 남아 있습니다.

### 실행 결과 예시

`flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input samples/player_default`의 출력입니다.

<!-- fma-example:start -->

```log
flutter_migration_audit 0.1.2: Android system bars and edge-to-edge
Flutter 3.24.5 → 3.27.1
App: samples/player_default
Inputs: android/app/build.gradle, android/app/src/main/AndroidManifest.xml, android/app/src/main/res/values/styles.xml, android/app/src/main/res/values-night/styles.xml, lib/player_screen.dart

Summary: 5 affected, 0 needs check, 0 not affected

[affected] targetSdk change
  targetSdk follows flutter.targetSdkVersion, so it changes from API 34 to API 35 (Android 15).
  App clues:
    android/app/build.gradle:14  targetSdk = flutter.targetSdkVersion
  Doc evidence:
    "Prior to Flutter 3.27, Flutter apps target Android 14 by default and won't opt into edge-to-edge mode automatically, but your app _will_ be impacted when you choose to target Android 15. If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android 15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge."
      Set default of `SystemUiMode` to edge-to-edge › Context · Flutter 3.27 docs (flutter/website d69db60f99)
      Live: https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge
      Pinned: https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md
  Device tests:
    - On a Android 15 (API 35) emulator, open the first screen of the Flutter 3.24 build and of the Flutter 3.27 build, and compare the areas around the status bar and the navigation bar.

[affected] edge-to-edge opt-out
  The style `NormalTheme` and its parents have no opt-out item, so on Android 15 and later devices the app draws edge-to-edge.
  App clues:
    android/app/src/main/AndroidManifest.xml:13  android:resource="@style/NormalTheme"
    android/app/src/main/res/values/styles.xml:6  <style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">
  Doc evidence:
    "If your Flutter app targets Android SDK version 15 or later, your app automatically displays in edge-to-edge mode, as documented on the `SystemUiMode` API page. To maintain non-edge-to-edge app behavior (including an unset `SystemUiMode`), follow the steps in migration guide."
      Set default of `SystemUiMode` to edge-to-edge › Summary · Flutter 3.27 docs (flutter/website d69db60f99)
      Live: https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge
      Pinned: https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md
  Device tests:
    - On a Android 15 (API 35) emulator, check whether the app draws behind the status and navigation bars.

[affected] SystemUiMode: immersiveSticky
  The Flutter docs say that with targetSdk 35 or later, SystemUiMode.immersiveSticky must follow the edge-to-edge migration guide. The device can behave differently from the docs, so check on a device how the screen changes.
  App clues:
    lib/player_screen.dart:16  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  Doc evidence:
    "Available starting at Android SDK 4.4 (API 19). Earlier versions of Android will not be affected by this setting. However, if your app targets Android SDK 15 (API 35) or later (Flutter does this by default), then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode."
      SystemUiMode enum › SystemUiMode.immersiveSticky · Flutter 3.27 docs (flutter/flutter 3.27.0)
      Live: https://api.flutter.dev/flutter/services/SystemUiMode.html
      Pinned: https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart
  Device tests:
    - On a Android 15 (API 35) emulator, open the screen that uses immersiveSticky mode, and check whether the status and navigation bars hide and how far content draws: behind the status bar, the navigation bar, or the display cutout.

[affected] SystemUiMode: manual
  The Flutter docs say that with targetSdk 35 or later, SystemUiMode.manual must follow the edge-to-edge migration guide. The device can behave differently from the docs, so check on a device how the screen changes.
  App clues:
    lib/player_screen.dart:21  SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
  Doc evidence:
    "If your app targets Android SDK 15 (API 35) or later, then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode."
      SystemUiMode enum › SystemUiMode.manual · Flutter 3.27 docs (flutter/flutter 3.27.0)
      Live: https://api.flutter.dev/flutter/services/SystemUiMode.html
      Pinned: https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart
  Device tests:
    - On a Android 15 (API 35) emulator, open the screen that sets manual mode, and check whether the requested system bars show and whether content draws behind the status and navigation bars.

[affected] Layout near the system bars
  The Scaffold body draws without SafeArea or AppBar, so under edge-to-edge the top content goes behind the status bar.
  App clues:
    lib/player_screen.dart:27  return Scaffold(
  Doc evidence:
    "Fullscreen display with status and navigation elements rendered over the application."
      SystemUiMode enum › SystemUiMode.edgeToEdge · Flutter 3.27 docs (flutter/flutter 3.27.0)
      Live: https://api.flutter.dev/flutter/services/SystemUiMode.html
      Pinned: https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart
    "When running your app on the latest devices, you might encounter bits of the UI being blocked by cutouts on the device's screen. You can fix this with the `SafeArea` widget, which insets its child widget to avoid intrusions (like notches and camera cutouts), as well as operating system UI (such as the status bar on Android), or by rounded corners of the physical display."
      SafeArea & MediaQuery › SafeArea · Flutter 3.27 docs (flutter/website d69db60f99)
      Live: https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery
      Pinned: https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/ui/adaptive-responsive/safearea-mediaquery.md
    "It's generally recommended to wrap the body of a `Scaffold` widget in `SafeArea` as a good place to start, but you don't always need to put it this high in the `Widget` tree."
      SafeArea & MediaQuery › SafeArea · Flutter 3.27 docs (flutter/website d69db60f99)
      Live: https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery
      Pinned: https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/ui/adaptive-responsive/safearea-mediaquery.md
  Device tests:
    - On a Android 15 (API 35) emulator, check that text and buttons at the top of the screen do not overlap the status bar, and that buttons at the bottom do not overlap the navigation bar (both 3-button and gesture).
```

<!-- fma-example:end -->

### 샘플: 같은 업그레이드, 다른 결과

`samples/`의 두 앱은 Dart 코드와 Gradle 설정이 같고 `styles.xml`만 다릅니다. 둘 다 동영상 화면에서 `SystemUiMode.immersiveSticky`를 쓰고, `targetSdk`는 `flutter.targetSdkVersion`을 따릅니다.

| 항목                             | `player_default`          | `player_opt_out`                 | 에뮬레이터 결과 (Android 15)                                                               |
| -------------------------------- | ------------------------- | -------------------------------- | ------------------------------------------------------------------------------------------ |
| targetSdk 변화 (34 → 35)         | 영향 있음                 | 영향 있음                        | APK의 targetSdk가 34에서 35로 바뀝니다.                                                    |
| edge-to-edge opt-out             | 영향 있음 (항목 없음)     | 영향 없음 (항목 있음, 임시 조치) | `player_default`만 edge-to-edge가 강제됩니다.                                              |
| `immersiveSticky`, `manual` 모드 | 영향 있음                 | 해당 없음                        | 시스템 바는 숨고 다시 나타납니다. 숨긴 화면이 컷아웃 영역까지 그려집니다.                  |
| 시스템 바 영역 레이아웃          | 영향 있음 (SafeArea 없음) | 해당 없음                        | 아래쪽이 내비게이션 바 밑까지 그려지고(bottom 여백 0 → 24·48), 상태바 스크림이 사라집니다. |

`player_opt_out`은 opt-out이 적용되므로 그 뒤 항목은 확인하지 않습니다. 대신 문서가 이 방법을 임시 조치로 안내한다는 근거를 함께 보여 줍니다.

마지막 열은 두 앱을 실제로 빌드해 Android 15 에뮬레이터에서 확인한 결과입니다([비교 캡처](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/images/device-check/upgrade-3.24-to-3.27.png)). 판단과 실제 화면은 일치했습니다. 다만 `player_opt_out`은 Flutter 3.24.5의 기본 compileSdk(34)로는 빌드되지 않습니다. opt-out 속성이 Android 15(API 35)에 추가되었기 때문에, 3.24에서 미리 opt-out을 넣어 두려면 compileSdk를 35 이상으로 올려야 합니다.

같은 두 앱을 3.32.5 → 3.35.1로 분석하면 결과가 뒤집힙니다. `targetSdk`가 36이 되면 Android 16 기기에서는 opt-out이 무시되기 때문입니다.

| 항목                             | `player_default`              | `player_opt_out`                       | 에뮬레이터 결과 (Android 16)                                                                                  |
| -------------------------------- | ----------------------------- | -------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| targetSdk 변화 (35 → 36)         | 영향 있음                     | 영향 있음                              | APK의 targetSdk가 35에서 36으로 바뀝니다.                                                                     |
| edge-to-edge opt-out             | 영향 없음 (이미 edge-to-edge) | 영향 있음 (Android 16 기기에서 무시됨) | `player_opt_out`의 opt-out이 무시됩니다. Android 15 기기에서는 계속 적용됩니다.                               |
| Android 16 기기의 opt-out 항목   | 해당 없음                     | 추가 확인 필요 (크래시 위험 안내)      | 이번 확인에서는 크래시가 없었습니다.                                                                          |
| `immersiveSticky`, `manual` 모드 | 해당 없음                     | 영향 있음                              | 시스템 바는 숨고 다시 나타납니다. `player_opt_out`의 숨긴 화면이 컷아웃 영역까지 그려집니다.                  |
| 시스템 바 영역 레이아웃          | 해당 없음                     | 영향 있음                              | `player_opt_out`의 아래쪽이 내비게이션 바 밑까지 그려지고(bottom 여백 0 → 24·48), 상태바 스크림이 사라집니다. |

`player_default`는 업그레이드 전(`targetSdk` 35)부터 edge-to-edge로 그려지고 있었으므로, 이번 업그레이드로 바뀌는 것이 없습니다. `player_opt_out`은 Android 15 기기에서는 지금처럼 opt-out이 적용되지만, Android 16 기기에서는 3.24 → 3.27 구간의 `player_default`와 같은 영향을 받습니다. 마지막 열은 Android 16 에뮬레이터에서 확인한 결과입니다([비교 캡처](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/images/device-check/upgrade-3.32-to-3.35.png)).

3.32.5 → 3.50.1로 분석해도 두 앱의 판정은 3.32.5 → 3.35.1과 같습니다. 기본 `targetSdk`가 같은 방식으로 바뀌기 때문이고, 인용하는 문서 판본만 다릅니다. 에뮬레이터 확인은 3.35.1로만 했습니다.

두 구간 모두에서 Flutter 문서는 `immersiveSticky`와 `manual` 모드가 동작하지 않거나 무시된다고 안내하지만, 실제로는 모드가 동작했습니다. CLI는 판정을 유지하되 이 안내를 문서 인용으로만 전달합니다. 확인 방법과 기기 설정별 결과는 [docs/device-check.md](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/device-check.md)에 있습니다.

## 문서

아래 문서는 패키지가 아니라 GitHub 저장소에 있습니다.

- [docs/resource-qualifiers.md](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/resource-qualifiers.md): opt-out을 판단할 때 리소스 한정자를 다루는 방식과 추가 확인이 필요한 경우
- [docs/device-check.md](https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/device-check.md): 두 샘플을 에뮬레이터에서 실행해 CLI 판단과 실제 화면을 비교한 결과

## 테스트

```sh
dart test
```

테스트는 CLI 출력을 `test/goldens/`와 비교하고, `test/data/`에 기록한 입력과 결과를 edge-to-edge 리더와 규칙으로 다시 실행해 비교합니다.
