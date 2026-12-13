import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'audit/fixture_app.dart';

/// Runs the real entry point and compares its output with test/goldens/.
/// Set UPDATE_GOLDENS=1 to rewrite the goldens after an intended change.
void main() {
  final update = Platform.environment['UPDATE_GOLDENS'] == '1';

  Future<ProcessResult> run(List<String> args) =>
      Process.run(Platform.resolvedExecutable, ['run', 'bin/flutter_migration_audit.dart', ...args]);

  void expectGolden(String name, String actual) {
    final file = File('test/goldens/$name');
    if (update) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(actual);
    }
    expect(actual, file.readAsStringSync(), reason: 'golden $name (UPDATE_GOLDENS=1 rewrites it)');
  }

  /// Flavors, a platform line above the Runner target, a list of
  /// permission_handler macros with the camera key in Info.plist, the
  /// geolocator macro as its README gives it, the global that builds
  /// firebase_analytics without the advertising ID, the AppsFlyer globals,
  /// and an app extension with pods; two of four schemes migrated.
  FixtureApp flavorsApp() {
    final configs = [
      for (final f in ['development', 'staging', 'production'])
        for (final b in ['Debug', 'Profile', 'Release']) '$b-$f',
    ];
    var podfile = podfileTemplate('ios').replaceFirst("# platform :ios, '15.0'", "platform :ios, '15.0'");
    for (final c in configs.reversed) {
      podfile = insertAfter(
          podfile, "'Release' => :release,", ["  '$c' => :${c.startsWith('Debug') ? 'debug' : 'release'},"]);
    }
    podfile = insertAfter(podfile, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [",
      "        '\$(inherited)',",
      "        'PERMISSION_NOTIFICATIONS=1',",
      "        'PERMISSION_CAMERA=1',",
      "        'PERMISSION_MICROPHONE=1',",
      '      ]',
      '    end',
    ]);
    podfile = insertAfter(podfile, 'installer.pods_project.targets.each do |target|', [
      '    if target.name == "geolocator_apple"',
      '      target.build_configurations.each do |config|',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ]);
    podfile = '\$FirebaseAnalyticsWithoutAdIdSupport = true\n$podfile';
    podfile = '\$AppsFlyerStrictMode = true\n\$AppsFlyerPurchaseConnector = true\n$podfile';
    podfile = [podfile, "target 'ImageNotification' do", "  pod 'Firebase/Messaging'", 'end', ''].join('\n');
    return FixtureApp()
      ..iosProject(
        configurations: ['Debug', 'Release', 'Profile', ...configs],
        schemes: {
          'Runner': migratedIosScheme,
          'development': migratedIosScheme,
          'staging': plainScheme,
          'production': plainScheme,
        },
      )
      ..write('ios/Podfile', podfile)
      ..write(
          'pubspec.lock',
          'packages:\n  appsflyer_sdk:\n    dependency: "direct main"\n    description:\n'
              '      url: "https://pub.dev"\n    source: hosted\n    version: "7.0.4"\n'
              '  firebase_analytics:\n    dependency: "direct main"\n    description:\n'
              '      url: "https://pub.dev"\n    source: hosted\n    version: "13.1.0"\n'
              '  geolocator_apple:\n    dependency: transitive\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n'
              '  permission_handler_apple:\n    dependency: transitive\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "9.6.5"\n')
      ..write(
          'ios/Runner/Info.plist',
          '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n  <key>NSCameraUsageDescription</key>\n'
              '  <string>Scan a code</string>\n</dict>\n</plist>\n');
  }

  /// CocoaPods removed from iOS with a leftover include; macOS still has a
  /// Podfile.
  FixtureApp afterRemovalApp() => FixtureApp()
    ..iosProject(schemes: {'Runner': plainScheme})
    ..write('ios/Flutter/Debug.xcconfig',
        '#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.debug.xcconfig"\n#include "Generated.xcconfig"\n')
    ..write('ios/Flutter/Release.xcconfig', '#include "Generated.xcconfig"\n')
    ..write('macos/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': '12.0'}, setting: 'MACOSX_DEPLOYMENT_TARGET'))
    ..write('macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
        plainScheme.replaceAll(iosRunnerId, macosRunnerId))
    ..write('macos/Podfile', insertAfter(podfileTemplate('macos'), 'use_frameworks!', ['  use_modular_headers!']));

  for (final (name, make) in [('flavors', flavorsApp), ('after_removal', afterRemovalApp)]) {
    for (final json in [false, true]) {
      test('$name ${json ? 'JSON' : 'text'} report matches its golden', () async {
        final app = make();
        addTearDown(app.delete);
        final result = await run(['spm', '--input', app.dir.path, if (json) '--json']);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        // JSON escapes the backslashes of a Windows path, so replace the
        // encoded form there (without its quotes, as the path can start a
        // longer string).
        final encoded = jsonEncode(app.dir.path);
        final path = json ? encoded.substring(1, encoded.length - 1) : app.dir.path;
        final output = (result.stdout as String).replaceAll(path, '<app>');
        expectGolden('$name.${json ? 'json' : 'txt'}', output);
      });
    }
  }

  test('--version prints the package version', () async {
    final result = await run(['--version']);
    expect(result.exitCode, 0);
    expect((result.stdout as String).trim(), matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  // The recorded Python audits of the samples (frozen; see AGENTS.md).
  final recording = (jsonDecode(File('test/data/edge_to_edge_rules_parity.json').readAsStringSync())
      as Map<String, Object?>)['tests']! as Map<String, Object?>;
  const pythonVerdicts = {'affected': 'affected', 'not_affected': 'not affected', 'needs_check': 'needs check'};

  for (final sample in ['player_default', 'player_opt_out']) {
    for (final (from, to) in [('3.24.5', '3.27.1'), ('3.32.5', '3.35.1')]) {
      final args = ['edge-to-edge', '--from', from, '--to', to, '--input', 'samples/$sample'];
      final name = 'edge_to_edge_${sample}_$from-$to';

      test('edge-to-edge $sample $from → $to text report matches its golden', () async {
        final result = await run(args);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expectGolden('$name.txt', result.stdout as String);
      });

      test('edge-to-edge $sample $from → $to JSON report matches its golden and the Python verdicts', () async {
        final result = await run([...args, '--json']);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        final output = result.stdout as String;
        expectGolden('$name.json', output);

        final report = jsonDecode(output) as Map<String, Object?>;
        final audits = ((recording['samples/$sample']! as Map<String, Object?>)['audits']! as List<Object?>)
            .cast<Map<String, Object?>>();
        final python = audits.singleWhere((a) => a['current'] == from && a['target'] == to);
        List<String> verdicts(Iterable<Object?> findings, String Function(String) label) => [
              for (final f in findings.cast<Map<String, Object?>>()) '${f['key']}: ${label(f['verdict']! as String)}',
            ]..sort();
        expect(verdicts(report['findings']! as List<Object?>, (v) => v),
            verdicts(python['findings']! as List<Object?>, (v) => pythonVerdicts[v]!));
        expect(report['inputs'], (python['inputs']! as Map<String, Object?>)['files']);
        expect(report['notes'], hasLength(python['notes']));
      });
    }
  }

  // 3.32 → 3.50 has no Python recording. Its default targetSdk change
  // (35 → 36) is the one of 3.32 → 3.35, so the verdicts must be the same;
  // only the quotes and their revisions differ.
  for (final sample in ['player_default', 'player_opt_out']) {
    final args = ['edge-to-edge', '--from', '3.32.5', '--to', '3.50.1', '--input', 'samples/$sample'];
    final name = 'edge_to_edge_${sample}_3.32.5-3.50.1';

    test('edge-to-edge $sample 3.32.5 → 3.50.1 text report matches its golden', () async {
      final result = await run(args);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expectGolden('$name.txt', result.stdout as String);
    });

    test('edge-to-edge $sample 3.32.5 → 3.50.1 JSON report matches its golden and the 3.35 verdicts', () async {
      final result = await run([...args, '--json']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final output = result.stdout as String;
      expectGolden('$name.json', output);

      final to335 =
          await run(['edge-to-edge', '--from', '3.32.5', '--to', '3.35.1', '--input', 'samples/$sample', '--json']);
      List<String> verdicts(String json) => [
            for (final f in ((jsonDecode(json) as Map<String, Object?>)['findings']! as List<Object?>)
                .cast<Map<String, Object?>>())
              '${f['key']}: ${f['verdict']}',
          ]..sort();
      expect(verdicts(output), verdicts(to335.stdout as String));
      expect(output, isNot(contains('Flutter 3.35 build')), reason: 'device tests name the target build');
      expect(output, contains('"snapshot": "flutter-3.50"'));
      expect(output, isNot(contains('"snapshot": "latest"')));
    });
  }

  const spmExample = 'flutter_migration_audit spm --input . --json';
  const edgeExamples = [
    'flutter_migration_audit edge-to-edge --from 3.24 --to 3.27 --input . --json',
    'flutter_migration_audit edge-to-edge --from 3.32 --to 3.35 --input . --json',
    'flutter_migration_audit edge-to-edge --from 3.32 --to 3.50 --input . --json',
  ];

  test('--help shows an example for each command', () async {
    final result = await run(['--help']);
    expect(result.exitCode, 0);
    expect(result.stdout, allOf(contains(spmExample), contains(edgeExamples.first)));
    expect(result.stderr, isEmpty);
  });

  test('--help of a command exits with 0 and shows its examples', () async {
    for (final (command, examples) in [
      ('spm', [spmExample]),
      ('edge-to-edge', edgeExamples)
    ]) {
      final result = await run([command, '--help']);
      expect(result.exitCode, 0, reason: command);
      for (final example in examples) {
        expect(result.stdout, contains(example), reason: command);
      }
      expect(result.stderr, isEmpty, reason: command);
    }
  });

  test('a missing edge-to-edge option prints a runnable example to stderr', () async {
    for (final (provided, version, missing) in [('--from', '3.24.5', '--to'), ('--to', '3.27.1', '--from')]) {
      final result = await run(['edge-to-edge', provided, version]);
      expect(result.exitCode, 64);
      expect(result.stdout, isEmpty);
      expect(result.stderr, allOf(contains('Missing $missing.'), contains(edgeExamples.first)));
    }
  });

  test('a missing directory exits with 66', () async {
    for (final args in [
      ['spm', '--input', '/no/such/app'],
      ['edge-to-edge', '--from', '3.24.5', '--to', '3.27.1', '--input', '/no/such/app'],
    ]) {
      final result = await run(args);
      expect(result.exitCode, 66, reason: args.join(' '));
      expect(result.stderr, contains('No such directory'), reason: args.join(' '));
    }
  });

  test('bad arguments exit with 64', () async {
    for (final args in [
      <String>[],
      ['--input', 'samples/player_default'],
      ['some/app'],
      ['spm', 'some/app'],
      ['edge-to-edge', '--from', '3.27.1', '--to', '3.35.1', '--input', 'samples/player_default'],
      ['edge-to-edge', '--from', '3.10.0', '--to', '3.13.0', '--input', 'samples/player_default'],
      ['edge-to-edge', '--from', 'abc', '--to', '3.27.1', '--input', 'samples/player_default'],
      // A bad range is reported before a missing directory.
      ['edge-to-edge', '--from', '3.27.1', '--to', '3.35.1', '--input', '/no/such/app'],
    ]) {
      final result = await run(args);
      expect(result.exitCode, 64, reason: args.join(' '));
      expect(result.stdout, isEmpty, reason: args.join(' '));
      expect(result.stderr, isNotEmpty, reason: args.join(' '));
    }
  });

  test('an unknown option of a command prints the usage of that command', () async {
    for (final (args, usage) in [
      (['spm', '--from', '1'], 'Usage: flutter_migration_audit spm '),
      (['edge-to-edge', '--bogus'], 'Usage: flutter_migration_audit edge-to-edge '),
      (['--bogus'], 'Usage: flutter_migration_audit <command>'),
    ]) {
      final result = await run(args);
      expect(result.exitCode, 64, reason: args.join(' '));
      expect(result.stderr, contains(usage), reason: args.join(' '));
    }
  });
}
