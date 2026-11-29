# Plan: SwiftPM Podfile migration audit (v1)

Design: [docs/specs/2026-11-29-spm-podfile-migration-design.md](../specs/2026-11-29-spm-podfile-migration-design.md), approved 2026-11-29.

This plan builds the Dart package `flutter_migration_audit` inside this repository.
The Python package `fma` is not changed, except where a step says so.

Note: the design leaves the package layout to the builder. This plan puts the Dart package at the repository root; see "Layout" for why.

## Layout

The Dart package lives at the repository root, next to the Python package.
The Python code keeps `src/fma/`, `tests/` and `scripts/`; the Dart code uses `bin/`, `lib/`, `test/` and `tool/`.
It is the layout the repository ends with once `fma audit` is ported, so the port moves no Dart files, and a single-package root lets the pub.dev publish tag be plain `v{{version}}`.
`.pubignore` keeps the Python code, `data/`, `results/`, `samples/` and `docs/` out of the published package.

```log
bin/flutter_migration_audit.dart   CLI entry point
lib/src/podfile/                   Podfile reader and template matching
lib/src/xcode/                     project.pbxproj, xcscheme and xcconfig readers
lib/src/rules/                     one file per class of hand edit
lib/src/data/                      generated Dart constants: templates and source registry
lib/src/report/                    text and JSON output
lib/src/version.dart               generated version constant
tool/                              build scripts (template extraction, source check)
test/                              unit tests and fixtures
```

Bundled data is generated Dart source (`lib/src/data/podfile_templates.g.dart`, `lib/src/data/sources.g.dart`), not a data file, so the CLI needs no file lookup at run time.
`tool/extract_templates.dart` writes the templates file and is committed with it.
CI runs the script again and fails on any diff, the same way it treats `data/manifest/`.

## Steps

Each step ends with its check. A step is done only when its check passes.

### 1. Package skeleton

Create:

- `pubspec.yaml`: version `0.1.0`, Dart SDK `>=3.5.0 <4.0.0`, executable `flutter_migration_audit`, dependency `args`. Dart 3.5.0 ships with Flutter 3.24.0 (`releases_macos.json` of flutter_infra_release, read 2026-11-29), the first release where an app can turn SwiftPM on. Users of the tool have not migrated yet and may run an older SDK than the development Mac (Dart 3.14.0, Flutter 3.50.1), so the bound is the lowest one the code needs, not the installed one. If a dependency needs a higher bound, raise it in this step and write down why.
- `analysis_options.yaml`: an explicit rule list instead of a lints package, `strict-raw-types` and `strict-inference`, `formatter: page_width: 120`. A lints package can raise its SDK floor on a major release, which would fight the low SDK bound above.
- `AGENTS.md`: split the language convention. Python `fma` output and the existing Korean docs stay Korean. The Dart CLI's report text and help, the English section of `README.md`, and the documents of this project (this plan, its design, `docs/spm-check.md`) are English. The design moved this change to follow-up project 3; this plan does it in step 1 instead, because step 7 produces English output and a session that reads the old line would write Korean.
- `.pubignore` as in "Layout".
- An empty CLI with `--version`, the generated `lib/src/version.dart`, and a test that `version.dart` equals the `pubspec.yaml` version.

Check: `dart pub get`, `dart analyze`, `dart format --set-exit-if-changed bin lib test tool`, `dart test` and `dart pub publish --dry-run` pass at the repository root; the dry run lists no Python, `data/` or `docs/` file; `uv run pytest` still passes.

### 2. Template extraction

`tool/extract_templates.dart`:

