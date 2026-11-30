// Report branches that the sample goldens in test/goldens/ do not reach.
import 'dart:convert';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/doc_evidence.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/report.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/rules.dart';
import 'package:test/test.dart';

DocEvidence _evidence({String snapshotId = 'flutter-3.27', String revision = '3.27.0', bool later = false}) =>
    DocEvidence(
      specKey: 'spec',
      quote: 'A quote.',
      title: 'Title',
      heading: '',
      url: 'https://docs.flutter.dev/page',
      pinned: 'https://github.com/flutter/flutter/blob/0000000000000000000000000000000000000000/file.dart',
      snapshotId: snapshotId,
      revision: revision,
      laterCorrection: later,
    );

void main() {
  test('the source label names the snapshot, the repository, and a later correction', () {
    expect(sourceLabel(_evidence()), 'Flutter 3.27 docs (flutter/flutter 3.27.0)');
    expect(
      sourceLabel(_evidence(snapshotId: 'latest', revision: 'a0b75bedb9557c5b71c81d8482a3073c05a0b7f3', later: true)),
      'current docs (flutter/website a0b75bedb9) · corrected after the target release',
    );
  });

  test('missing evidence, a check, notes, and no inputs are reported', () {
    final finding = EdgeToEdgeFinding(
      key: 'overlay_colors',
      title: 'System bar colors',
      verdict: Verdict.needsCheck,
      reason: 'No evidence.',
      clues: [],
      tests: [],
      check: 'Check the colors on a device.',
    )..missingEvidence.add('overlay_color_edge');
    final report = EdgeToEdgeReport('3.24.5', '3.27.1', [], [finding], ['A note.']);

    final text = toText(report, appDir: 'app');
    expect(text, contains('Inputs: (none)\n'));
    expect(text, contains('Summary: 0 affected, 1 needs check, 0 not affected\n'));
    expect(text, contains('[needs check] System bar colors\n  No evidence.\n'));
    expect(text, contains('  Missing evidence: overlay_color_edge\n  Check: Check the colors on a device.\n'));
    expect(text, endsWith('\nNote: A note.\n'));
    expect(text, isNot(contains('Doc evidence')));

    final json = jsonDecode(toJson(report, appDir: 'app')) as Map<String, Object?>;
    final f = (json['findings']! as List<Object?>).single! as Map<String, Object?>;
    expect(f['missingEvidence'], ['overlay_color_edge']);
    expect(f['check'], 'Check the colors on a device.');
    expect(json['notes'], ['A note.']);
    expect(json['inputs'], isEmpty);
    expect(json['summary'], {'affected': 0, 'not affected': 0, 'needs check': 1});
  });

  test('findings are ordered affected, needs check, not affected, keeping their order within a verdict', () {
    EdgeToEdgeFinding finding(String key, Verdict v) =>
        EdgeToEdgeFinding(key: key, title: key, verdict: v, reason: '', clues: [], tests: []);
    final report = EdgeToEdgeReport('3.24.5', '3.27.1', [], [
      finding('a', Verdict.notAffected),
      finding('b', Verdict.needsCheck),
      finding('c', Verdict.affected),
      finding('d', Verdict.affected),
    ], []);
    final json = jsonDecode(toJson(report, appDir: 'app')) as Map<String, Object?>;
    expect([for (final f in (json['findings']! as List<Object?>).cast<Map<String, Object?>>()) f['key']],
        ['c', 'd', 'b', 'a']);
  });
}
