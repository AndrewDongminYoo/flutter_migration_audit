import 'package:test/test.dart';

import '../../tool/src/release_tags.dart';
import '../../tool/src/release_watch.dart';

List<ReleaseTag> _tags(List<String> names) => [for (final n in names) ReleaseTag.tryParse(n)].nonNulls.toList();

void main() {
  test('no finding when nothing is newer than what the audits cover', () {
    final updates = findUpdates(
      tags: _tags(['3.47.0', '3.50.0', '3.50.1', '3.51.0-0.1.pre']),
      newestTag: '3.50.1',
      newestTarget: (3, 50),
      panaPinned: '0.23.19',
      panaLatest: '0.23.19',
    );
    expect(updates.isEmpty, isTrue);
  });

  test('a bugfix release is new for spm but not for edge-to-edge', () {
    final updates = findUpdates(
      tags: _tags(['3.50.1', '3.50.2']),
      newestTag: '3.50.1',
      newestTarget: (3, 50),
      panaPinned: '0.23.19',
      panaLatest: '0.23.19',
    );
    expect(updates.spmTags.map((t) => t.name), ['3.50.2']);
    expect(updates.edgeToEdgeMinors, isEmpty);
  });

  test('a new minor release is new for both audits, once per minor', () {
    final updates = findUpdates(
      tags: _tags(['3.50.1', '3.53.0', '3.53.1', 'v3.53.2']),
      newestTag: '3.50.1',
      newestTarget: (3, 50),
      panaPinned: '0.23.19',
      panaLatest: '0.23.19',
    );
    expect(updates.spmTags.map((t) => t.name), ['3.53.0', '3.53.1', 'v3.53.2']);
    expect(updates.edgeToEdgeMinors.map((t) => t.name), ['3.53.0']);
  });

  test('a newer pana release is a finding, an older or equal one is not', () {
    UpdateReport pana(String latest) => findUpdates(
          tags: const [],
          newestTag: '3.50.1',
          newestTarget: (3, 50),
          panaPinned: '0.23.19',
          panaLatest: latest,
        );
    expect(pana('0.23.20').panaUpdate, '0.23.20');
    expect(pana('0.24.0').panaUpdate, '0.24.0');
    expect(pana('0.23.19').panaUpdate, isNull);
    expect(pana('0.23.3').panaUpdate, isNull);
  });

  test('the pinned pana version is read from the CI workflow', () {
    expect(pinnedPana('      - name: Install pana\n        run: dart pub global activate pana 0.23.19\n'), '0.23.19');
    expect(() => pinnedPana('run: dart pub global activate pana\n'), throwsFormatException);
  });

  test('the default targetSdk is read from FlutterExtension.kt', () {
    expect(defaultTargetSdk('    val compileSdkVersion: Int = 36\n    val targetSdkVersion: Int = 37\n'), 37);
    expect(defaultTargetSdk('no such line'), isNull);
  });
}
