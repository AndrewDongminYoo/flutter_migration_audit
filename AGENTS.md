# AGENTS.md

Guidance for coding agents in this repository.
For what the tool does and its scope, read [README.md](README.md).

## Commands

The Dart CLI `flutter_migration_audit` (`bin/`, `lib/`, `test/`, `tool/`):

```sh
dart pub get
dart analyze
dart format --set-exit-if-changed bin lib test tool
dart test                                  # unit and golden tests
UPDATE_GOLDENS=1 dart test test/cli_test.dart   # rewrite test/goldens/ after an intended output change
dart run bin/flutter_migration_audit.dart spm --input <app dir> [--json]
dart run bin/flutter_migration_audit.dart edge-to-edge --from 3.24.5 --to 3.27.1 --input <app dir> [--json]

dart run tool/extract_templates.dart       # rewrite lib/src/data/podfile_templates.g.dart from flutter/flutter tags
dart run tool/generate_sources.dart        # rewrite lib/src/data/sources.g.dart from tool/sources.yaml
dart run tool/check_sources.dart           # confirm every quote in tool/sources.yaml (network)
dart run tool/extract_evidence.dart        # rewrite lib/src/data/edge_to_edge_evidence.g.dart from the pinned docs (network on first run)
dart format lib/src/data/edge_to_edge_evidence.g.dart   # always after the line above
dart run tool/extract_evidence.dart --check-website   # compare the website records of the evidence file with the pinned docs, write nothing

dart run tool/check_releases.dart          # Flutter releases and a pana version newer than what the repository covers (network)
dart pub global activate pana 0.23.19      # the version that CI pins
dart pub global run pana --no-warning --exit-code-threshold 0 .   # the pub.dev score; fails below 160/160

trunk fmt                                  # dart format, prettier, taplo
trunk check                                # dart analyze, markdownlint, yamllint, cspell, and others
```

`trunk fmt` and `trunk check` are the gate before a commit.
CI (`.github/workflows/ci.yml`) does not run trunk.
CI restores the clones `data/raw/website.git` and `data/raw/flutter.git` from a cache keyed on `data/manifest/*.json*`, runs the evidence generator and `dart format` on its output, and saves the clones. It then runs analyze, format, tests, the other two generators followed by `git diff --exit-code -- lib/src/data`, the source check, and `dart pub publish --dry-run`. A second job analyzes and tests on the lowest SDK that `pubspec.yaml` allows, and a third scores the package with `pana` and fails on any lost point.

Dart rules to keep:

- `lib/src/data/*.g.dart` are generated; change the generator, `tool/sources.yaml`, `tool/edge_to_edge_specs.yaml`, or the manifests in `data/manifest/`, not the output.
- `tool/extract_evidence.dart` writes `lib/src/data/edge_to_edge_evidence.g.dart`: the quote of every spec key for each target release, and in `edgeToEdgeNoEvidence` the pairs that have no evidence on purpose. It reads the specs from `tool/edge_to_edge_specs.yaml`, the flutter/website docs at the commits that `data/manifest/docs.jsonl` pins from `data/raw/website.git`, and rebuilds the API docs of the snapshots that the specs read (records in `data/manifest/api_docs.jsonl`) from the `///` comments of flutter/flutter at the pinned release tags in `data/raw/flutter.git`. Both are bare partial clones; it makes a missing clone and fetches only the commits, tags, and blobs it misses. Each rebuilt API doc must match its manifest record (characters, members, unresolved macros, SHA-256). Each spec must match exactly one section and each `expected_absent` pair none; otherwise it writes nothing and exits 1. To support a newer Flutter release, see [docs/flutter-releases.md](docs/flutter-releases.md). Trunk's cspell skips the file.
  The generator does not import the file it writes, directly or through `lib/` (it reads the spec keys from `lib/src/edge_to_edge/spec_keys.dart`, not `rules.dart`), so it still runs when that file is missing or broken; `test/tool/evidence_generator_test.dart` holds this. `--check-website` runs `tool/check_website_evidence.dart`, which imports the file.
  `test/tool/evidence_file_test.dart` rebuilds the API docs of the snapshots that the specs read and every record, and `test/tool/website_evidence_test.dart` the website records; both skip without the clones. The API docs of the other snapshots in the manifest are not rebuilt or checked. In CI the generator rewrites the file before the tests run, so there the gate for the committed file is `git diff --exit-code -- lib/src/data`.
- `tool/extract_templates.dart` reads tags up to `newestTag` only, so a new Flutter release does not break CI. To support a newer release, re-verify the rules against its sources, then raise `newestTag` and `rulesVerifiedAgainst` (`lib/src/audit/audit.dart`) in the same change ([docs/flutter-releases.md](docs/flutter-releases.md)). `.github/workflows/watch-releases.yml` reports newer releases in an issue every week.
- Every rule cites source ids from `tool/sources.yaml`. A rule without a quotable source gives `needs check` and no action.
  The edge-to-edge rules (`lib/src/edge_to_edge/rules.dart`) cite spec keys of the evidence in `lib/src/data/edge_to_edge_evidence.g.dart` instead. A spec key without evidence for the target release (listed in `edgeToEdgeNoEvidence`, or absent) gives `needs check`.
- `test/goldens/` holds the CLI output byte for byte; trunk's prettier skips it on purpose.

## Architecture of the edge-to-edge audit