1. Lists the stable feature release tags of flutter/flutter with `git ls-remote --tags`: names that match `^v?\d+\.\d+\.0$` (old releases use a `v` prefix, for example `v1.0.0`). Pre-release tags (`3.24.0-0.1.pre`, `1.17.0-dev.0.0`) and hotfix tags (`v1.12.13+hotfix.1`) never count as feature or bugfix releases.
2. Reads every file whose name starts with `Podfile` in `packages/flutter_tools/templates/cocoapods/` at each tag, from a partial clone under the system temp directory. The names changed over time (checked 2026-11-29: `Podfile-objc` and `Podfile-swift` at `v1.0.0`; `Podfile-ios-objc`, `Podfile-ios-swift` and `Podfile-macos` at `1.17.0` and `2.0.0`; `Podfile-ios` and `Podfile-macos` at `3.50.0`). A name that contains `macos` is a macOS template; every other name is an iOS template.
3. Keeps each distinct text once, with the list of tags it came from.
4. Reads every bugfix tag (`^v?\d+\.\d+\.[1-9]\d*$`) and exits non-zero when one of its templates differs from the same file at `X.Y.0`.
5. Writes `lib/src/data/podfile_templates.g.dart`.

Check:

- Two runs produce the same file.
- The file contains the 3.35.0 templates byte for byte (compare with `git show 3.35.0:packages/flutter_tools/templates/cocoapods/Podfile-ios`), and the `Podfile-ios-swift` template of `2.0.0`.
- A unit test of the tag filter covers `v1.0.0`, `1.17.0`, `3.24.0-0.1.pre`, `1.17.0-dev.0.0` and `v1.12.13+hotfix.1`.
- Fail first: change one line of a bugfix-tag template in a test fake and confirm the script exits non-zero.

### 3. Podfile reader and hand-edit detection

A line-based reader that keeps each line's number and its block path (`target 'Runner' > post_install`, and so on) by counting `do`/`end` and `{`/`}`. It does not run Ruby.
Template matching picks the shipped template with the fewest differing lines, then labels each app line `template`, `drift` or `hand edit` as the design says.

Check: unit tests with synthetic `Podfile` inputs for each class in the design table, written for this repository. Survey files from other repositories are not copied into fixtures.
One test confirms that an old template line (from an earlier tag) is labelled `drift`, not `hand edit`.

### 4. Source registry and quote check

`lib/src/data/sources.g.dart`, generated from a hand-edited `tool/sources.yaml`: for each source, an id, a permalink pinned to a commit, a live URL and the exact quote.
`tool/check_sources.dart` fetches the raw file behind each permalink and fails when the quote is missing.
It also fetches the same file on the default branch and reports, without failing, a quote that is missing there.
Both checks read the Markdown or source text, not the rendered docs.flutter.dev page, because rendered HTML does not keep backticks and link syntax; the live URL is only for the reader.
A sentence that a page pulls in with `{% render %}` (for example the manual migration steps) is pinned to the include file under `src/_includes/`, not to the page that renders it.

Check: the script passes on the real registry; fail first with a changed quote.

### 5. Rules for the classes in the design table

One rule per row. Each rule returns findings with file, line, class, verdict, action, verification and source ids.
Before a rule is written, its action and source are confirmed in the cited document or source at the pinned commit. A row whose action cannot be confirmed ships as `needs check` with no action.
`platform` compares the Podfile value with the Runner deployment target read in step 6.

Check: unit tests per rule, including the `needs check` path; every source id used by a rule exists in the registry (a test reads both).

### 6. Xcode readers, flavor schemes, leftovers and stage detection

- `project.pbxproj`: the Runner target's `IPHONEOS_DEPLOYMENT_TARGET` / `MACOSX_DEPLOYMENT_TARGET` and the build configuration names.
- `xcschemes/*.xcscheme`: whether each contains `Run Prepare Flutter Framework Script`, and which build configuration it uses.
- `Flutter/*.xcconfig`: `#include` lines that reference `Pods/`.
- Stage detection as the design says.

First confirm the scheme migration logic of `swift_package_manager_integration_migration.dart` at tag 3.50.0, the newest stable tag on 2026-11-29. If it differs from 3.35.0, update the design with a dated correction.

Check: unit tests with fixture files for each reader and each stage.

### 7. Report and CLI

`flutter_migration_audit --input <app dir> [--json]`.
English text: detected stage, the Flutter tag the rules were verified against, then one block per finding. JSON carries the same fields.
Exit code 0 when the report was produced, whatever the verdicts; non-zero only for bad input.

