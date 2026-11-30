# Edge-to-edge audit in Dart: design

Status: approved, 2026-11-30.
Issues: #63 (parent), #64 (this design), #65 (the evidence generator).
The CLI restructure and the rule port land with #66.

## Intent

The Python `fma audit` finds what a Flutter upgrade changes for Android system bars and edge-to-edge.
It finds its evidence at run time: a retriever proposes doc sections from a versioned corpus, and `fma.evidence.accept` keeps only a section from the required docs snapshot that contains the required sentence.
The Dart CLI `flutter_migration_audit` will run the same audit without the corpus, the embedding index, or Python.
For that, the evidence is extracted once, when a release is prepared, and committed as Dart code.

## Decisions

- **CLI shape: subcommands.** The audits become `flutter_migration_audit spm --input <app>` and `flutter_migration_audit edge-to-edge --from <v> --to <v> --input <app>`.
- **Version range: `--from` and `--to` are both required**, as in `fma audit`. The supported ranges are those of `fma.versions.SUPPORTED_RANGES`: 3.24.x to 3.27.x and 3.32.x to 3.35.x.
- **Report language: English**, as in the existing Dart CLI. The Korean verdicts and the Korean source labels of the Python report are not ported.
- **Implementation: pure Dart.** At run time the audit reads the generated evidence and the app's files. It needs no retrieval and no corpus, so it needs no native part.

## Evidence generator

`scripts/extract_evidence.py` writes `lib/src/data/edge_to_edge_evidence.g.dart`.
It runs after `scripts/fetch_snapshots.py` and `scripts/fetch_api_docs.py`, because it reads their corpus.

For each target release in `fma.versions.target_releases()`, the script walks `fma.rules.all_specs(target)`.
For each spec, it scans every chunk of the required snapshot (`fma.evidence.required_snapshot`) that has one of the spec's kinds, and keeps the chunks that `fma.evidence.accept` accepts.
It does not rank candidates, so the output depends only on the pinned corpus and not on a retriever.
Exactly one chunk must match.
A spec that matches more than one chunk makes the script fail, so that the scan and the audit's first accepted candidate cannot disagree.

Each record holds:

- the quote, from `fma.evidence.quote_for`, as the Python report prints it;
- the doc title, the section heading, and the page URL for readers;
- the pinned URL of the source file:
  - a website doc: `https://github.com/flutter/website/blob/<commit>/<path>`, where the path is the one the commit has (`src/content/` or `sites/docs/src/content/`), read from the clone in `data/raw/website.git`;
  - an API doc: `https://github.com/flutter/flutter/blob/<commit>/<source_path>`, the Dart file whose doc comments the API doc is built from, where the commit is the one the release tag points to, read from the clone in `data/raw/flutter.git`;
- the snapshot id, the revision (website commit or release tag), and whether the quote is a later correction (`snapshot="later_correction"`).

The output is keyed by the target snapshot id and then by the spec key, because the same spec gives a different quote for each target.

### Specs without evidence

Some (target, spec) pairs have no evidence, on purpose.
They are listed in `EXPECTED_ABSENT` in the script and written to the Dart file as `edgeToEdgeNoEvidence`:

- `overlay_color_edge` at 3.27 and at 3.35: a probe. The docs do not say how overlay colors behave under edge-to-edge, and the overlay color rule reports that.
- `mode_edgeToEdge` at 3.27 and `mode_ignored_edgeToEdge` at 3.35: `all_specs` lists a spec for each `SystemUiMode`, but the rules never request the one for `edgeToEdge`. An app that sets `edgeToEdge` cites `already_migrated`.

The script fails when any other spec matches no chunk, and when a pair in `EXPECTED_ABSENT` matches one, so the list cannot go stale.

### Checks

- `tests/test_extract_evidence.py`: each record is accepted by `fma.evidence.accept`, and `fma.evidence.resolve` with the BM25 index gives the same quote, heading, URL, snapshot, and revision. Each absent pair resolves to nothing. The committed Dart file has the same tokens as the rendered output; the test ignores the layout and trailing commas, which `dart format` changes. A spec with a sentence that is not in the docs makes the script fail.
- `test/data/edge_to_edge_evidence_test.dart`: each quote is not empty, and its pinned URL contains a full commit hash, which is the revision for a website doc.
- CI, in the Python job after the corpus build:

  ```sh
  dart pub get
  uv run python scripts/extract_evidence.py
  dart format lib/src/data/edge_to_edge_evidence.g.dart
  git diff --exit-code -- lib/src/data
  ```

