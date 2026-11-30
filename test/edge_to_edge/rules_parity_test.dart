// Replays the recorded Python audits through the Dart rules and compares the
// structured results: the verdicts, the cited spec keys, the missing evidence,
// and the clue locations. The recording is frozen: the Python recorder was
// removed in #76, so it cannot be recorded again. See AGENTS.md.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/rules.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/signals.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';
import 'package:test/test.dart';

const recording = 'test/data/edge_to_edge_rules_parity.json';

/// The recorded Python tests (keys of the recording) that made at least one
/// audit call the recorder could not replay. The recording still holds the
/// other audit calls of these tests, and this file replays them as usual.
const excluded = {
  'tests/test_rules.py::test_missing_evidence_downgrades_verdict',
  'tests/test_signals.py::test_report_text_follows_the_target_release',
};

const _verdicts = {
  'affected': Verdict.affected,
  'not_affected': Verdict.notAffected,
  'needs_check': Verdict.needsCheck,
};

typedef Json = Map<String, Object?>;

void main() {
  final data = jsonDecode(File(recording).readAsStringSync()) as Json;
  final tests = (data['tests']! as Json).cast<String, Json>();

  test('the exclusion list is the expected one', () {
    expect((data['excluded']! as Json).keys.toSet(), excluded);
  });

  test('both samples are recorded for both ranges', () {
    for (final sample in ['samples/player_default', 'samples/player_opt_out']) {
      final audits = (tests[sample]!['audits']! as List<Object?>).cast<Json>();
      expect([for (final a in audits) (a['current'], a['target'])], [('3.24.5', '3.27.1'), ('3.32.5', '3.35.1')]);
    }
  });

  test('every spec of a target release has evidence or is listed as absent', () {
    for (final release in targetReleases()) {
      final have = edgeToEdgeEvidence[release.snapshotId]!.keys.toSet();
      final absent = edgeToEdgeNoEvidence[release.snapshotId]!.toSet();
      expect({...have, ...absent}, allSpecs(release).toSet(), reason: release.snapshotId);
    }
  });

  for (final MapEntry(key: nodeid, value: entry) in tests.entries) {
    final audits = (entry['audits']! as List<Object?>).cast<Json>();
    group(nodeid, () {
      for (var i = 0; i < audits.length; i++) {
        test('audit $i', () => _replay(audits[i]));
      }
    });
  }
}

void _replay(Json record) {
  final recorded = record['inputs']! as Json;
  final inputs = appInputsFromJson(recorded);
  expect(inputs.toJson(), equals(recorded), reason: 'the inputs rebuild exactly');
  final report = audit(
    record['current']! as String,
    record['target']! as String,
    inputs,
    maxConfigs: record['max_configs']! as int,
  );
  final findings = [
    for (final f in report.findings)
      {
        'clues': [
          for (final c in f.clues) [c.file, c.line],
        ],
        'evidence': [
          for (final e in f.evidence) {'later_correction': e.laterCorrection, 'spec_key': e.specKey},
        ],
        'key': f.key,
        'missing_evidence': f.missingEvidence,
        'verdict': f.verdict,
      },
  ];
  final expected = [
    for (final f in (record['findings']! as List<Object?>).cast<Json>()) {...f, 'verdict': _verdicts[f['verdict']]},
  ];
  expect(findings, equals(expected));
  expect(report.notes, hasLength(record['notes']));
}

/// The [AppInputs] whose `toJson` is [json], the state the recorder writes.
AppInputs appInputsFromJson(Json json) {
  List<Json> list(String key) => (json[key]! as List<Object?>).cast<Json>();
  List<Clue> clues(String key) => [for (final c in list(key)) _clue(c)!];
  List<Named> namedList(String key) => [for (final t in json[key]! as List<Object?>) _named(t)!];
  final sdk = json['target_sdk'] as Json?;
  return AppInputs()
    ..files.addAll((json['files']! as List<Object?>).cast<String>())
    ..gradleProvided = json['gradle_provided']! as bool
    ..manifestProvided = json['manifest_provided']! as bool
    ..stylesProvided = json['styles_provided']! as bool
    ..dartProvided = json['dart_provided']! as bool
    ..targetSdk = sdk == null ? null : TargetSdk(sdk['raw']! as String, _clue(sdk['clue'])!)
    ..normalTheme = _named(json['normal_theme'])
    ..launchTheme = _named(json['launch_theme'])
    ..frameworkTheme = _named(json['framework_theme'])
    ..normalFramework = _named(json['normal_framework'])
    ..themeManifest = json['theme_manifest'] as String?
    ..otherThemes.addAll(namedList('other_themes'))
    ..ambiguousThemes = namedList('ambiguous_themes')
    ..mergeDirectives.addAll(clues('merge_directives'))
    ..variantStyles.addAll([for (final s in list('variant_styles')) _style(s)])
    ..styles.addAll([for (final s in list('styles')) _style(s)])
    ..uiModes.addAll(namedList('ui_modes'))
    ..safeAreas.addAll(clues('safe_areas'))
    ..appBars.addAll(clues('app_bars'))
    ..scaffolds.addAll(clues('scaffolds'))
    ..overlayColors.addAll(clues('overlay_colors'));
}

Named? _named(Object? json) {
  if (json == null) return null;
  final pair = json as List<Object?>;
  return (pair[0]! as String, _clue(pair[1])!);
}

Clue? _clue(Object? json) {
  if (json == null) return null;
  final m = json as Json;
  return Clue(m['file']! as String, m['line']! as int, m['text']! as String);
}

Style _style(Json m) => Style(
      name: m['name']! as String,
      qualifier: m['qualifier']! as String,
      optOut: _clue(m['opt_out']),
      clue: _clue(m['clue'])!,
      optOutValue: m['opt_out_value'] as bool?,
      optOutRaw: m['opt_out_raw'] as String?,
      parent: m['parent'] as String?,
    );