Check: golden tests for text and JSON on two fixtures, run as a subprocess (`Process.run(Platform.resolvedExecutable, ['run', 'bin/flutter_migration_audit.dart', '--input', <fixture>])`) so the test covers the real entry point.

### 8. Fixture apps and build acceptance

Preconditions, checked before the first fixture: `pod --version` (1.17.0 on 2026-11-29), `xcodebuild -version` (Xcode 26.6), `flutter --version` (3.50.1, where SwiftPM is on by default).

`flutter create` writes no `Podfile`, and with SwiftPM on, a build may never create one. So each fixture starts from an explicit CocoaPods state:

1. `flutter create --platforms ios,macos` into a fixture directory under the scratchpad, not the repository.
2. In the fixture's own `pubspec.yaml`, set `flutter: config: enable-swift-package-manager: false`. Never use the global `flutter config`, which changes every project on the Mac.
3. Add one plugin with iOS and macOS native code that supports SwiftPM, so that a `Podfile` is needed now and SwiftPM can replace it later.
4. `flutter build ios --config-only` and `flutter build macos --config-only`, which are expected to create the `Podfile` files and run `pod install`. This is not verified yet: the first fixture checks it, and if no `Podfile` appears, stop step 8 and update this plan with a dated correction before going on. Run the `pod install` part of every fixture early, before 2026-12-02, in case the read-only CocoaPods registry changes how installs behave.
5. Add the hand edit of the class. For the flavor class, add the build configurations and schemes in Xcode as Very Good CLI does (three flavors × Debug/Profile/Release), and write down the steps.
6. Run the tool, then turn SwiftPM on (remove the `pubspec.yaml` setting), follow the report, remove CocoaPods as the official guide says, and build every flavor: `flutter build ios --config-only --flavor <f>` then `xcodebuild build -destination 'generic/platform=iOS Simulator'`, which builds without booting a simulator; on macOS, `flutter build macos --config-only --flavor <f>` then `xcodebuild build`.

Run one fixture at a time. Before each build run `uptime`; do not start a build while another heavy job runs.
Record each result (fixture, flavor, platform, command, outcome) in English in a new `docs/spm-check.md`. Only the generated report and the steps go into the repository; fixture apps stay in the scratchpad, and unit-test fixtures (steps 3 to 7) are small files written for this repository.

Check: every class has a recorded successful build. A class whose actions do not lead to a successful build changes its rule to `needs check` before release.

### 9. CI and repository docs

- A second job in `.github/workflows/ci.yml`: `actions/checkout` with `persist-credentials: false`, `dart-lang/setup-dart` pinned by SHA (`pinact` resolves the pin), then `dart analyze`, `dart format --set-exit-if-changed bin lib test tool`, `dart test`, `dart pub publish --dry-run`, `tool/extract_templates.dart` followed by `git diff --exit-code`, and `tool/check_sources.dart`.
- A third job runs `dart pub get`, `dart analyze` and `dart test` on the lowest SDK that `pubspec.yaml` allows.
- `README.md`: add an English section at the top that describes the Dart CLI, and keep the Korean content and the `fma-example` block below it unchanged. pub.dev shows the root `README.md` of a package at the root, so the full English rewrite (follow-up project 3) must land before the first publish.
- `AGENTS.md`: commands and preconditions of the Dart package.

Check: CI passes on the PR; `pinact` reports no unpinned action.

## Correction, 2026-11-29: bugfix templates in step 2

Step 2 said the script fails when a bugfix tag's template differs from its `X.Y.0`.
The real tags make that rule fail on every run: `3.16.6` to `3.16.9` change the commented `# platform :ios` line of `Podfile-ios-objc` and `Podfile-ios-swift` from `'11.0'` to `'12.0'`.
So the script ships such a template too, and prints each one ("Bugfix release with its own template: ..."); no distinct template is lost, and bugfix releases whose templates equal `X.Y.0` are still skipped.
The bugfix check applies only from 1.17.0. Before that, `v`-prefixed numbers counted dev builds (88 of the 92 differing bugfix-shaped tags were from that range), so a higher patch number there is not a bugfix release.
First run: 215 tags read, 42 distinct templates written.