`flutter_migration_audit edge-to-edge` (`lib/src/cli.dart`) runs these steps:

1. `signals.dart` finds the inputs below the app directory (`discover`) and reads clues from them (`build.gradle(.kts)`, `AndroidManifest.xml`, `res/values*/styles.xml`, Dart). Each clue keeps its file and line. The reader also records which inputs are missing, and `qualifiers.dart` resolves Android resource qualifiers for the opt-out style (see [docs/resource-qualifiers.md](docs/resource-qualifiers.md)).
2. `versions.dart` maps a Flutter version to a docs snapshot and to the default `targetSdk`. Three ranges are supported: 3.24.x → 3.27.x (`targetSdk` 34 → 35), and 3.32.x → 3.35.x and 3.32.x → 3.50.x (35 → 36).
3. `rules.dart` gives each rule a verdict: `affected`, `not affected`, or `needs check`. Each rule names its evidence with a spec key. A target whose default `targetSdk` is 36 uses `Android16Auditor` instead: there the apps that change are the ones whose style on an Android 16 device, in any modeled configuration such as `values-night`, opts out. `allSpecs(release)` lists every spec key a target can request.
4. `evidenceFor` looks the spec key up in `edgeToEdgeEvidence` for the target snapshot. If there is no evidence, the rule drops to `needs check`.
5. `report.dart` renders text or JSON.

Invariants:

- Each quote comes from the docs snapshot of the target release. A quote marked `laterCorrection` comes from a later docs revision that fixes an omission in the target revision, and the report labels it.
- The tool is read-only. It never writes to the app it audits.

The Dart readers and rules are a port of a Python tool that was removed in #76. They keep its results, including the behavior of Python's string and path operations (`python_text.dart`); the replay tests below hold this.

## Frozen data

No generator or recorder in the repository writes these files yet. Do not regenerate them, and change them by hand only with a pinned source.

- `data/manifest/*.jsonl` and `data/manifest/snapshots.json` are the pins that `tool/extract_evidence.dart` reads: the commits, release tags, and pages of the docs, and for each doc its size. They are the provenance of the quotes. The removed Python fetch scripts wrote them. The CLI does not read them.
- `test/data/edge_to_edge_signals_parity.json` records inputs and results of the Python readers per Python test. `test/edge_to_edge/signals_parity_test.dart` replays them through `lib/src/edge_to_edge/`. Trunk's prettier and cspell skip the file.
- `test/data/edge_to_edge_rules_parity.json` records the Python audits per Python test, and an audit of both samples for each supported range: the versions, the inputs, and per finding the key, the verdict, the cited spec keys, the missing evidence, and the clue locations. `test/edge_to_edge/rules_parity_test.dart` replays them through `lib/src/edge_to_edge/rules.dart`, and `test/cli_test.dart` compares the CLI verdicts for the samples with them. Trunk's prettier and cspell skip the file.

A change to the readers or the rules that changes a replayed result is a change of behavior. Either keep the recorded result, or change the recording by hand and say why in the change.

## README example

The README block between `<!-- fma-example:start -->` and `<!-- fma-example:end -->` is the text output of `flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input samples/player_default`, the same as `test/goldens/edge_to_edge_player_default_3.24.5-3.27.1.txt`.
`test/readme_example_test.dart` checks the block against that golden, and checks that `README.md` and `README.ko.md` hold the same block.
When you change the output of a rule or of `report.dart`, rewrite the goldens and update that block in both READMEs.

## Releases

The package is on pub.dev under the publisher `donminzzi.kr`.
`.github/workflows/publish.yml` publishes it when a tag `v<version>` is pushed; pub.dev accepts the run through GitHub OIDC for the tag pattern `v{{version}}`.

1. In a pull request, raise `version` in `pubspec.yaml` and add its section to `CHANGELOG.md`. Merge it after CI passes, `pana` included.
2. Tag the merge commit on `main` and push the tag: `git tag -a v<version> -m "flutter_migration_audit <version>"`, then `git push origin refs/tags/v<version>`.
3. The workflow fails without publishing if the tagged commit is not on `main`, if the tag is not `v` plus the `pubspec.yaml` version, if the CI run that the push to `main` started for that commit has not passed, or if `dart pub publish --dry-run` fails. Push the tag after that CI run passes; if it was still running, run the workflow again.
4. After it passes, create the GitHub release from the tag with the `CHANGELOG.md` section as its notes.

## Conventions

- The existing docs under `docs/` other than the English ones below are in Korean on purpose. Do not translate them.
- `README.md` is in English, because pub.dev shows it as the package page. `README.ko.md` is the Korean version of the same content; when you change one, change the other. The `fma-example` block is CLI output, so it is in English in both.
- The Dart CLI `flutter_migration_audit` is in English: its report text and help, `docs/spm-check.md`, `docs/flutter-releases.md`, and the files under `docs/specs/` and `docs/plans/`. The issue that `tool/check_releases.dart` writes is in Korean, as the other issues are.
- Issues and pull requests are in Korean.
- Code, comments, and commit messages are in English.
- The two apps in `samples/` differ only in `styles.xml`. Keep it that way, because the README compares their results.
- The cspell dictionary is `.cspell/project_terms.txt`. Keep it a flat list, sorted case-insensitively. `cspell@10.5` needs the trunk `node@22.18.0` runtime or later. On an older runtime, trunk reports no issues without checking any file.
