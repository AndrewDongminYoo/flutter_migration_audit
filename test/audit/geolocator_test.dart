import 'dart:io';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/audit/geolocator.dart';
import 'package:flutter_migration_audit/src/audit/pubspec_lock.dart';
import 'package:test/test.dart';

import 'fixture_app.dart';

String _lock(String version, {String source = 'hosted', String url = 'https://pub.dev'}) => '''
packages:
  geolocator_apple:
    dependency: transitive
    description:
      name: geolocator_apple
      sha256: "abc"
      url: "$url"
    source: $source
    version: "$version"
sdks:
  dart: ">=3.5.0 <4.0.0"
''';

void main() {
  late FixtureApp app;
  setUp(() => app = FixtureApp());
  tearDown(() => app.delete());

  Finding finding(List<String> macros, {List<String>? podfileMacros}) => geolocatorFinding(
        file: 'ios/Podfile',
        lines: const [40, 41],
        macros: macros,
        lock: LockedPackage.read(app.dir, 'geolocator_apple'),
        podfileMacros: podfileMacros,
      );

  const on = 'BYPASS_PERMISSION_LOCATION_ALWAYS=1';
  const off = 'BYPASS_PERMISSION_LOCATION_ALWAYS=0';

  group('a version that the rule is checked against', () {
    test('1 needs the environment variable, as the manifest reads only the variable', () {
      for (final v in ['2.3.15', '2.4.0', '2.4.4']) {
        app.write('pubspec.lock', _lock(v));
        final f = finding([on]);
        expect(f.rule, 'podfile-geolocator', reason: v);
        expect(f.verdict, Verdict.affected, reason: v);
        expect(f.action, contains('BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios'), reason: v);
        expect(f.sources, containsAll(['geolocator-spm-environment', 'geolocator-manifest-environment']), reason: v);
        expect(f.verification, contains('every build'), reason: v);
        expect(f.detail, isNot(contains('requests location access "Always" again')), reason: v);
        expect(f.detail, contains('compiled in'), reason: v);
      }
    });

    test('0 is the default of the manifest', () {
      app.write('pubspec.lock', _lock('2.4.4'));
      final f = finding([off]);
      expect(f.verdict, Verdict.notAffected);
      expect(f.action, isNull);
      expect(f.sources, contains('geolocator-spm-default'));
    });

    test('a value other than 0 and 1 needs a check', () {
      app.write('pubspec.lock', _lock('2.4.4'));
      for (final v in [r'#{flag ? 1 : 0}', '00', 'true']) {
        final f = finding(['BYPASS_PERMISSION_LOCATION_ALWAYS=$v']);
        expect(f.verdict, Verdict.needsCheck, reason: v);
        expect(f.action, isNull, reason: v);
      }
    });

    test('values that differ in the Podfile, or a value the tool cannot read elsewhere, need a check', () {
      app.write('pubspec.lock', _lock('2.4.4'));
      for (final others in [
        [on, off],
        [on, r'BYPASS_PERMISSION_LOCATION_ALWAYS=#{flag}'],
      ]) {
        final f = finding([on], podfileMacros: others);
        expect(f.verdict, Verdict.needsCheck, reason: '$others');
        expect(f.action, isNull, reason: '$others');
      }
    });

    test('other macros in the group need a check', () {
      app.write('pubspec.lock', _lock('2.4.4'));
      // Not affected rises to a check; affected stays, as in the permission_handler rule.
      final f = finding([off, 'FOO=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('FOO=1'));
      expect(f.sources, contains('manual-podfile-edits'));
      expect(finding([on, 'FOO=1']).verdict, Verdict.affected);
    });
  });

  group('needs a check', () {
    test('without a readable pubspec.lock or without geolocator_apple in it', () {
      expect(finding([on]).verdict, Verdict.needsCheck);
      app.write('pubspec.lock', 'packages:\n  args:\n    source: hosted\n    version: "2.7.0"\n');
      expect(finding([on]).verdict, Verdict.needsCheck);
      File('${app.dir.path}/pubspec.lock').writeAsBytesSync([0xff, 0xfe, 0x00]);
      final f = finding([on]);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('cannot read pubspec.lock'));
    });

    test('for a path or git copy', () {
      for (final source in ['path', 'git']) {
        app.write('pubspec.lock', _lock('2.4.4', source: source));
        final f = finding([on]);
        expect(f.verdict, Verdict.needsCheck, reason: source);
        expect(f.detail, contains(source), reason: source);
      }
    });

    test('for a package from another package server', () {
      app.write('pubspec.lock', _lock('2.4.4', url: 'https://pub.example.com'));
      final f = finding([on]);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
      expect(f.detail, contains('https://pub.example.com'));
    });

    test('for 2.3.13 and 2.3.14, whose Package.swift does not read the variable, and for a newer version', () {
      for (final v in ['2.3.13', '2.3.14', '2.4.5', '2.4.4+1', '3.0.0']) {
        app.write('pubspec.lock', _lock(v));
        final f = finding([on]);
        expect(f.verdict, Verdict.needsCheck, reason: v);
        expect(f.detail, contains(v), reason: v);
        expect(f.action, isNull, reason: v);
      }
    });

    test('every early check keeps the other macros of the group', () {
      for (final v in [null, '2.3.13', '2.3.8']) {
        if (v != null) app.write('pubspec.lock', _lock(v));
        final f = finding([on, 'FOO=1']);
        expect(f.detail, contains('FOO=1'), reason: v);
        expect(f.sources, contains('manual-podfile-edits'), reason: v);
      }
    });
  });

  test('before 2.3.13 there is no Package.swift, so the macro keeps working with CocoaPods', () {
    for (final v in ['2.3.8', '2.3.8+1', '2.3.12']) {
      app.write('pubspec.lock', _lock(v));
      final f = finding([on]);
      expect(f.verdict, Verdict.needsCheck, reason: v);
      expect(f.sources, contains('cocoapods-fallback'), reason: v);
    }
  });
}
