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
dart run tool/extract_evidence.dart --check-website   # compare the website records of the evidence file with the pinned docs

trunk fmt                                  # dart format, prettier, taplo
trunk check                                # dart analyze, markdownlint, yamllint, cspell, and others
```

`trunk fmt` and `trunk check` are the gate before a commit.
CI (`.github/workflows/ci.yml`) does not run trunk.
CI runs analyze, format, tests, the two generators followed by `git diff --exit-code -- lib/src/data`, the source check, and `dart pub publish --dry-run`, and a second job analyzes and tests on the lowest SDK that `pubspec.yaml` allows.

Dart rules to keep:

- `lib/src/data/podfile_templates.g.dart` and `lib/src/data/sources.g.dart` are generated; change the generator or `tool/sources.yaml`, not the output.
- `tool/extract_templates.dart` reads tags up to `newestTag` only, so a new Flutter release does not break CI. To support a newer release, re-verify the rules against its sources, then raise `newestTag` and `rulesVerifiedAgainst` (`lib/src/audit/audit.dart`) in the same change.
- Every rule cites source ids from `tool/sources.yaml`. A rule without a quotable source gives `needs check` and no action.
  The edge-to-edge rules (`lib/src/edge_to_edge/rules.dart`) cite spec keys of the evidence in `lib/src/data/edge_to_edge_evidence.g.dart` instead. A spec key without evidence for the target release (listed in `edgeToEdgeNoEvidence`, or absent) gives `needs check`.
- `test/goldens/` holds the CLI output byte for byte; trunk's prettier skips it on purpose.

## Architecture of the edge-to-edge audit

`flutter_migration_audit edge-to-edge` (`lib/src/cli.dart`) runs these steps:

1. `signals.dart` finds the inputs below the app directory (`discover`) and reads clues from them (`build.gradle(.kts)`, `AndroidManifest.xml`, `res/values*/styles.xml`, Dart). Each clue keeps its file and line. The reader also records which inputs are missing, and `qualifiers.dart` resolves Android resource qualifiers for the opt-out style (see [docs/resource-qualifiers.md](docs/resource-qualifiers.md)).
2. `versions.dart` maps a Flutter version to a docs snapshot and to the default `targetSdk`. Two ranges are supported: 3.24.x → 3.27.x (`targetSdk` 34 → 35) and 3.32.x → 3.35.x (35 → 36).
3. `rules.dart` gives each rule a verdict: `affected`, `not affected`, or `needs check`. Each rule names its evidence with a spec key. A target whose default `targetSdk` is 36 uses `Android16Auditor` instead: there the apps that change are the ones whose style on an Android 16 device, in any modeled configuration such as `values-night`, opts out. `allSpecs(release)` lists every spec key a target can request.
4. `evidenceFor` looks the spec key up in `edgeToEdgeEvidence` for the target snapshot. If there is no evidence, the rule drops to `needs check`.
5. `report.dart` renders text or JSON.

Invariants:

- Each quote comes from the docs snapshot of the target release. A quote marked `laterCorrection` comes from a later docs revision that fixes an omission in the target revision, and the report labels it.
- The tool is read-only. It never writes to the app it audits.

The Dart readers and rules are a port of a Python tool that was removed in #76. They keep its results, including the behavior of Python's string and path operations (`python_text.dart`); the replay tests below hold this.

## Frozen data

No generator or recorder in the repository writes these files yet. Do not regenerate them, and change them by hand only with a pinned source.

- `lib/src/data/edge_to_edge_evidence.g.dart` holds the quote of every spec key for each target release, and `edgeToEdgeNoEvidence` lists the pairs that have no evidence on purpose. The removed Python tool extracted it from a docs corpus. To support a newer Flutter release, first finish the Dart evidence generator; see [docs/specs/2026-11-30-edge-to-edge-dart-port-design.md](docs/specs/2026-11-30-edge-to-edge-dart-port-design.md). Trunk's cspell skips the file.
  The generator `tool/extract_evidence.dart` is in progress (#81). It reads the specs from `tool/edge_to_edge_specs.yaml` and the flutter/website docs at the pinned commits from `data/raw/website.git`, a bare partial clone that it makes if it is missing. `--check-website` compares every record that its `pinned`, `url`, or `revision` marks as a flutter/website doc with the docs, and exits 1 on a difference, including when those three fields disagree; `test/tool/website_evidence_test.dart` does the same and skips without the clone. CI does not make the clone yet, so the test skips there and the check runs only locally until the CI step of #81 lands. The API docs come next. Until then the generator does not write the file.
- `data/manifest/*.jsonl` and `data/manifest/snapshots.json` record the commits, release tags, and pages of that corpus. They are the provenance of the quotes. The CLI does not read them; `tool/extract_evidence.dart` does.
- `test/data/edge_to_edge_signals_parity.json` records inputs and results of the Python readers per Python test. `test/edge_to_edge/signals_parity_test.dart` replays them through `lib/src/edge_to_edge/`. Trunk's prettier and cspell skip the file.
- `test/data/edge_to_edge_rules_parity.json` records the Python audits per Python test, and an audit of both samples for each supported range: the versions, the inputs, and per finding the key, the verdict, the cited spec keys, the missing evidence, and the clue locations. `test/edge_to_edge/rules_parity_test.dart` replays them through `lib/src/edge_to_edge/rules.dart`, and `test/cli_test.dart` compares the CLI verdicts for the samples with them. Trunk's prettier and cspell skip the file.

A change to the readers or the rules that changes a replayed result is a change of behavior. Either keep the recorded result, or change the recording by hand and say why in the change.

## README example

The README block between `<!-- fma-example:start -->` and `<!-- fma-example:end -->` is the text output of `flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input samples/player_default`, the same as `test/goldens/edge_to_edge_player_default_3.24.5-3.27.1.txt`.
`test/readme_example_test.dart` checks the block against that golden, and checks that `README.md` and `README.ko.md` hold the same block.
When you change the output of a rule or of `report.dart`, rewrite the goldens and update that block in both READMEs.

## Conventions

- The existing docs under `docs/` other than the English ones below are in Korean on purpose. Do not translate them.
- `README.md` is in English, because pub.dev shows it as the package page. `README.ko.md` is the Korean version of the same content; when you change one, change the other. The `fma-example` block is CLI output, so it is in English in both.
- The Dart CLI `flutter_migration_audit` is in English: its report text and help, `docs/spm-check.md`, and the files under `docs/specs/` and `docs/plans/`.
- Issues and pull requests are in Korean.
- Code, comments, and commit messages are in English.
- The two apps in `samples/` differ only in `styles.xml`. Keep it that way, because the README compares their results.
- The cspell dictionary is `.cspell/project_terms.txt`. Keep it a flat list, sorted case-insensitively. `cspell@10.5` needs the trunk `node@22.18.0` runtime or later. On an older runtime, trunk reports no issues without checking any file.
