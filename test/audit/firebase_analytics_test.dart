import 'dart:io';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/audit/firebase_analytics.dart';
import 'package:flutter_migration_audit/src/audit/pubspec_lock.dart';
import 'package:test/test.dart';

import 'fixture_app.dart';

String _lock(String version, {String source = 'hosted', String url = 'https://pub.dev'}) => '''
packages:
  firebase_analytics:
    dependency: "direct main"
    description:
      name: firebase_analytics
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

  Finding finding() => firebaseAnalyticsFinding(
        file: 'ios/Podfile',
        lines: const [1],
        lock: LockedPackage.read(app.dir, 'firebase_analytics'),
      );

  test('a verified version needs the environment variable for every build', () {
    for (final v in ['12.4.3', '12.6.1', '13.1.0']) {
      app.write('pubspec.lock', _lock(v));
      final f = finding();
      expect(f.rule, 'podfile-firebase-analytics', reason: v);
      expect(f.verdict, Verdict.affected, reason: v);
      expect(f.action, contains('FIREBASE_ANALYTICS_WITHOUT_ADID=true flutter build ios'), reason: v);
      // The docs also name the Xcode scheme; the tool has not confirmed that
      // it reaches the manifest, so the action gives only the command.
      expect(f.action, isNot(contains('Xcode scheme')), reason: v);
      expect(f.detail, contains('Xcode scheme'), reason: v);
      expect(f.detail, contains('any value'), reason: v);
      expect(
          f.sources,
          containsAll([
            'firebase-analytics-spm-environment',
            'firebase-analytics-xcode-scheme',
            'firebase-analytics-manifest-environment',
            'firebase-analytics-podspec-global',
          ]),
          reason: v);
      expect(f.verification, contains('FirebaseAnalyticsCore'), reason: v);
    }
  });

  test('a version outside 12.4.3 to 13.1.0 needs a check', () {
    for (final v in ['12.1.3', '12.2.0', '12.4.2', '13.1.1', '13.1.0+1', '14.0.0']) {
      app.write('pubspec.lock', _lock(v));
      final f = finding();
      expect(f.verdict, Verdict.needsCheck, reason: v);
      expect(f.action, isNull, reason: v);
      expect(f.detail, contains(v), reason: v);
    }
  });

  test('a missing, unreadable, or incomplete pubspec.lock needs a check', () {
    expect(finding().verdict, Verdict.needsCheck);
    app.write('pubspec.lock', 'packages:\n  args:\n    source: hosted\n    version: "2.7.0"\n');
    expect(finding().verdict, Verdict.needsCheck);
    File('${app.dir.path}/pubspec.lock').writeAsBytesSync([0xff, 0xfe, 0x00]);
    final f = finding();
    expect(f.verdict, Verdict.needsCheck);
    expect(f.detail, contains('cannot read pubspec.lock'));
  });

  test('a copy from a path, git, or another package server needs a check', () {
    for (final (source, url) in [
      ('path', 'https://pub.dev'),
      ('git', 'https://pub.dev'),
      ('hosted', 'https://pub.example.com')
    ]) {
      app.write('pubspec.lock', _lock('13.1.0', source: source, url: url));
      final f = finding();
      expect(f.verdict, Verdict.needsCheck, reason: '$source $url');
      expect(f.action, isNull, reason: '$source $url');
    }
  });
}
