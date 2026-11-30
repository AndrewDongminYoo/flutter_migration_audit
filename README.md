# flutter_migration_audit

English · [한국어](README.ko.md)

## CocoaPods to Swift Package Manager (Dart CLI)

`flutter_migration_audit` reads the iOS and macOS files of a Flutter app and tells you, line by line, what each hand edit in your `Podfile` needs when the app moves from CocoaPods to Swift Package Manager.
Flutter's guide says only that manual `Podfile` changes "must be manually removed"; this tool says where each one goes, what to do, and how to check that it worked.
It only reads files and never changes the app.

What it checks:

- Every line of `ios/Podfile` and `macos/Podfile` that no Flutter Podfile template has. The tool ships every distinct template from the first release tag (`v0.1.0`) to Flutter 3.50.1 and compares your `Podfile` with the closest one, because Flutter never rewrites an existing `Podfile` on upgrade.
- `platform :ios` / `platform :osx` against the app target's Minimum Deployments, flavor build configuration maps, `use_modular_headers!`, pod deployment target floors, preprocessor macros, `xcodeproj` scripts, and pods that an app extension target gets only from CocoaPods.
- Flavor schemes without the "Run Prepare Flutter Framework Script" pre-action. Flutter adds it only to the scheme of the build it runs, so a flavor that was never built with Swift Package Manager on lacks it.
- `#include` lines in `Flutter/*.xcconfig` that still point at `Pods/` after CocoaPods is removed.

