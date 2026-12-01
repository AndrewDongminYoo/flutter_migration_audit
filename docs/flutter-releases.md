# Supporting a new Flutter release

Both audits cover Flutter releases up to a fixed version.
A newer release does not break CI, so a watcher reports it.
This document tells how the watcher works and how to add a release to each audit.

## The watcher

`.github/workflows/watch-releases.yml` runs `tool/check_releases.dart` every Monday and on demand.
The tool compares three things with what the repository covers:

- Flutter release tags after `newestTag` in `tool/extract_templates.dart`. The `spm` rules are not verified against them.
- Flutter minor releases after the newest `edge-to-edge` target in `lib/src/edge_to_edge/versions.dart`, with the default `targetSdk` of each.
- The latest `pana` version on pub.dev, against the version that `.github/workflows/ci.yml` pins.

When one of them is new, the workflow opens the issue "Flutter 또는 pana의 새 릴리스 반영하기", or updates the body of the open one.
Close the issue after the releases are added.
When the tool cannot read a source, the run fails.

GitHub turns off a scheduled workflow after 60 days without activity in the repository.
Then run the workflow by hand from the Actions tab.

To run the check locally:

```sh
dart run tool/check_releases.dart
dart run tool/check_releases.dart --as-of 3.44.0 --output report.md   # try the report: treat 3.44.0 as the newest covered release
```

## Add a release to `spm`

1. Re-verify the rules in `lib/src/audit/` against the sources of the new release.
2. In one change, raise `newestTag` in `tool/extract_templates.dart` and `rulesVerifiedAgainst` in `lib/src/audit/audit.dart`.
3. Run `dart run tool/extract_templates.dart`.
   A new Podfile template shows in the diff of `lib/src/data/podfile_templates.g.dart`.
4. Run `dart run tool/check_sources.dart` and `dart test`.
   If the report output changes, rewrite the goldens with `UPDATE_GOLDENS=1 dart test test/cli_test.dart`.
5. Update the versions that `README.md` and `README.ko.md` name: the newest template and "Rules verified against".

## Add a target release to `edge-to-edge`

The evidence for a target comes only from the docs of that target release.
The 3.50 target (#91) followed these steps.

1. Read the default `targetSdk` of the new release.
   It is `targetSdkVersion` in `packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt` at the release tag.
   Up to 3.29 it is in `packages/flutter_tools/gradle/src/main/groovy/flutter.groovy`.
   Decide which supported range the release belongs to by the change of the default `targetSdk`.
   A release that changes it in a new way needs new rules, not only new evidence.
2. Choose the flutter/website commit of the release period.
   The period starts at the release and ends at the next minor release.
3. Add the snapshot to `data/manifest/snapshots.json`.
   - `released`: the time of the arm64 macOS archive of the `X.Y.0` release in `https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json`, as for the other snapshots.
   - `window_closes`: the release of the next minor, or `null` if there is none yet.
   - `commit`, `commit_date`, `doc_count`: from the chosen commit and its docs.
     The generator checks that each record of `docs.jsonl` has the commit of its snapshot in this file.
4. Add the website records to `data/manifest/docs.jsonl`.
   If records of the same commit exist under another snapshot id, copy them and change only `snapshot_id` and the `doc_id` prefix.
   Keep the line format of the file (`", "` and `": "` separators), and do not rewrite the lines with `jq`.
   Compare the copy with the source records with `jq`: all other fields must be equal.
5. Add the API doc records of the `X.Y.0` tag to `data/manifest/api_docs.jsonl`.
   Compute `members`, `chars`, `sha256`, and `unresolved_macros` with `parseDecls` and `renderApiDoc` of `tool/src/api_docs.dart`, as `rebuildApiDocs` does.
   Before you trust the script, make it reproduce the records of an existing snapshot byte for byte.
6. Edit `tool/edge_to_edge_specs.yaml`.
   - Add the snapshot to `targets` of each spec that the rules request for the same default `targetSdk`.
   - Add its `expected_absent` list.
   - If the docs of the new target say the same thing in other words, give the text in `must_contain_at`.
   - Do not add the new target to `later_correction` when its docs already hold the text.
7. Add the release and the range to `releases` and `supportedRanges` in `lib/src/edge_to_edge/versions.dart`.
   Add the tag to the source comment of `defaultTargetSdk`.
8. Run `dart run tool/extract_evidence.dart`, then `dart format lib/src/data/edge_to_edge_evidence.g.dart`.
   The diff of the evidence file must only add the new snapshot.
   Existing goldens must not change.
   Run `dart run tool/extract_evidence.dart --check-website`.
9. Add goldens for both samples in `test/cli_test.dart`.
   A new range has no Python parity recording.
   Compare its verdicts with a recorded range that has the same `targetSdk` change.
   Update the range strings in `test/edge_to_edge/versions_test.dart`.
   Look for release numbers in rule text with `rg "Flutter 3\." lib`.
10. Update the CLI help in `lib/src/cli.dart`, the ranges and examples in both READMEs, `CHANGELOG.md`, the architecture section of `AGENTS.md`, the docs under `docs/` that name ranges, and a dated correction in the design spec.
    If an emulator did not check the new range, say so.

## Raise the pinned `pana` version

1. Run `dart pub global activate pana <version>`, then `dart pub global run pana --no-warning --exit-code-threshold 0 .`
2. If the package keeps 160/160, change the version in `.github/workflows/ci.yml` and in the commands of `AGENTS.md`.
3. If it loses points, fix the cause in the same change, or keep the old version and say why in the issue.
