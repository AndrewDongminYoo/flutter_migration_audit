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

  /// Flavors, a platform line above the Runner target, a preprocessor list,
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
      '      ]',
      '    end',
    ]);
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
      ..write('ios/Podfile', podfile);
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
        final result = await run(['--input', app.dir.path, if (json) '--json']);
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

  test('a missing directory exits with 66', () async {
    final result = await run(['--input', '/no/such/app']);
    expect(result.exitCode, 66);
    expect(result.stderr, contains('No such directory'));
  });

  test('a stray argument exits with 64', () async {
    final result = await run(['some/app']);
    expect(result.exitCode, 64);
  });
}