Every finding has a verdict (`affected`, `needs check`, `not affected`), the file and lines, an action and a check where the tool has a source for them, and the exact quoted sentence with a link pinned to a commit.
When no source supports an action, the verdict is `needs check` and the tool says what to find out instead.
Whether each plugin supports Swift Package Manager is not checked; [`flutter_spm_doctor`](https://pub.dev/packages/flutter_spm_doctor) does that.

The package is not published yet, so activate it from a checkout of this repository:

```sh
dart pub global activate --source path .
flutter_migration_audit spm --input path/to/app
flutter_migration_audit spm --input path/to/app --json
```

Rules are verified against Flutter 3.50.0. See [docs/spm-check.md](docs/spm-check.md) for the builds that confirm each action.

## Android system bars and edge-to-edge (Dart CLI)

The `edge-to-edge` command runs the audit of the Python `fma audit` below in Dart, with an English report.
It needs no corpus, no embedding index, and no Python: the doc quotes that back each rule are extracted once and ship with the package.
It takes the whole app directory and both versions; the supported upgrades are the same as in [Scope](#scope).

```sh
flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input path/to/app
flutter_migration_audit edge-to-edge --from 3.32.5 --to 3.35.1 --input path/to/app --json
```

Its verdicts are `affected`, `needs check`, and `not affected`, the English names of the Python verdicts.
For the two apps in `samples/`, the tests check that each verdict is the same as in the Python audit.

## Android system bars and edge-to-edge (Python)

`fma audit` is a read-only CLI that tells whether a Flutter upgrade changes the Android system bars and edge-to-edge behavior of your app.
It takes the current and the target Flutter version and a few relevant settings and code lines, and gives each item a verdict with three things attached:

- the clue it found in the app (file and line number)
- the evidence from the official docs as of the target version (quote, docs revision, URL)
- a test to run yourself

The verdict is one of `영향 있음` (affected), `영향 없음` (not affected), and `추가 확인 필요` (needs check).
When the input is not enough, or the target version's docs give no evidence, the tool stops at `추가 확인 필요` and says what to check.
It only reads the app's files and never changes them.
Its report and help are in Korean.

## Scope

- Upgrade ranges: Flutter 3.24.x → 3.27.x (default `targetSdk` 34 → 35, Android 15) and 3.32.x → 3.35.x (35 → 36, Android 16). An upgrade that skips a range (for example 3.27 → 3.35) is not accepted.
- Topic: Android system bars and edge-to-edge (`targetSdk`, the opt-out style, `SystemUiMode`, `SafeArea` and `AppBar`, system bar colors).
- Input: `android/app/build.gradle(.kts)`, `AndroidManifest.xml`, `res/values*/styles.xml`, and Dart files. Part of the project is enough; it does not need the whole project.
- The theme it judges: the style that the `NormalTheme` meta-data of the FlutterActivity in `AndroidManifest.xml` points to. Without that meta-data, the activity's `android:theme` (or, without that, the application's theme).
  - When the opt-out of the launch theme (`LaunchTheme`) differs from that style, including a difference only in another device setting such as dark mode, the tool reports it separately as `추가 확인 필요`. In the 3.32 → 3.35 range the opt-out of both styles is ignored after the upgrade, so the tool reports only the case where only the launch theme has the opt-out and the launch screen changes.
  - When a manifest is given but no theme is found, the opt-out item gets `추가 확인 필요`. Without a manifest, the tool judges `NormalTheme`, the template default.
  - With several manifests, the tool judges the one in the default source set `src/main` (without `src/main`, the first manifest given). A build-type manifest (for example `src/debug`) with another theme or merge instructions (`tools:node` and others) is reported as a note.
  - `styles.xml` works the same way. The opt-out is judged from the styles in `src/main` (including paths without a source set). A style in a build-type source set whose opt-out item or parent differs from the `src/main` style of the same name is reported as a note.
  - When several activities have the `NormalTheme` meta-data, the tool judges the launcher (`LAUNCHER`) activity. When it cannot tell which activity is the launcher, the opt-out item gets `추가 확인 필요`.
- Out of scope: GitHub integration, automatic code changes, and upgrades outside the two ranges above.

## Usage

```sh
# Build the corpus (once)
uv run --python 3.12 scripts/fetch_snapshots.py
uv run --python 3.12 scripts/fetch_api_docs.py

# Build the embedding index (once, about 5 minutes on a laptop CPU)
uv run fma index

# Use fewer threads when other work runs at the same time (same result, only the speed changes)
FMA_EMBED_THREADS=4 uv run fma index

# Give a directory
uv run fma audit --from 3.24.5 --to 3.27.1 --input samples/player_default

# Give only some files
uv run fma audit --from 3.24.5 --to 3.27.1 path/to/build.gradle path/to/values/styles.xml path/to/main.dart

# JSON output
uv run fma audit --from 3.24.5 --to 3.27.1 --input samples/player_opt_out --json

# Find evidence candidates with BM25 (when there is no embedding index)
uv run fma audit --from 3.24.5 --to 3.27.1 --input samples/player_default --retriever bm25

# The Android 16 range
uv run fma audit --from 3.32.5 --to 3.35.1 --input samples/player_opt_out
```

By default the tool finds evidence candidates with an embedding search inside the target version's snapshot.
The CLI's embedding index holds only the sections that can serve as evidence: the target version's breaking change, API, and guide pages, the 3.35 release notes (the change of the default `targetSdk`), and the current revision of the breaking change pages for later corrections.
That is 56% of the full corpus; only the retrieval comparison embeds the full corpus.
Whatever the search method, a candidate becomes evidence only when it comes from the required revision and contains the required sentence.
So changing the search method does not change the verdicts; it changes only the order in which candidates are looked at before the evidence is found.

## Example output

This is two of the five items in the report for `samples/player_default`. The other items have the same format.

<!-- fma-example:start -->

```text
Flutter 3.24.5 → 3.27.1 · Android 시스템 바 / edge-to-edge
입력: android/app/build.gradle, android/app/src/main/AndroidManifest.xml, android/app/src/main/res/values/styles.xml, android/app/src/main/res/values-night/styles.xml, lib/player_screen.dart
근거 검색: embedding + 버전 필터

요약: 영향 있음 5 · 추가 확인 필요 0 · 영향 없음 0

[영향 있음] targetSdk 변화
  targetSdk가 flutter.targetSdkVersion을 따르므로 API 34에서 API 35(Android 15)로 바뀝니다.
  앱 단서:
    android/app/build.gradle:14  targetSdk = flutter.targetSdkVersion
  문서 근거:
    “Prior to Flutter 3.27, Flutter apps target Android 14 by default and won't opt into edge-to-
    edge mode automatically, but your app _will_ be impacted when you choose to target Android 15.
    If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android
    15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge.”
      Set default of `SystemUiMode` to edge-to-edge › Context · Flutter 3.27 문서 (flutter/website d69db60f99)
      https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge
  직접 테스트:
    - Android 15(API 35) 에뮬레이터에서 Flutter 3.24 빌드와 Flutter 3.27 빌드의 첫 화면을 열고 상단 상태바·하단 내비게이션 바 주변을
    비교한다.

[영향 있음] SystemUiMode 사용: immersiveSticky
  Flutter 문서는 targetSdk 35 이상에서 SystemUiMode.immersiveSticky 모드를 쓰려면 edge-to-edge 마이그레이션 안내를 따라야 한다고
  설명합니다. 다만 이 안내는 실제 기기 동작과 다를 수 있으므로, 화면이 어떻게 바뀌는지 기기에서 확인해야 합니다.
  앱 단서:
    lib/player_screen.dart:16  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  문서 근거:
    “Available starting at Android SDK 4.4 (API 19). Earlier versions of Android will not be
    affected by this setting. However, if your app targets Android SDK 15 (API 35) or later (Flutter
    does this by default), then you must migrate using the instructions in
    https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this
    mode.”
      SystemUiMode enum › SystemUiMode.immersiveSticky · Flutter 3.27 문서 (flutter/flutter 3.27.0)
      https://api.flutter.dev/flutter/services/SystemUiMode.html
  직접 테스트:
    - Android 15(API 35) 에뮬레이터에서 immersiveSticky 모드를 쓰는 화면에 들어가, 상태바·내비게이션 바가 숨는지와 콘텐츠가 상태바·내비게이션
    바·디스플레이 컷아웃 영역 중 어디까지 그려지는지 확인한다.
```

<!-- fma-example:end -->

## Samples: same upgrade, different results

The two apps in `samples/` have the same Dart code and Gradle settings and differ only in `styles.xml`.
Both use `SystemUiMode.immersiveSticky` on the video screen, and their `targetSdk` follows `flutter.targetSdkVersion`.

| Item                                 | `player_default`           | `player_opt_out`                             | Emulator result (Android 15)                                                                                |
| ------------------------------------ | -------------------------- | -------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| targetSdk change (34 → 35)           | affected                   | affected                                     | The APK's targetSdk changes from 34 to 35.                                                                  |
| edge-to-edge opt-out                 | affected (no opt-out item) | not affected (has the item, a temporary fix) | Only `player_default` is forced to edge-to-edge.                                                            |
| `immersiveSticky` and `manual` modes | affected                   | not applicable                               | The system bars hide and come back. The hidden screen draws into the cutout area.                           |
| Layout around the system bars        | affected (no SafeArea)     | not applicable                               | The bottom draws under the navigation bar (bottom inset 0 → 24 and 48), and the status bar scrim goes away. |

Because the opt-out applies to `player_opt_out`, the tool does not check the items after it.
Instead it shows the evidence that the docs call this method a temporary fix.

The last column is the result of building both apps and running them on an Android 15 emulator ([comparison capture](docs/images/device-check/upgrade-3.24-to-3.27.png)).
The verdicts matched the real screens.
`player_opt_out`, however, does not build with the default compileSdk of Flutter 3.24.5 (34).
The opt-out attribute was added in Android 15 (API 35), so adding the opt-out ahead of time on 3.24 needs compileSdk 35 or higher.

Auditing the same two apps for 3.32.5 → 3.35.1 turns the results around, because with `targetSdk` 36 the opt-out is ignored on Android 16 devices.

| Item                                 | `player_default`                    | `player_opt_out`                         | Emulator result (Android 16)                                                                                                    |
| ------------------------------------ | ----------------------------------- | ---------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| targetSdk change (35 → 36)           | affected                            | affected                                 | The APK's targetSdk changes from 35 to 36.                                                                                      |
| edge-to-edge opt-out                 | not affected (already edge-to-edge) | affected (ignored on Android 16 devices) | The opt-out of `player_opt_out` is ignored. It still applies on Android 15 devices.                                             |
| Opt-out item on Android 16 devices   | not applicable                      | needs check (crash risk notice)          | There was no crash in this check.                                                                                               |
| `immersiveSticky` and `manual` modes | not applicable                      | affected                                 | The system bars hide and come back. The hidden screen of `player_opt_out` draws into the cutout area.                           |
| Layout around the system bars        | not applicable                      | affected                                 | The bottom of `player_opt_out` draws under the navigation bar (bottom inset 0 → 24 and 48), and the status bar scrim goes away. |

`player_default` was already drawn edge-to-edge before the upgrade (`targetSdk` 35), so this upgrade changes nothing for it.
On Android 15 devices the opt-out of `player_opt_out` still applies as today, but on Android 16 devices it gets the same impact as `player_default` in the 3.24 → 3.27 range.
The last column is the result on an Android 16 emulator ([comparison capture](docs/images/device-check/upgrade-3.32-to-3.35.png)).

In both ranges the Flutter docs say that the `immersiveSticky` and `manual` modes do not work or are ignored, but in practice the modes worked.
The CLI keeps its verdict and passes that statement on only as a docs quote.
How it was checked, and the results for each device setting, are in [docs/device-check.md](docs/device-check.md) (in Korean).

## Docs revisions that look alike

The corpus has five revisions of the edge-to-edge migration page: the one before 3.27 shipped, the 3.27, 3.32 and 3.35 revisions, and the current revision, which adds the Android 16 crash workaround.
The revisions differ by only a few sentences, so a BM25 search without a version filter scores all five within 2% of each other, and the top result is not the 3.27 revision.

| Query (opt-out evidence) | Score | Revision             |
| ------------------------ | ----- | -------------------- |
| 1st                      | 60.91 | current revision     |
| 2nd                      | 60.73 | 3.32 revision        |
| 3rd                      | 60.73 | 3.35 revision        |
| 4th                      | 59.93 | 3.27 revision        |
| 5th                      | 59.84 | revision before 3.27 |

Using any revision other than 3.27 as evidence changes the answer.
The 3.27 revision says the opt-out applies to "devices running Android SDK 15+", but from the 3.32 revision on it is narrowed to "SDK 15", because an app that targets Android 16 (API 36) cannot opt out on Android 16 devices.
So each piece of evidence has a required revision, and a search result from another revision is not accepted even when the sentence is the same (`src/fma/evidence.py`, `tests/test_version_guard.py`).

There are two exceptions: the dark mode style (`values-night`) guidance that the 3.27 revision left out, and the Android 16 crash risk notice added in February 2026, after the 3.35 revision.
Only in these two cases does the tool quote a later revision, and the output marks it as content corrected after the target version.

## Retrieval comparison

Fifteen questions compare keyword search (BM25), embedding search, and each of them with a version filter.
A filter on the version labels in each document, a hybrid search that merges the rankings of the two retrievers, and query expansion were tested as well.
The corpus holds five snapshots.
Embedding search without a filter put the right answer first for only 1 question, and for 4 of the 15 its top result was another revision.
Embedding search with the version filter had the highest top-1 hit rate of the nine methods, 0.60, so the CLI uses it by default.
Hybrid search with the version filter had a slightly higher MRR (0.66) but a top-1 hit rate of 0.53.
The comparison also lists the cases where the version filter blocks the right answer and the failures that the filter does not fix.
Asking the same questions in Korean lowered the scores of every method.
A multilingual embedding model trained for retrieval, however, reached nearly twice the MRR of the English model on the Korean questions (0.51 against 0.25).
The details are in [docs/retrieval-comparison.md](docs/retrieval-comparison.md) (in Korean).

```sh
uv run scripts/compare_retrieval.py
```

## Docs

These docs are in Korean.

- [docs/corpus.md](docs/corpus.md): how the docs snapshots are chosen, the differences between revisions, and the limits of the version metadata
- [docs/retrieval-comparison.md](docs/retrieval-comparison.md): retrieval comparison results and failure analysis
- [docs/resource-qualifiers.md](docs/resource-qualifiers.md): how resource qualifiers are handled when judging the opt-out, and the cases that need a check
- [docs/device-check.md](docs/device-check.md): the two samples run on emulators, comparing the CLI's verdicts with the real screens

## Tests

```sh
uv run pytest
```

Without the corpus (`data/raw/`), the tests that need it are skipped.
Without the embedding index (`data/index/`), the embedding search tests are skipped too.
Tests never build the index.
