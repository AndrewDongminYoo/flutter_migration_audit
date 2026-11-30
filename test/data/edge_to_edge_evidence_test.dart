import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:test/test.dart';

void main() {
  test('every target release has evidence', () {
    expect(edgeToEdgeEvidence.keys, containsAll(<String>['flutter-3.27', 'flutter-3.35']));
    expect(edgeToEdgeNoEvidence.keys.toSet(), edgeToEdgeEvidence.keys.toSet());
  });

  test('every quote is pinned to the revision of its snapshot', () {
    for (final MapEntry(key: target, value: specs) in edgeToEdgeEvidence.entries) {
      for (final MapEntry(key: key, value: evidence) in specs.entries) {
        final where = '$target $key';
        expect(evidence.specKey, key, reason: where);
        expect(evidence.quote, isNotEmpty, reason: where);
        expect(evidence.pinned, startsWith('https://github.com/flutter/'), reason: where);
        // An API doc revision is a release tag, so the URL pins the tag's commit.
        expect(evidence.pinned, matches(RegExp('/blob/[0-9a-f]{40}/')), reason: where);
        if (RegExp(r'^[0-9a-f]{40}$').hasMatch(evidence.revision)) {
          expect(evidence.pinned, contains('/blob/${evidence.revision}/'), reason: where);
        }
        expect(evidence.laterCorrection, evidence.snapshotId == 'latest', reason: where);
        expect(evidence.laterCorrection || evidence.snapshotId == target, isTrue, reason: where);
        expect(edgeToEdgeNoEvidence[target], isNot(contains(key)), reason: where);
      }
    }
  });
}
