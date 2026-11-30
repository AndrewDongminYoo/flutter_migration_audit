# AGENTS.md

Guidance for coding agents in this repository.
For what the tool does and its scope, read [README.md](README.md).

## Commands

```sh
uv sync                                   # install, including the dev group
uv run pytest                             # all tests
uv run pytest tests/test_rules.py         # one file
uv run pytest tests/test_signals.py::test_styles_opt_out_and_qualifier   # one test
uv run pytest -k opt_out                  # tests whose name matches
uv run pytest -rs                         # show why tests were skipped

uv run --python 3.12 scripts/fetch_snapshots.py   # build the docs corpus into data/raw/
uv run --python 3.12 scripts/fetch_api_docs.py    # build the API docs corpus into data/raw/
uv run fma index                                  # build the embedding index into data/index/
FMA_EMBED_THREADS=4 uv run fma index              # same result, fewer CPU threads

uv run fma audit --from 3.24.5 --to 3.27.1 --input samples/player_default
uv run scripts/compare_retrieval.py               # rewrite results/retrieval/
uv run python scripts/extract_evidence.py         # rewrite lib/src/data/edge_to_edge_evidence.g.dart from the corpus
FMA_RECORD_SIGNALS=1 uv run pytest -q              # rewrite test/data/edge_to_edge_signals_parity.json and edge_to_edge_rules_parity.json (needs the corpus and the index)

trunk fmt                                 # dart format, prettier, taplo
trunk check                               # dart analyze, markdownlint, yamllint, cspell, and others
```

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
```

`trunk fmt` and `trunk check` are the gate before a commit.
CI (`.github/workflows/ci.yml`) does not run trunk.
For Python, CI runs the corpus build, the evidence extraction followed by `dart format` and `git diff --exit-code -- lib/src/data`, the index build, `pytest` with `FMA_REQUIRE_EMBEDDING_INDEX=1`, and the signals and rules recording followed by `git diff --exit-code` on both recordings.
For Dart, CI runs analyze, format, tests, the two generators followed by `git diff --exit-code -- lib/src/data`, the source check, and `dart pub publish --dry-run`, and a second job analyzes and tests on the lowest SDK that `pubspec.yaml` allows.

Dart rules to keep:

- `lib/src/data/*.g.dart` are generated; change the generator or `tool/sources.yaml`, not the output.
- `tool/extract_templates.dart` reads tags up to `newestTag` only, so a new Flutter release does not break CI. To support a newer release, re-verify the rules against its sources, then raise `newestTag` and `rulesVerifiedAgainst` (`lib/src/audit/audit.dart`) in the same change.
- Every rule cites source ids from `tool/sources.yaml`. A rule without a quotable source gives `needs check` and no action.
  The edge-to-edge rules (`lib/src/edge_to_edge/rules.dart`) cite spec keys of the generated evidence in `lib/src/data/edge_to_edge_evidence.g.dart` instead. A spec key without evidence for the target release (listed in `edgeToEdgeNoEvidence`, or absent) gives `needs check`.
- `test/goldens/` holds the CLI output byte for byte; trunk's prettier skips it on purpose.

## Test preconditions

- `data/raw/` and `data/index/` are gitignored, so a fresh checkout has neither.
- Without the corpus, tests that use the `index` fixture (`tests/conftest.py`) skip.
- Without the embedding index, the embedding tests skip. With `FMA_REQUIRE_EMBEDDING_INDEX=1` they fail instead (`tests/test_retrievers.py`).
- Tests never build the index. A green run with skips does not cover the rules. Read the `-rs` output before you report a pass.
- `fma index` embeds about a third of the corpus and takes about 5 minutes on a laptop CPU.

## Architecture

The pipeline for `fma audit` (`src/fma/cli.py`):

1. `signals.py` reads clues from the user's snippets (`build.gradle(.kts)`, `AndroidManifest.xml`, `res/values*/styles.xml`, Dart). Each clue keeps its file and line. The reader also records which inputs are missing, and it resolves Android resource qualifiers for the opt-out style (see [docs/resource-qualifiers.md](docs/resource-qualifiers.md)).
2. `versions.py` maps a Flutter version to a docs snapshot and to the default `targetSdk`. Two ranges are supported: 3.24.x → 3.27.x (`targetSdk` 34 → 35) and 3.32.x → 3.35.x (35 → 36).
3. `rules.py` gives each rule a verdict: `영향 있음`, `영향 없음`, or `추가 확인 필요`. Each rule names its evidence with a `Spec` from the `E` table or from `mode_spec`. A target whose default `targetSdk` is 36 uses `Android16Auditor` and the `A16` table instead: there the apps that change are the ones whose style on an Android 16 device, in any modeled configuration such as `values-night`, opts out. `all_specs(release)` lists every spec a target can request.
4. `retrieval.py` selects the retriever that proposes candidates: `dense.py` (embedding, default) or the BM25 index in `corpus.py`.
5. `evidence.py` accepts a candidate only when it comes from the required snapshot and contains `must_contain` (and `heading`, if set). If no candidate passes, the rule drops to `추가 확인 필요`.
6. `report.py` renders text or JSON.

Invariants:

- The retriever changes only the order of candidates, not the verdicts. The version guard in `evidence.accept` decides what counts as evidence. `tests/test_retrievers.py` and `tests/test_version_guard.py` hold this.
- A spec uses `snapshot="later_correction"` only when a later docs revision fixes an omission in the target revision. The report labels that evidence.
- The CLI embedding index holds only the sections that some spec can request (`retrieval.cli_scope`). A new or changed spec changes that scope. The index is one file per snapshot (`retrieval.cli_index_files`), and each file name is a hash of the model and that snapshot's sections. After such a change, run `fma index` again; it rebuilds only the files whose sections changed.
- The tool is read-only. It never writes to the app it audits.

## Generated and committed files

- `data/manifest/*.jsonl` and `data/manifest/snapshots.json` come from the two fetch scripts. They pin commits and release tags. CI rebuilds them and fails on any diff, so change the scripts, not the manifests.
- `lib/src/data/edge_to_edge_evidence.g.dart` comes from `scripts/extract_evidence.py`. It holds the evidence of every spec in `all_specs` for each target release. A new or changed spec, or a new snapshot, changes it; run the script and `dart format` on the file again. The script fails when a spec matches no chunk or more than one, unless the spec is in `EXPECTED_ABSENT`, and it fails when a spec in `EXPECTED_ABSENT` matches. See [docs/specs/2026-11-30-edge-to-edge-dart-port-design.md](docs/specs/2026-11-30-edge-to-edge-dart-port-design.md).
- `test/data/edge_to_edge_signals_parity.json` comes from `tests/signals_recorder.py`. With `FMA_RECORD_SIGNALS=1`, pytest runs only the files in `RECORDED_FILES` and records the inputs and results of the `fma.signals` readers per test; `test/edge_to_edge/signals_parity_test.dart` replays them through the Dart port in `lib/src/edge_to_edge/`. A change to `signals.py` or to those tests changes it; record again, and change the Dart port to match. The recorder fails when a test fails or skips, when the run leaves out a test (for example with `-k`), when a test records nothing and is not in `EXCLUDED`, and when a test in `EXCLUDED` records something. Trunk's prettier and cspell skip the file.
- `test/data/edge_to_edge_rules_parity.json` comes from `tests/rules_recorder.py`, in the same `FMA_RECORD_SIGNALS=1` run. It records each top-level `fma.rules.audit` call per test, and an audit of both samples for each supported range: the versions, the `AppInputs` state, and per finding the key, the verdict, the cited spec keys, the missing evidence, and the clue locations. `test/edge_to_edge/rules_parity_test.dart` replays them through `lib/src/edge_to_edge/rules.dart`. A change to `rules.py`, `signals.py`, or those tests changes it; record again, and change the Dart port to match. A test whose audit cannot be replayed (a patched spec or release, or a test retriever) must be in `EXCLUDED`, and the recorder fails when a test in `EXCLUDED` makes no such call. Trunk's prettier and cspell skip the file.
- `results/retrieval/` comes from `scripts/compare_retrieval.py`. [docs/retrieval-comparison.md](docs/retrieval-comparison.md) quotes its numbers.
- The README block between `<!-- fma-example:start -->` and `<!-- fma-example:end -->` must match the real CLI output for `samples/player_default` (`tests/test_readme_example.py`). When you change the output of a rule or of `report.py`, update that block in both `README.md` and `README.ko.md`; the test checks that the two blocks are the same.

## Conventions

- The Python `fma` report text and CLI help, and the existing docs under `docs/` other than the English ones below, are in Korean on purpose. Do not translate them. The README's `fma-example` block is real `fma` output, so it stays in Korean too.
- `README.md` is in English, because pub.dev shows it as the package page. It names the Python tool's Korean verdicts as they appear in its output. `README.ko.md` is the Korean version of the same content; when you change one, change the other.
- The Dart CLI `flutter_migration_audit` is in English: its report text and help, `docs/spm-check.md`, and the files under `docs/specs/` and `docs/plans/`.
- Issues and pull requests are in Korean.
- Code, comments, and commit messages are in English.
- The two apps in `samples/` differ only in `styles.xml`. Keep it that way, because the README compares their results.
- The cspell dictionary is `.cspell/project_terms.txt`. Keep it a flat list, sorted case-insensitively. `cspell@10.5` needs the trunk `node@22.18.0` runtime or later. On an older runtime, trunk reports no issues without checking any file.
