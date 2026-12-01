import 'dart:io';

import 'package:flutter_migration_audit/src/audit/audit.dart';
import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_template.dart';
import 'package:test/test.dart';

import 'fixture_app.dart';

void main() {
  late FixtureApp app;
  final template = podfileTemplate('ios');
  const strict = r'$AppsFlyerStrictMode';
  const connector = r'$AppsFlyerPurchaseConnector';
  const strictRule = 'podfile-appsflyer-strict-mode';
  const connectorRule = 'podfile-appsflyer-purchase-connector';

  setUp(() => app = FixtureApp()..iosProject());
  tearDown(() => app.delete());

  void lock(String version, {String source = 'hosted', String url = 'https://pub.dev'}) {
    app.write('pubspec.lock', '''
packages:
  appsflyer_sdk:
    description:
      name: appsflyer_sdk
      url: "$url"
    source: $source
    version: "$version"
''');
  }

  List<Finding> findings(String podfile) {
    app.write('ios/Podfile', podfile);
    return audit(app.dir).platforms.singleWhere((p) => p.platform == ApplePlatform.ios).findings;
  }

  Finding finding(String line, String rule) {
    final report = findings('$line\n$template');
    expect(report.map((f) => f.rule), isNot(contains('podfile-unknown')));
    return report.singleWhere((f) => f.rule == rule);
  }

  test('each top-level AppsFlyer global gets a source-backed finding', () {
    lock('7.0.4');
    for (final (global, rule) in [(strict, strictRule), (connector, connectorRule)]) {
      final f = finding('$global = true # replaces GCC_PREPROCESSOR_DEFINITIONS', rule);
      expect(f.lines, [1]);
      expect(f.verdict, Verdict.affected);
      expect(f.action, contains('enable-swift-package-manager'));
      expect(f.verification, isNotEmpty);
      expect(f.sources, contains('swiftpm-disable-for-project'));
    }
  });

  test('Strict uses Ruby truthiness but Purchase Connector checks definition', () {
    lock('7.0.4');
    for (final value in ['false', 'nil']) {
      final f = finding('$strict = $value', strictRule);
      expect(f.verdict, Verdict.notAffected);
      expect(f.action, isNull);
      expect(finding('$connector = $value', connectorRule).verdict, Verdict.affected);
    }
    expect(finding('$strict = 0', strictRule).verdict, Verdict.affected);
  });

  test('a conflicting Strict value elsewhere in the Podfile needs a check', () {
    lock('7.0.4');
    for (final later in [
      '$strict = false',
      '$strict = false if ENV["DISABLE_STRICT"]',
      'if ENV["DISABLE_STRICT"]\n  $strict = false\nend',
    ]) {
      final report = findings('$strict = true\n$template\n$later');
      final strictFindings = report.where((f) => f.rule == strictRule).toList();
      expect(strictFindings, isNotEmpty);
      expect(strictFindings.map((f) => f.verdict), everyElement(Verdict.needsCheck), reason: later);
    }
  });

  test('CocoaPods fallback is distinct from a verified SwiftPM feature loss', () {
    for (final version in ['6.17.9+1', '6.18.0']) {
      lock(version);
      for (final (global, rule) in [(strict, strictRule), (connector, connectorRule)]) {
        final f = finding('$global = true', rule);
        expect(f.verdict, Verdict.notAffected, reason: version);
        expect(f.detail, contains('falls back to CocoaPods'));
        expect(f.action, isNull);
      }
    }
    for (final version in ['6.18.1', '7.0.2', '7.0.2+1', '7.0.2+2', '7.0.4']) {
      lock(version);
      expect(finding('$connector = true', connectorRule).verdict, Verdict.affected, reason: version);
      expect(finding('$strict = true', strictRule).verdict,
          ['7.0.2+2', '7.0.4'].contains(version) ? Verdict.affected : Verdict.needsCheck,
          reason: version);
    }
  });

  test('unverified releases and lock origins need a check with no action', () {
    void check() {
      final f = finding('$connector = true', connectorRule);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
    }

    check();
    app.write('pubspec.lock', 'packages:\n  args:\n    source: hosted\n');
    check();
    File('${app.dir.path}/pubspec.lock').writeAsBytesSync([0xff, 0xfe, 0x00]);
    check();
    for (final version in ['6.18.0-rc1', '6.18.1+1', '7.0.3', '7.0.4+1', '7.0.5']) {
      lock(version);
      check();
    }
    for (final (source, url) in [
      ('git', 'https://pub.dev'),
      ('path', 'https://pub.dev'),
      ('hosted', 'https://other.example')
    ]) {
      lock('7.0.4', source: source, url: url);
      check();
    }
  });

  test('computed, conditional and nested declarations keep the general finding', () {
    lock('7.0.4');
    for (final podfile in [
      '$strict = ENV["STRICT"]\n$template',
      '$connector = true if ENV["CONNECTOR"]\n$template',
      insertAfter(template, 'flutter_additional_ios_build_settings(target)', ['    $connector = true']),
    ]) {
      final report = findings(podfile);
      expect(report.map((f) => f.rule), contains('podfile-unknown'));
      expect(report.map((f) => f.rule), isNot(anyOf(contains(strictRule), contains(connectorRule))));
    }
  });

  test('Ruby block comments do not declare AppsFlyer globals', () {
    lock('7.0.4');
    final report = findings('=begin\n$strict = true\n$connector = true\n=end\n$template');
    expect(report.map((f) => f.rule), isNot(anyOf(contains(strictRule), contains(connectorRule))));
    final active = findings('=begin\n$strict = false\n=end\n$strict = true\n$template');
    final f = active.singleWhere((f) => f.rule == strictRule);
    expect(f.verdict, Verdict.affected);
    expect(f.lines.last, 4);
  });

  test('an unmatched block-comment marker in a Ruby heredoc leaves later assignments visible', () {
    lock('7.0.4');
    final report = findings('puts <<~MESSAGE\n=begin\nMESSAGE\n$strict = true\n$template');
    final f = report.singleWhere((f) => f.rule == strictRule);
    expect(f.verdict, Verdict.affected);
    expect(f.lines, [4]);
  });

  test('a marker in heredoc text cannot open a real block comment', () {
    lock('7.0.4');
    final report = findings(
      "puts <<~'MESSAGE'\n=begin\n$strict = false\n  MESSAGE\n"
      '$strict = true\n=begin\n$connector = true\n=end\n$template',
    );
    final f = report.singleWhere((f) => f.rule == strictRule);
    expect(f.verdict, Verdict.affected);
    expect(f.lines, contains(5));
    expect(report.map((f) => f.rule), isNot(contains(connectorRule)));
  });
}
