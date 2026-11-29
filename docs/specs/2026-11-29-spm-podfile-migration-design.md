# CocoaPods to Swift Package Manager migration audit: design

Status: draft for approval, 2026-11-29.

## Intent

Flutter 3.44 turned on Swift Package Manager (SwiftPM) for iOS and macOS by default.
The CocoaPods registry becomes read-only on 2026-12-02.
When an app removes CocoaPods, every hand edit in its `Podfile` stops running.
The official guide says only this about those edits: "If you have manually edited your `Podfile` to add CocoaPods dependencies or logic other than Flutter plugins, you must manually remove those changes."
It does not say where each edit has to go.

This tool reads the app's own native files and tells the developer, line by line, what each hand edit does today, what happens to it under SwiftPM, what to do instead, and how to check that the step worked.

Sources:

- [Swift Package Manager for app developers](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers), read from the flutter/website repository HEAD on 2026-11-29.

## Who uses it, and when

A Flutter developer with an existing app that still has a `Podfile`, often an app with flavors created from a template such as Very Good CLI.
Re-running the template generator is a large migration of its own for an app of production size, so the tool works on the files that exist now.

## Goals

- Find every hand edit in `ios/Podfile` and `macos/Podfile`: each line that no Flutter Podfile template contains (see "Finding hand edits").
- Classify each hand edit and give one action, one verification step, and the exact source for both.
- Find flavor schemes that SwiftPM integration did not migrate.
- Find leftover CocoaPods references after removal (`#include` of `Pods/Target Support Files` in the `Flutter/*.xcconfig` files).
- Report in English, as text and as JSON, with file and line for every finding.

## Non-goals

