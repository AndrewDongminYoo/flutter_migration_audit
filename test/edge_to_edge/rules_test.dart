// The needs-check drop when the target docs hold no evidence for a spec. No
// recorded Python audit takes this path, so the parity replay does not cover
// it (`test_missing_evidence_downgrades_verdict` is excluded there).
import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/rules.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/signals.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';
import 'package:test/test.dart';

const _ranges = [('3.24.5', '3.27.1'), ('3.32.5', '3.35.1')];

Auditor _auditor(String current, String target) {
  final (cur, tgt) = checkRange(current, target);
  return auditorClass(tgt)(cur, tgt, AppInputs());
}

void main() {
  test('the manual mode device test asks whether the bars show', () {
    // A device can ignore the request, so the bars showing is not the expected result.
    final text = modeTest('Android 16', 'manual');
    expect(text, contains('check whether the requested system bars show'));
    expect(text, isNot(contains('check that')));
  });

  for (final (current, target) in _ranges) {
    group('$current → $target', () {
      test('a spec with no evidence drops the verdict to needs check', () {
        final auditor = _auditor(current, target);
        final absent = edgeToEdgeNoEvidence[auditor.tgt.snapshotId]!;
        for (final verdict in [Verdict.affected, Verdict.notAffected]) {
          final f = auditor.add('k', 't', verdict, 'r', specs: [E.edgeDefault, absent.first]);
          expect(f.verdict, Verdict.needsCheck, reason: '$verdict');
          expect(f.missingEvidence, [absent.first]);
          expect(f.evidence, [evidenceFor(auditor.tgt, E.edgeDefault)]);
          expect(f.check, 'No doc evidence was found. Check the official docs before you decide.');
        }
      });

      test('a check that the rule gives is kept', () {
        final auditor = _auditor(current, target);
        final absent = edgeToEdgeNoEvidence[auditor.tgt.snapshotId]!;
        final f = auditor.add('k', 't', Verdict.affected, 'r', specs: [absent.first], check: 'c');
        expect((f.verdict, f.check), (Verdict.needsCheck, 'c'));
      });

      test('specs that all have evidence keep the verdict', () {
        final auditor = _auditor(current, target);
        for (final verdict in [Verdict.affected, Verdict.notAffected]) {
          final f = auditor.add('k', 't', verdict, 'r', specs: [E.edgeDefault]);
          expect((f.verdict, f.check), (verdict, null));
          expect(f.missingEvidence, isEmpty);
        }
      });
    });
  }

  group('layout near the system bars', () {
    for (final (current, target) in [..._ranges, ('3.32.5', '3.50.0')]) {
      for (final (label, code) in [
        ('SafeArea', 'Widget build(BuildContext context) => SafeArea(child: Text("Details"));'),
        ('edge-to-edge request', 'void configure() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);'),
      ]) {
        test('$current → $target checks layout when another file contains a clue for $label', () {
          final inputs = AppInputs();
          readGradle('targetSdk = flutter.targetSdkVersion', 'build.gradle', inputs);
          readManifest(
            '<meta-data android:name="io.flutter.embedding.android.NormalTheme" android:resource="@style/NormalTheme" />',
            'AndroidManifest.xml',
            inputs,
          );
          final optOut =
              current == '3.32.5' ? '<item name="android:windowOptOutEdgeToEdgeEnforcement">true</item>' : '';
          readStyles(
            '<resources><style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">$optOut</style>'
                '</resources>',
            'values/styles.xml',
            'values',
            inputs,
          );
          readDart('Widget build(BuildContext context) => Scaffold(body: Text("Home"));', 'lib/main.dart', inputs);
          readDart(code, 'lib/details.dart', inputs);

          final finding = audit(current, target, inputs).findings.singleWhere((f) => f.key == 'layout');
          expect(finding.verdict, Verdict.needsCheck);
          expect(finding.clues.map((c) => c.file), containsAll(['lib/main.dart', 'lib/details.dart']));
          expect(finding.check, contains('each screen'));
          expect(finding.tests.single, contains('before and after the upgrade'));
        });
      }
    }
  });

  group('opt-out item on Android 16 devices', () {
    EdgeToEdgeFinding crash(List<(String, String?)> styles) {
      final inputs = AppInputs();
      readGradle('targetSdk = flutter.targetSdkVersion', 'build.gradle', inputs);
      readManifest(
        '<meta-data android:name="io.flutter.embedding.android.NormalTheme" android:resource="@style/NormalTheme" />',
        'AndroidManifest.xml',
        inputs,
      );
      for (final (qualifier, value) in styles) {
        final item = value == null ? '' : '<item name="android:windowOptOutEdgeToEdgeEnforcement">$value</item>';
        readStyles(
          '<resources><style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">$item</style>'
              '</resources>',
          '$qualifier/styles.xml',
          qualifier,
          inputs,
        );
      }
      return audit('3.32.5', '3.35.1', inputs).findings.singleWhere((f) => f.key == 'opt_out_android16');
    }

    test('an opt-out only in values-night asks for values-night-v36 and a dark mode test', () {
      final f = crash([('values', null), ('values-night', 'true')]);
      expect(f.reason, contains('`values-night-v36` for `values-night`'));
      expect(f.reason, isNot(contains('`values-v36` for')));
      expect(f.tests, hasLength(1));
      expect(f.tests.single, contains('set to each configuration that selects `values-night`'));
    });

    test('an opt-out in the default and night styles gets a test for each', () {
      final f = crash([('values', 'true'), ('values-night', 'true')]);
      expect(f.reason, contains('`values-v36` for `values`'));
      expect(f.reason, contains('`values-night-v36` for `values-night`'));
      expect(f.tests, hasLength(2));
      expect(f.tests.first, startsWith('On a Android 16 (API 36) emulator, start the app'));
    });

    test('an opt-out that the device selects from values-night-v36 names that directory', () {
      final f = crash([('values', 'true'), ('values-v36', null), ('values-night-v36', 'true')]);
      expect(f.reason, contains('already selects `values-night-v36`'));
      expect(f.reason, isNot(contains('-v36-v36')));
    });
  });

  test('the overlay colors test asks whether the bars show the colors', () {
    // The finding says the docs do not tell how the colors apply, so the colors showing is not the expected result.
    final (cur, tgt) = checkRange('3.24.5', '3.27.1');
    final inputs = AppInputs()..overlayColors.add(const Clue('lib/main.dart', 1, 'statusBarColor: Colors.red'));
    final auditor = auditorClass(tgt)(cur, tgt, inputs)..overlayColors();
    final f = auditor.findings.singleWhere((f) => f.key == 'overlay_colors');
    expect(f.tests.single, contains('check whether the status and navigation bars show'));
  });

  test('a combination count past 64 bits still exceeds the cap', () {
    // Six kinds with 1023 values give 1024 options each (2^60), and keys and
    // input give 4 each, so the product is 2^64: 0 in a wrapping 64-bit int.
    final (cur, tgt) = checkRange('3.24.5', '3.27.1');
    final inputs = AppInputs();
    const clue = Clue('styles.xml', 1, '');
    void style(String qualifier) =>
        inputs.styles.add(Style(name: 'NormalTheme', qualifier: qualifier, optOut: null, clue: clue));
    for (var i = 1; i <= 1023; i++) {
      for (final q in ['mcc$i', 'mnc$i', 'sw${i}dp', 'w${i}dp', 'h${i}dp', '${i}dpi']) {
        style('values-$q');
      }
    }
    for (final q in ['keysexposed', 'keyshidden', 'keyssoft', 'nokeys', 'qwerty', '12key']) {
      style('values-$q');
    }
    final (configs, combos) = auditorClass(tgt)(cur, tgt, inputs).variantConfigs({});
    expect(configs, isNull);
    expect(combos, BigInt.two.pow(64));
  });
}
