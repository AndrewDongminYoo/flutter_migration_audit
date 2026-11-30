import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/rules.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';
import 'package:test/test.dart';

import '../../tool/src/evidence_specs.dart';

void main() {
  final specs = EvidenceSpecs.read();

  for (final release in targetReleases()) {
    test('the spec file requests the specs of allSpecs for ${release.snapshotId}', () {
      expect(specs.keysFor(release.snapshotId), allSpecs(release));
    });
  }

  test('the spec file names no other target', () {
    final targets = {for (final r in targetReleases()) r.snapshotId};
    for (final spec in specs.specs.values) {
      expect(targets.containsAll(spec.targets), isTrue, reason: spec.key);
    }
  });

  test('the absent pairs equal edgeToEdgeNoEvidence', () {
    expect(specs.expectedAbsent, edgeToEdgeNoEvidence);
  });

  test('a later correction reads the latest docs, any other spec the target docs', () {
    expect(specs.specs['opt_out_night']!.requiredSnapshot('flutter-3.27'), latestSnapshot);
    expect(specs.specs['target_default']!.requiredSnapshot('flutter-3.27'), 'flutter-3.27');
  });

  test('every spec with evidence has a record, and every record a spec', () {
    for (final release in targetReleases()) {
      final target = release.snapshotId;
      final absent = specs.expectedAbsent[target] ?? const <String>[];
      final withEvidence = [
        for (final key in specs.keysFor(target))
          if (!absent.contains(key)) key,
      ];
      expect(edgeToEdgeEvidence[target]!.keys, unorderedEquals(withEvidence), reason: target);
      for (final MapEntry(key: key, value: evidence) in edgeToEdgeEvidence[target]!.entries) {
        expect(evidence.laterCorrection, specs.specs[key]!.laterCorrectionAt(target), reason: '$target $key');
        expect(evidence.snapshotId, specs.specs[key]!.requiredSnapshot(target), reason: '$target $key');
      }
    }
  });
}