- Checking whether each plugin supports SwiftPM. [`flutter_spm_doctor`](https://pub.dev/packages/flutter_spm_doctor) does this from `pubspec.lock`. The report points to it.
- Rules for single plugins, for example `permission_handler` preprocessor macros. This is a later version.
- Changing any file. The tool is read-only, like the existing `fma audit`.
- A general template diff between two Flutter versions. [flutter-upgrade-helper.site](https://www.flutter-upgrade-helper.site) does this.
- Porting the existing edge-to-edge audit. This is a separate project after this one (see "Follow-up projects").

## Anti-goals

The worst result: the developer does every step the tool gives, and the migration fails.
So:

- The tool never gives an action it cannot cite. A hand edit that no rule covers gets the verdict "needs check" with the reason "this line does not run under SwiftPM; find out what it does", and no action.
- Every action comes with a verification step that the developer can run or look at.
- A rule ships only with a fixture app on which the full sequence of its actions was applied and the app was built (see "Acceptance").

## Verdicts

The three verdicts of `fma audit`, in English: `affected`, `not affected`, `needs check`.
For this tool, `affected` means "this edit needs an action before or during CocoaPods removal".

## Classes of hand edits for v1

A survey of 10 `Podfile`s in 5 repositories that have gone through, or are going through, this migration found these classes.
Each row needs its action, verification and source confirmed by the builder before the rule ships.
The "Where it goes" column is a first draft, not a verified fact.

| Class                                                                       | Seen in | Where it goes (draft)                                                                                                                      |
| --------------------------------------------------------------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `platform :ios` / `platform :osx` version                                   | 8       | The target's Minimum Deployments in Xcode, then `flutter build ios --config-only` (official guide, "requires a higher OS version" section) |
| `use_modular_headers!`                                                      | 6       | Nothing; CocoaPods only                                                                                                                    |
| Build configuration map in `project 'Runner', {...}` (flavors)              | 2       | Each flavor scheme needs the `Run Prepare Flutter Framework Script` pre-action (see "Flavor schemes")                                      |
| `post_install` that raises pod deployment targets                           | 2       | Nothing for pods; if a Swift package needs a higher OS version than the app, raise the app's Minimum Deployments                           |
| `post_install` that sets `GCC_PREPROCESSOR_DEFINITIONS` for a plugin        | 2       | `needs check` in v1; the plugin decides how it reads settings under SwiftPM                                                                |
| `post_install` that edits the Xcode project with `xcodeproj`                | 1       | `needs check`; the script stops running with `pod install`                                                                                 |
| Extra `target` block with non-plugin pods (an app extension)                | 1       | Add the matching Swift package to that target in Xcode                                                                                     |
| Template drift (test target blocks, translated comments, `source` comments) | 4       | Report as "template difference, no action"; never mix with hand edits                                                                      |

Survey files and the diff script are not in the repository; the classes above are their only output that this design uses.

## Finding hand edits

Flutter does not regenerate an existing `Podfile` on upgrade.
Source: `packages/flutter_tools/lib/src/macos/cocoapods.dart` at tag `3.35.0`, `setupPodfile`: when the `Podfile` exists, it only adds the Pods include to the `Flutter/*.xcconfig` files and returns.
So an old app keeps the template lines of the Flutter version that created it, not of the version it uses now.

The method:

1. A build script extracts every distinct `Podfile-ios` and `Podfile-macos` from `packages/flutter_tools/templates/cocoapods/` at the stable feature release tags (`X.Y.0`), and ships them in the package with the tags they came from. Bugfix releases (`X.Y.Z` with `Z > 0`) are skipped, the same way flutter-upgrade-helper.site lets the user hide them. The script still reads each bugfix tag and fails when its template differs from the `X.Y.0` template of the same minor, so a template change in a bugfix release cannot go unnoticed.
2. The tool compares the app's `Podfile` with each shipped template of the same platform and picks the template with the fewest differing lines.
3. Lines that match the chosen template are template lines. Lines that differ from it but occur in another shipped template are template drift ("template difference, no action"). All other lines are hand edits.

This needs no `--from` option. Templates of other generators (for example Very Good CLI) are not shipped in v1, so their lines show up as hand edits and go through the same rules.
The tool never shows a template-to-template diff to the user; flutter-upgrade-helper.site does that.

## Flavor schemes

Source: `packages/flutter_tools/lib/src/migrations/swift_package_manager_integration_migration.dart` at tag `3.35.0`.
The migration reads the scheme for the current build (`projectInfo.schemeFor(_buildInfo)`) and adds the pre-action only to that scheme file.
A scheme counts as migrated when it contains the string `Run Prepare Flutter Framework Script`.
So a flavor that was never built after SwiftPM was turned on keeps a scheme without the pre-action, and a build started from Xcode with that scheme fails to link.

The check:

1. List the schemes in `Runner.xcodeproj/xcshareddata/xcschemes/`.
2. Report each scheme that lacks the string, with the action `flutter build ios --config-only --flavor <flavor>` and the verification "the scheme file now contains `Run Prepare Flutter Framework Script`".

The builder confirms the migration logic at the newest supported Flutter tag before the rule ships, because it can change between releases.

## Inputs

The app directory (`--input <dir>`) is the only input.
The tool reads these files in it, and no others:

- `ios/Podfile`, `macos/Podfile`
- `ios/Flutter/*.xcconfig`, `macos/Flutter/*.xcconfig`
- `Runner.xcodeproj/project.pbxproj` (the Runner deployment target, and the build configurations that map schemes to flavors)
- `Runner.xcodeproj/xcshareddata/xcschemes/*.xcscheme`

## Migration stage

One run covers every stage. Each check decides from the files whether it applies:

- The `Podfile` checks run when a `Podfile` exists.
- The flavor scheme check runs when at least one scheme contains `Run Prepare Flutter Framework Script` (SwiftPM integration has started) or when the `Podfile` has a flavor build configuration map.
- The leftover check runs when no `Podfile` exists.

The report starts with the stage it detected.
There is no target version input. The report names the Flutter tag against which its rules were verified, for example "rules verified against Flutter 3.50.1".

## Output

For each finding:

- file and line,
- the class and the verdict,
- the action and the verification step,
- the source: a URL and the exact quoted sentence, or a file path in flutter/flutter at a named tag or commit.

The developer must be able to open the source and find the quoted text.
Each source is shown twice: a permalink pinned to a commit (for flutter/website, flutter/flutter, or a plugin repository), where the quote is guaranteed, and the live page URL for reading.
CI checks that every quoted sentence still occurs at the pinned commit, and reports when it no longer occurs on the live branch, so that a changed page is noticed.

Allowed sources: official documentation and source code of Flutter, Apple (Xcode, Swift), swift.org, CocoaPods, and a plugin's own repository at a pinned commit.
A rule with no quotable sentence in these sources ships as `needs check`.

## Constraints

- **Language and distribution:** a Dart command-line package on pub.dev, installed with `dart pub global activate`. The user decided this on 2026-11-29 so that Flutter developers need no other runtime.
- **Package name:** `flutter_migration_audit`. Free on pub.dev on 2026-11-29. Before the first publish, read [the Flutter brand guidelines](https://docs.flutter.dev/brand); pub.dev policy has no rule against the `flutter_` prefix.
- **No network and no Flutter SDK at run time.** The base Podfile templates for the supported versions ship inside the package, extracted from `packages/flutter_tools/templates/cocoapods/` at each release tag by a build script.
- **Read-only:** the tool writes nothing into the app directory.

## Acceptance

1. Each class in the table has at least one fixture app that contains it, under a fixtures directory, with an expected report.
2. For each fixture, the actions in the report were applied by hand, CocoaPods was removed as the official guide says, and the build succeeded for every flavor: on iOS, `flutter build ios --config-only` followed by a simulator `xcodebuild build`; on macOS, `flutter build macos --config-only` followed by `xcodebuild build`. Xcode builds are heavy on the development Mac, so run one at a time.
3. Unit tests cover the Podfile parser, the template diff and each rule.
4. `dart analyze` and `dart format` are clean.

## Follow-up projects, in order

1. This tool (SwiftPM migration).
2. Port `fma audit` (edge-to-edge) to Dart. Feasible: of 3,391 lines in `src/fma`, only `dense.py` (158 lines) depends on packages outside the standard library (`numpy`, `fastembed`). The retriever changes only the order of candidates, not the verdicts (AGENTS.md), so the Dart port can use BM25 only. Evidence for each rule can be extracted at release time and shipped as data, so the package needs no corpus at run time.
3. Rewrite `README.md` in English. Issues and PRs stay in Korean for now. `AGENTS.md` states that docs and the README are in Korean; change that line in the same PR.

## Decided by the user

- First scope: SwiftPM migration, general `Podfile` patterns first, flavors as the hardest part; plugin-specific rules later.
- The tool reads the app's files and points at lines; a plain template diff is not the product.
- Dart CLI on pub.dev; the existing tool is ported later at lower priority.
- English output with exact, checkable sources.
- The README is rewritten in English; issues and PRs stay in Korean for now.
- Name `flutter_migration_audit`.
- iOS and macOS are both in v1. The two Podfile templates differ only in platform names and paths (`platform :osx`, `Flutter/ephemeral/Flutter-Generated.xcconfig`, `flutter_*_macos_*` helpers; compared at tag `3.35.0`), and the same `SwiftPackageManagerIntegrationMigration` class runs for both (`ios/mac.dart` and `macos/build_macos.dart` at tag `3.35.0`).
- Bugfix releases are skipped when shipping templates.

## Calls made in this design (not discussed)

- `flutter_spm_doctor` covers plugin readiness, so v1 does not repeat it.
- Base templates ship in the package instead of being fetched at run time.
- The new tool lives in this repository, next to the Python package, until the port is done.
- Verdict names are the existing three, translated.
- Hand edits are found against the closest of all shipped Flutter Podfile templates, so there is no `--from` option.
- One run detects the migration stage; there is no `--to` option.
- The tool reads `project.pbxproj` (read-only) for the deployment target and the flavor build configurations.
- Sources outside Flutter (Apple, swift.org, CocoaPods, plugin repositories) are allowed when pinned to a commit or quoted exactly.

## Left to the builder

- Package layout inside the repository, and how CI runs both Python and Dart.
- How to parse the `Podfile` (Ruby) well enough to find blocks and lines without running Ruby.
- How to parse `project.pbxproj` and match schemes to flavors.
- Exact wording of report lines.
