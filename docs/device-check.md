# 에뮬레이터 확인: CLI 판단과 실제 화면

`samples/`의 두 앱을 실제로 빌드해 Android 에뮬레이터에서 실행하고, CLI 판단과 실제 화면을 비교했습니다. 3.24 → 3.27 구간은 Android 15(API 35)에서, 3.32 → 3.35 구간은 Android 16(API 36)에서 확인했습니다. 화면 결과는 두 구간 모두 CLI 판단과 일치했습니다. 다만 CLI가 인용하는 Flutter 문서와 실제 동작이 다른 항목이 있었고, 샘플 설명이 다루지 않는 빌드 조건도 하나 있었습니다.

## 방법

- 빌드: Flutter 3.24.5, 3.27.1, 3.32.5, 3.35.1. `flutter create`로 만든 프로젝트에 샘플의 `styles.xml` 두 개(`values`, `values-night`)와 `lib/player_screen.dart`를 넣었습니다. manifest와 Gradle 설정은 템플릿을 그대로 썼고, `targetSdk = flutter.targetSdkVersion`과 테마 관련 설정이 샘플과 같은지 확인했습니다. 3.24.5와 3.27.1의 템플릿은 Gradle 8.3을 쓰므로 Gradle은 JDK 17로 실행했습니다.
- 첫 화면: 샘플에는 첫 화면이 없으므로, SafeArea와 AppBar 없이 맨 위와 맨 아래에 색 띠를 두고 `MediaQuery` 여백 값을 표시하는 화면을 추가했습니다. 띠가 시스템 바 뒤까지 그려지는지, 여백이 얼마인지로 레이아웃 변화를 확인합니다.
- APK 확인: `aapt2 dump badging`으로 확인한 `targetSdkVersion`은 3.24.5가 34, 3.27.1과 3.32.5가 35, 3.35.1이 36입니다.
- 에뮬레이터: Pixel 8 AVD. `system-images;android-35;google_apis;arm64-v8a`(r09)와 `system-images;android-36;google_apis;arm64-v8a`(r07)를 썼습니다.
- 기기 설정: 라이트·다크 모드 × 제스처·3버튼 내비게이션의 네 가지를 모두 확인했습니다. 실행마다 첫 화면, 플레이어 화면(`SystemUiMode.immersiveSticky`), 플레이어에서 위쪽 가장자리를 쓸어내린 직후, 플레이어에서 나온 뒤(`SystemUiMode.manual`)의 화면을 캡처하고, 크래시 로그 버퍼를 확인했습니다.

다크 모드에서는 시스템 바의 색만 달라졌습니다. 테스트 앱에 다크 테마를 지정하지 않았고, `values-night`의 스타일은 창 배경에만 쓰이기 때문입니다. 아래 결과는 라이트 모드 기준이며, 다크 모드도 같은 결과였습니다.

## 3.24 → 3.27 (Android 15, API 35)

![3.24 → 3.27 비교](images/device-check/upgrade-3.24-to-3.27.png)

| 확인 항목            | `player_default` 3.24.5                                                    | `player_default` 3.27.1                                                                              | `player_opt_out` 3.27.1             |
| -------------------- | -------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- | ----------------------------------- |
| 첫 화면 위쪽         | 상태바 뒤까지 그려지고 반투명 스크림이 덮입니다.                           | 상태바 뒤까지 그려지고 스크림이 없습니다.                                                            | 3.24.5 `player_default`와 같습니다. |
| 첫 화면 아래쪽       | 내비게이션 바가 분리되어 그려집니다(bottom 여백 0).                        | 내비게이션 바 밑까지 그려집니다(bottom 여백 제스처 24, 3버튼 48).                                    | 3.24.5 `player_default`와 같습니다. |
| `immersiveSticky`    | 시스템 바가 숨고, 쓸어내리면 잠깐 나타납니다. 컷아웃 영역을 피해 그립니다. | 시스템 바가 숨고 sticky 동작도 같지만, 컷아웃 영역까지 그려 뒤로 가기 버튼이 상태바 자리와 겹칩니다. | 3.24.5 `player_default`와 같습니다. |
| 플레이어에서 나온 뒤 | 시스템 바가 다시 나타납니다.                                               | 다시 나타납니다.                                                                                     | 다시 나타납니다.                    |
| 크래시               | 없음                                                                       | 없음                                                                                                 | 없음                                |

top 여백은 모든 경우에 50.3이었습니다.

`player_opt_out`은 Flutter 3.24.5의 기본 설정으로는 빌드되지 않습니다. `windowOptOutEdgeToEdgeEnforcement`는 Android 15(API 35)에 추가된 속성인데, 3.24.5의 `flutter.compileSdkVersion`은 34이기 때문입니다(3.27.1부터 35). 리소스 링크 단계에서 다음 오류가 납니다.