## Correction, 2026-11-29: drift lines still go through the rules (step 3)

The design says lines that occur in another shipped template are template drift with no action.
The real templates break that: `use_modular_headers!` and `target.build_configurations.each do |config|` are in early templates (`v0.1.0` and later), so a hand edit with that text would get no action.
So the matcher labels such lines `drift`, but every line that the closest template lacks (`TemplateMatch.changed`) goes through the rules; `drift` only selects the fallback "template difference, no action" when no rule matches.

The same check corrected the survey in the design table: the macOS template from `3.10.0` to `3.27.0` contains `platform :osx, '10.14'` and `use_modular_headers!`, and the iOS templates of that range contain `use_modular_headers!` too.
The "Seen in" counts of the design table came from a diff against the `3.35.0` template only, so several of the 6 `use_modular_headers!` lines were template lines, not hand edits.

## Correction, 2026-11-29: scheme migration test at 3.50.0 (step 6)

Step 6 asked to confirm the scheme migration logic at tag `3.50.0` before writing the check.
It differs from `3.35.0`: `_isSchemeMigrated` no longer looks for the title `Run Prepare Flutter Framework Script`; it returns true when the scheme contains `xcode_backend.sh` or `macos_assemble.sh`.
The migration still reads one scheme only (`projectInfo.schemeFor(_buildInfo)`), and the pre-action it adds still has that title and runs `xcode_backend.sh prepare` (iOS) or `macos_assemble.sh prepare` (macOS).
So the flavor scheme check uses the `3.50.0` test, and the design's "Flavor schemes" section, which quotes the `3.35.0` test, is superseded on this point.

## Correction, 2026-11-29: scheme and deployment target checks after review

A cross-review of the branch found five cases where the tool would give a wrong or unsupported action; all are fixed with tests.

- The scheme check runs at every stage. The design ran it only when SwiftPM had started or the `Podfile` had a flavor map, which missed flavors whose configurations the `Podfile` does not map.
- Only schemes that build the Runner target get a Flutter command. Flutter's migration copies the Runner `BuildableReference` from the scheme (`_migrateScheme` at `3.50.0`), so a scheme that builds only an app extension is listed as not checked.
- A scheme counts as migrated only when a build pre-action runs `xcode_backend.sh prepare` (or `macos_assemble.sh prepare`). Flutter itself counts any occurrence of the script name, so a scheme that names it elsewhere gets `needs check`: a Flutter command would skip it.
- `pod('Name')` counts as a pod like `pod 'Name'`.
- The Runner deployment target is resolved as Xcode does: target settings, the target's base `.xcconfig` with its `#include` files, project settings, the project's base `.xcconfig`; `$(inherited)` passes to the next level. A missing `.xcconfig`, a conditional setting, or any value that is not a version number gives `needs check` instead of being compared as 0.
- A pre-action counts only when its decoded script calls the backend script with `prepare` as its argument; the two words in separate commands do not count.
- Scheme attributes match with or without spaces around `=`. Whether a scheme builds Runner follows Flutter's own test: a `BuildableReference` with the Runner id anywhere in the scheme (`_migrateScheme` at `3.50.0`), not only in `BuildActionEntries`.

Flutter's manual migration steps say "The following steps must be completed for each flavor." (the include file `migrate-ios-project-manually.md`), which is now a source of the scheme findings.

## Out of this plan

- Publishing to pub.dev (read the Flutter brand guidelines first; ask before publishing). The first version is published by hand with `dart pub publish`; automated publishing over OIDC with tag pattern `v{{version}}` is set up in the pub.dev admin page after that.
- Porting `fma audit` and rewriting the root README in English (follow-up projects 2 and 3 in the design).

## Risks

- A `Podfile` written in an unusual Ruby style may defeat the line reader. Such lines become `needs check`, never a wrong action.
- Xcode builds in step 8 are the slowest part and depend on the machine's load.
- The SwiftPM migration logic can change in a later Flutter release; step 6 pins the tag the rules were verified against.