## Removing Python

The Python package stays until the Dart audit covers it.
The evidence generator for #65 is Python too, so the trunk configuration keeps its Python linters until then.

When the last Python file leaves the repository, the same change removes the Python linters and formatters from `.trunk/trunk.yaml`: `black`, `isort`, and `ruff` under `lint.enabled`.
It also removes their configurations, `.trunk/configs/ruff.toml` and `.trunk/configs/.isort.cfg`, and the tool names in the comments of the `trunk fmt` and `trunk check` lines in `AGENTS.md`.
The `python` runtime under `runtimes.enabled` stays while a remaining linter runs on it: `checkov` and `yamllint` are Python tools, and the trunk plugin runs the output parser of `trufflehog` with `runtime: python`.
The evidence generator is Python too, so that step also replaces it, or moves the corpus scan to a Dart tool.

### Correction (2026-11-30)

The first PR of #66 removes `black`, `isort`, and `ruff` and their two configurations from trunk before the Python files leave, and enables trunk's `dart` linter (`dart format` and `dart analyze`) in their place.
The remaining Python code is not linted or formatted by trunk from that change on.
The `python` runtime stays for the reason above.

### Correction (2026-11-30): Python removed without a Dart evidence generator

#76 removes the Python package, its tests, and the scripts, `scripts/extract_evidence.py` included, before a Dart tool scans the corpus.
`lib/src/data/edge_to_edge_evidence.g.dart` stays as committed and becomes frozen data that is kept by hand; its header says so.
CI no longer runs the corpus build, the evidence extraction, or the recording of the parity files, so the "Evidence generator" and "Checks" sections above describe the state before #76.
`test/data/edge_to_edge_evidence_test.dart` and the replay tests of the two frozen recordings stay as regression tests.
`data/manifest/` stays as the record of the commits and release tags that the quotes come from.
Supporting a Flutter release after 3.35 needs a Dart evidence generator, which is a follow-up issue.

### Correction (2026-11-30): the Dart evidence generator writes the evidence file

#81 adds the Dart generator `tool/extract_evidence.dart`, so the evidence file is generated again and is no longer frozen data.
The specs are in `tool/edge_to_edge_specs.yaml`.
The generator reads the flutter/website docs from a bare partial clone at the commits that `data/manifest/docs.jsonl` pins, and rebuilds the API docs from the `///` comments of flutter/flutter at the release tags that `data/manifest/api_docs.jsonl` pins, as `scripts/fetch_api_docs.py` did.
It reads the docs from git and not from a corpus on disk, so it needs no corpus build.
After `dart format`, its output equals the file that `scripts/extract_evidence.py` wrote, except for the header comment.
CI restores the two clones from a cache keyed on the manifests, runs the generator and `dart format` on every pull request, and fails on a diff in `lib/src/data`.

### Correction (2026-12-01): a third range, 3.32.x to 3.50.x

#88 decides to support the upgrade from 3.32.x to 3.50.x, and #90 adds it.
The default `targetSdk` is 36 in every release from 3.35.0 to 3.50.0, so the rules of the 3.32.x to 3.35.x range apply unchanged.
The evidence comes from a new snapshot, `flutter-3.50`, and not from `flutter-3.35`:

- The website docs are the pinned `latest` commit `a0b75be` (2026-11-25), which is after the 3.50.0 release (2026-11-11) and before the next release. `data/manifest/docs.jsonl` repeats the `latest` records with the snapshot id `flutter-3.50`.
- The API docs are rebuilt from the release tag `3.50.0`. Their records in `data/manifest/api_docs.jsonl` hold the values that `rebuildApiDocs` checks.

The spec file changes in two ways:

- `later_correction` is a list of targets instead of the value of `snapshot`. The Android 16 crash notice and the dark mode guidance are later corrections for 3.27 and 3.35, but they are in the 3.50 docs, so for 3.50 they are evidence from the target docs.
- `must_contain_at` gives, per target, the text that a reworded section must contain. The 3.50 docs say that the opt-out stops working on Android 16 in other words than the 3.35 docs.

The evidence of the other two targets, and the CLI output for their ranges, do not change.
A target between 3.35 and 3.50, such as 3.38, is still not accepted.

## Out of scope

- The CLI restructure into subcommands and the port of the rules (#66).
- Quotes from the generated file in `tool/check_sources.dart`. The API doc quotes are rendered from doc comments and are not literal lines of the pinned Dart file.