```text
error: style attribute 'android:attr/windowOptOutEdgeToEdgeEnforcement' not found.
```

그래서 3.24에서 미리 opt-out을 넣어 둔 앱은 compileSdk를 35 이상으로 올려야 합니다. 비교 이미지의 `player_opt_out-3.24.5-compileSdk35`는 compileSdk만 35로 바꾼 빌드이고(targetSdk는 34), 화면은 3.24.5 `player_default`와 같았습니다. Flutter의 breaking change 문서는 이 조건을 언급하지 않고, CLI도 compileSdk를 읽지 않습니다. 판단마다 공식 문서 근거를 다는 CLI의 원칙에 따라, 근거 문서가 없는 이 조건은 CLI에서 다루지 않기로 했습니다(#49).

CLI 판단(`flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1`)과 비교한 결과입니다.

| CLI 항목                         | CLI 판단                                               | 실제 결과                                                                                                                                                                                                                                    |
| -------------------------------- | ------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| targetSdk 변화 (34 → 35)         | 두 샘플 모두 영향 있음                                 | 일치합니다.                                                                                                                                                                                                                                  |
| edge-to-edge opt-out             | `player_default` 영향 있음, `player_opt_out` 영향 없음 | 일치합니다. `player_default`만 edge-to-edge가 강제됩니다.                                                                                                                                                                                    |
| `immersiveSticky`, `manual` 모드 | `player_default` 영향 있음                             | 일치합니다. Flutter 문서는 opt-out 없이는 이 모드가 동작하지 않는다고 안내하지만, 실제로는 시스템 바가 숨고 다시 나타났습니다. 달라진 것은 숨긴 화면이 컷아웃 영역까지 그려진다는 점입니다. CLI는 이 안내를 문서 인용으로만 전달합니다(#41). |
| 시스템 바 영역 레이아웃          | `player_default` 영향 있음                             | 일치합니다. 위쪽은 업그레이드 전에도 상태바 뒤까지 그려졌으므로, 실제로 달라진 곳은 아래쪽 내비게이션 바, 상단 스크림, 숨긴 화면의 컷아웃 영역입니다.                                                                                        |

## 3.32 → 3.35 (Android 16, API 36)

![3.32 → 3.35 비교](images/device-check/upgrade-3.32-to-3.35.png)

| 확인 항목            | `player_default` 3.32.5, 3.35.1                                                           | `player_opt_out` 3.32.5                             | `player_opt_out` 3.35.1                                                                              |
| -------------------- | ----------------------------------------------------------------------------------------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| 첫 화면 위쪽         | 상태바 뒤까지 그려지고 스크림이 없습니다.                                                 | 상태바 뒤까지 그려지고 반투명 스크림이 덮입니다.    | 스크림이 없습니다.                                                                                   |
| 첫 화면 아래쪽       | 내비게이션 바 밑까지 그려집니다(bottom 여백 24/48).                                       | 내비게이션 바가 분리되어 그려집니다(bottom 여백 0). | 내비게이션 바 밑까지 그려집니다(24/48).                                                              |
| `immersiveSticky`    | 시스템 바가 숨고, 쓸어내리면 잠깐 나타납니다. 업그레이드 전부터 컷아웃 영역까지 그립니다. | 시스템 바가 숨고, 컷아웃 영역을 피해 그립니다.      | 시스템 바가 숨고 sticky 동작도 같지만, 컷아웃 영역까지 그려 뒤로 가기 버튼이 상태바 자리와 겹칩니다. |
| 플레이어에서 나온 뒤 | 시스템 바가 다시 나타납니다.                                                              | 다시 나타납니다.                                    | 다시 나타납니다.                                                                                     |
| opt-out              | 해당 없음                                                                                 | 적용됩니다(targetSdk 35).                           | 무시됩니다(targetSdk 36).                                                                            |
| 크래시               | 없음                                                                                      | 없음                                                | 없음                                                                                                 |

3.35.1로 빌드한 `player_opt_out`을 Android 15(API 35)에서 실행하면 opt-out이 계속 적용되어, 3.32.5 빌드와 화면이 같았습니다.

CLI 판단(`flutter_migration_audit edge-to-edge --from 3.32.5 --to 3.35.1`)과 비교한 결과입니다.

| CLI 항목                         | CLI 판단                                               | 실제 결과                                                                                                                                                                                                                                                 |
| -------------------------------- | ------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| targetSdk 변화 (35 → 36)         | 두 샘플 모두 영향 있음                                 | 일치합니다.                                                                                                                                                                                                                                               |
| edge-to-edge opt-out             | `player_default` 영향 없음, `player_opt_out` 영향 있음 | 일치합니다. Android 16 기기에서 `player_opt_out`의 opt-out이 무시됩니다.                                                                                                                                                                                  |
| Android 16 기기의 opt-out 항목   | `player_opt_out` 추가 확인 필요(크래시 위험 안내)      | 이번 조건에서는 크래시가 없었습니다. 문서가 크래시할 수 있다고 안내하므로, 크래시가 나지 않았다고 해서 위험이 없다고 판단하지는 않습니다.                                                                                                                 |
| `immersiveSticky`, `manual` 모드 | `player_opt_out` 영향 있음                             | 일치합니다. Flutter 문서는 targetSdk 36부터 Android 16 기기에서 이 값이 무시된다고 안내하지만, 실제로는 시스템 바가 숨고 다시 나타났습니다. 달라진 것은 숨긴 화면이 컷아웃 영역까지 그려진다는 점입니다. CLI는 이 안내를 문서 인용으로만 전달합니다(#41). |
| 시스템 바 영역 레이아웃          | `player_opt_out` 영향 있음                             | 일치합니다.                                                                                                                                                                                                                                               |

## 문서와 실제 동작이 다른 항목

두 구간 모두에서, `immersiveSticky`와 `manual` 모드에 대한 Flutter API 문서의 안내와 실제 동작이 달랐습니다. 문서는 opt-out 없이는(3.27) 또는 Android 16 기기에서는(3.35) 이 모드가 동작하지 않거나 무시된다고 설명합니다. 이 문장은 Flutter 엔진의 [`PlatformPlugin.java`](https://github.com/flutter/flutter/blob/20f82749394e68bcfbbeee96bad384abaae09c13/engine/src/flutter/shell/platform/android/io/flutter/plugin/platform/PlatformPlugin.java#L316-L338)(Flutter 3.35.1) 주석과 같은 문장입니다. 그런데 같은 곳의 코드는 targetSdk나 API 레벨을 확인하지 않고 시스템 바를 숨기는 플래그를 설정합니다. Android의 [edge-to-edge codelab](https://developer.android.com/codelabs/edge-to-edge)도 "Screens in immersive mode are largely unaffected by the Android 15 edge-to-edge enforcements"라고 안내합니다. 다만 이 안내는 Android 15의 강제에 대한 것이고, Android 16에서 opt-out이 무시되는 경우는 다루지 않습니다. Android 16에서 모드가 동작했다는 것은 이번 에뮬레이터 결과로만 확인한 내용입니다.

CLI는 판정과 근거 문서를 그대로 두고, 이 안내를 사실로 단정하지 않고 문서 인용으로 전달하도록 고쳤습니다(#41, #42). 기기 확인 항목도 결과를 미리 단정하지 않도록, 바를 숨기는 모드는 바가 숨는지와 콘텐츠가 컷아웃 영역까지 그려지는지를, `manual`은 지정한 시스템 바가 보이는지를 확인하게 했습니다.

## 접촉 시트

모든 기기 설정의 캡처를 화면별로 모은 시트입니다. 행은 앱, 열은 라이트·제스처, 라이트·3버튼, 다크·제스처, 다크·3버튼입니다.

- 3.24 → 3.27 (API 35): [첫 화면](images/device-check/sheet-3.24-to-3.27-api35-home.png), [플레이어](images/device-check/sheet-3.24-to-3.27-api35-player.png), [쓸어내린 직후](images/device-check/sheet-3.24-to-3.27-api35-player-swipe.png), [플레이어에서 나온 뒤](images/device-check/sheet-3.24-to-3.27-api35-after-back.png)
- 3.32 → 3.35 (API 36): [첫 화면](images/device-check/sheet-3.32-to-3.35-api36-home.png), [플레이어](images/device-check/sheet-3.32-to-3.35-api36-player.png), [쓸어내린 직후](images/device-check/sheet-3.32-to-3.35-api36-player-swipe.png), [플레이어에서 나온 뒤](images/device-check/sheet-3.32-to-3.35-api36-after-back.png)

원본 캡처(구간마다 64장)와 빌드·캡처 스크립트는 저장소에 넣지 않았습니다. 확인 결과의 원문은 #10과 #40의 댓글에 있습니다.

## 한계

- 에뮬레이터 한 종류(Pixel 8)와 Google APIs 시스템 이미지 하나씩으로 확인했습니다. 제조사 기기나 다른 화면 크기, 폴더블 기기에서는 결과가 다를 수 있습니다.
- 샘플은 화면 두 개짜리 테스트 앱입니다. 실제 앱의 테마, 플러그인, 네이티브 코드가 결과에 영향을 줄 수 있습니다.
- 크래시가 없었다는 결과는 이번 실행 조건에 한정됩니다.
