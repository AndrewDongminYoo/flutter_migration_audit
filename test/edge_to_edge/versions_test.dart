import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';
import 'package:test/test.dart';

void main() {
  test('a supported range gives both releases', () {
    final (cur, tgt) = checkRange('3.24.5', '3.27.1');
    expect((cur.defaultTargetSdk, tgt.defaultTargetSdk), (34, 35));
    final (cur2, tgt2) = checkRange(' 3.32.5 ', '3.35.1');
    expect((cur2.defaultTargetSdk, tgt2.defaultTargetSdk), (35, 36));
    final (cur3, tgt3) = checkRange('3.32.5', '3.50.1');
    expect((cur3.defaultTargetSdk, tgt3.defaultTargetSdk, tgt3.snapshotId), (35, 36, 'flutter-3.50'));
  });

  test('a pre-release or build suffix keeps the minor release', () {
    expect(releaseFor('3.27.0-0.1.pre').snapshotId, 'flutter-3.27');
    expect(releaseFor('3.35.0+hotfix').snapshotId, 'flutter-3.35');
    expect(parseVersion('3.24'), (3, 24, 0));
  });

  test('an unsupported range is rejected with an English message', () {
    for (final (a, b) in [
      ('3.27.0', '3.24.0'),
      ('3.22.0', '3.27.0'),
      ('3.24.0', '3.29.0'),
      ('3.24.0', '3.35.0'),
      ('3.32.0', '3.38.0'),
      ('3.35.0', '3.50.0'),
      ('3.27.0', '3.50.0'),
      ('x', '3.27.0'),
    ]) {
      expect(() => checkRange(a, b), throwsA(isA<UnsupportedVersion>()), reason: '$a → $b');
    }
    expect(
      () => checkRange('3.24.0', '3.35.0'),
      throwsA(
        predicate(
          (e) =>
              '$e' ==
              'The audit covers only Flutter 3.24.x → 3.27.x, '
                  '3.32.x → 3.35.x, 3.32.x → 3.50.x. Input: 3.24.0 → 3.35.0.',
        ),
      ),
    );
    expect(
      () => releaseFor('3.22.0'),
      throwsA(
        predicate(
          (e) =>
              '$e' ==
              'No docs snapshot for Flutter 3.22.0. Supported versions: '
                  '3.24.x, 3.27.x, 3.32.x, 3.35.x, 3.50.x.',
        ),
      ),
    );
  });

  test('a version part beyond the int range is an unsupported release, as in Python', () {
    expect(
      () => checkRange('3.99999999999999999999.0', '3.27.0'),
      throwsA(
        predicate(
          (e) =>
              e is UnsupportedVersion &&
              '$e' ==
                  'No docs snapshot for Flutter 3.99999999999999999999.0. Supported versions: '
                      '3.24.x, 3.27.x, 3.32.x, 3.35.x, 3.50.x.',
        ),
      ),
    );
  });

  test('target releases and Android names', () {
    expect([for (final r in targetReleases()) r.label], ['Flutter 3.27', 'Flutter 3.35', 'Flutter 3.50']);
    expect(androidName(35), 'Android 15');
    expect(androidName(33), 'API 33');
  });
}
