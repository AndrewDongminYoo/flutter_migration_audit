import 'dart:io';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/audit/permission_handler.dart';
import 'package:flutter_migration_audit/src/audit/pubspec_lock.dart';
import 'package:test/test.dart';

import 'fixture_app.dart';

String _plist(List<String> keys) => '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <!-- <key>NSContactsUsageDescription</key> is commented out -->
  <key>CFBundleName</key>
  <string>Runner</string>
${[for (final k in keys) '  <key>$k</key>\n  <string>Why</string>'].join('\n')}
</dict>
</plist>
''';

String _lock(String version) => '''
packages:
  permission_handler:
    dependency: "direct main"
    description:
      name: permission_handler
      sha256: "abc"
      url: "https://pub.dev"
    source: hosted
    version: "12.0.1"
  permission_handler_apple:
    dependency: transitive
    description:
      name: permission_handler_apple
      sha256: "def"
      url: "https://pub.dev"
    source: hosted
    version: "$version"
sdks:
  dart: ">=3.5.0 <4.0.0"
''';

void main() {
  late FixtureApp app;
  setUp(() => app = FixtureApp());
  tearDown(() => app.delete());

  Finding finding(List<String> macros) => permissionHandlerFinding(
        file: 'ios/Podfile',
        lines: const [40, 41],
        macros: macros,
        setup: PermissionHandlerSetup.read(app.dir),
      );

  void verifiedApp({List<String> keys = const []}) {
    app
      ..iosProject()
      ..write('pubspec.lock', _lock('9.6.5'))
      ..write('ios/Runner/Info.plist', _plist(keys));
  }

  group('reading the app', () {
    test('the locked permission_handler_apple version comes from pubspec.lock', () {
      expect(lockedPackageVersion(_lock('9.6.3'), 'permission_handler_apple'), '9.6.3');
      expect(lockedPackageVersion(_lock('9.6.3'), 'permission_handler'), '12.0.1');
      expect(lockedPackageVersion(_lock('9.6.3'), 'geolocator_apple'), isNull);
    });

    test('Info.plist keys come from an XML plist, without commented-out keys', () {
      expect(infoPlistKeys(_plist(['NSCameraUsageDescription'])), {'CFBundleName', 'NSCameraUsageDescription'});
      expect(infoPlistKeys('bplist00\u0000binary'), isNull);
    });

    test('without INFOPLIST_FILE, the plists named Info under ios are found, as the manifest scans', () {
      app
        ..iosProject()
        ..write('ios/Runner/Info.plist', _plist([]))
        ..write('ios/Runner/GoogleService-Info.plist', _plist([]))
        ..write('ios/RunnerTests/Info-Tests.plist', _plist([]))
        ..write('ios/Pods/Target Support Files/Info.plist', _plist([]))
        ..write('ios/Flutter/AppFrameworkInfo.plist', _plist([]));
      expect(discoverInfoPlists(app.dir), ['ios/Runner/Info.plist']);
    });

    test('INFOPLIST_FILE in an xcconfig names the plists, a variable in the file name by its prefix', () {
      app
        ..iosProject()
        ..write(
            'ios/Flutter/Flavor.xcconfig',
            'INFOPLIST_FILE = Runner/Info-\$(CONFIGURATION).plist\n'
                'GENERATE_INFOPLIST_FILE = YES\n')
        ..write('ios/Runner/Info-Debug.plist', _plist([]))
        ..write('ios/Runner/Info-Release.plist', _plist([]))
        ..write('ios/Runner/Other.plist', _plist([]));
      expect(discoverInfoPlists(app.dir), ['ios/Runner/Info-Debug.plist', 'ios/Runner/Info-Release.plist']);
    });

    test('INFOPLIST_FILE in project.pbxproj is read relative to the directory of the project', () {
      app
        ..write('ios/Runner.xcodeproj/project.pbxproj',
            'buildSettings = { INFOPLIST_FILE = "\$(SRCROOT)/App/Info.plist"; };')
        ..write('ios/App/Info.plist', _plist([]))
        ..write('ios/Runner/Info.plist', _plist([]));
      expect(discoverInfoPlists(app.dir), ['ios/App/Info.plist']);
    });

    test('only the keys of the top-level dict count, as the manifest reads a dictionary', () {
      const nested = '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n'
          '  <key>UIEmpty</key>\n  <dict/>\n'
          '  <key>NSAppTransportSecurity</key>\n  <dict>\n'
          '    <key>NSCameraUsageDescription</key>\n    <string>nested</string>\n'
          '    <key>Inner</key>\n    <array><dict><key>NSMicrophoneUsageDescription</key><true/></dict></array>\n'
          '  </dict>\n'
          '  <key>NSContactsUsageDescription</key>\n  <string>Why</string>\n'
          '</dict>\n</plist>\n';
      expect(infoPlistKeys(nested), {'UIEmpty', 'NSAppTransportSecurity', 'NSContactsUsageDescription'});
      expect(infoPlistKeys('<plist version="1.0"><array><string>x</string></array></plist>'), isNull);
    });

    test('an INFOPLIST_FILE outside the app is read from its absolute path and shown as one', () {
      final shared = Directory.systemTemp.createTempSync('fma_shared_');
      addTearDown(() => shared.deleteSync(recursive: true));
      File('${shared.path}/Info.plist').writeAsStringSync(_plist(['NSCameraUsageDescription']));
      app
        ..iosProject()
        ..write('pubspec.lock', _lock('9.6.5'))
        ..write('ios/Flutter/Shared.xcconfig', 'INFOPLIST_FILE = ${shared.absolute.path}/Info.plist\n');
      final setup = PermissionHandlerSetup.read(app.dir);
      expect(setup.infoPlists, ['${shared.absolute.path}/Info.plist']);
      expect(setup.unreadable, isEmpty);
      expect(setup.keys, contains('NSCameraUsageDescription'));
    });

    test('an xcconfig with CRLF line ends keeps the carriage return, so the manifest falls back to the scan', () {
      app
        ..iosProject()
        ..write('ios/Flutter/Custom.xcconfig', 'INFOPLIST_FILE = Custom/App.plist\r\n')
        ..write('ios/Custom/App.plist', _plist([]))
        ..write('ios/Runner/Info.plist', _plist([]));
      expect(discoverInfoPlists(app.dir), ['ios/Runner/Info.plist']);
    });

    test('the scan finds a symbolic link to an Info.plist, as the manifest enumerator does', () {
      app
        ..iosProject()
        ..write('shared/Info.plist', _plist(['NSCameraUsageDescription']));
      Directory('${app.dir.path}/ios/Runner').createSync(recursive: true);
      Link('${app.dir.path}/ios/Runner/Info.plist').createSync('${app.dir.path}/shared/Info.plist');
      expect(discoverInfoPlists(app.dir), ['ios/Runner/Info.plist']);
      expect(PermissionHandlerSetup.read(app.dir).keys, contains('NSCameraUsageDescription'));
    });

    test('a plist key that the tool cannot read makes the plist unreadable, not the audit stop', () {
      expect(infoPlistKeys('<plist><dict><key>NSCameraUsageDescription<string>x</string></dict></plist>'), isNull);
      expect(infoPlistKeys('<plist><dict><key><![CDATA[NSCameraUsageDescription]]></key></dict></plist>'), isNull);
    });

    test('a pubspec.lock that cannot be read does not stop the audit', () {
      app
        ..iosProject()
        ..write('ios/Runner/Info.plist', _plist([]));
      File('${app.dir.path}/pubspec.lock').writeAsBytesSync([0xff, 0xfe, 0x00]);
      final setup = PermissionHandlerSetup.read(app.dir);
      expect(setup.lockFound, isTrue);
      expect(setup.lockedVersion, isNull);
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('cannot read pubspec.lock'));
    });

    test('a directory of an INFOPLIST_FILE that cannot be listed does not stop the audit', () {
      app
        ..iosProject()
        ..write('ios/Flutter/Flavor.xcconfig', 'INFOPLIST_FILE = Locked/Info-\$(CONFIGURATION).plist\n')
        ..write('ios/Runner/Info.plist', _plist([]));
      final locked = Directory('${app.dir.path}/ios/Locked')..createSync();
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      expect(discoverInfoPlists(app.dir), ['ios/Runner/Info.plist']);
    });

    test('a settings file or plist that is not UTF-8 does not stop the audit', () {
      app.iosProject();
      File('${app.dir.path}/ios/Flutter/Broken.xcconfig')
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xfe, 0x49, 0x00]);
      File('${app.dir.path}/ios/Runner/Info.plist')
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xfe, 0x3c, 0x00]);
      final setup = PermissionHandlerSetup.read(app.dir);
      expect(setup.infoPlists, ['ios/Runner/Info.plist']);
      expect(setup.unreadable, ['ios/Runner/Info.plist']);
    });
  });

  group('a version that the rule is checked against', () {
    test('a macro set to 1 stays on when an Info.plist has its key', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.rule, 'podfile-permission-handler');
      expect(f.verdict, Verdict.notAffected);
      expect(f.detail, contains('NSCameraUsageDescription'));
      expect(f.detail, contains('Xcode.app'));
    });

    test('from Xcode.app, every permission except notifications is off unless the environment says otherwise', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.detail, contains('every permission except notifications'));
      expect(f.detail, isNot(contains('every permission is compiled out')));
      expect(f.sources, containsAll(['permission-handler-xcode-app', 'permission-handler-notification-default']));
    });

    test('a macro set to 1 turns off when no Info.plist has its key', () {
      verifiedApp();
      final f = finding(['PERMISSION_MICROPHONE=1']);
      expect(f.verdict, Verdict.affected);
      expect(f.action, contains('NSMicrophoneUsageDescription'));
      expect(f.action, contains("only this project's DerivedData"));
      expect(f.action, contains('Package.swift is evaluated again'));
      expect(f.action, isNot(contains('rm -rf')));
      expect(f.sources, contains('permission-handler-reevaluate'));
    });

    test('the project-scoped cache step appears once for several actions', () {
      verifiedApp();
      final f = finding(['PERMISSION_MICROPHONE=1', 'PERMISSION_NOTIFICATIONS=0']);
      expect("only this project's DerivedData".allMatches(f.action!), hasLength(1));
    });

    test('a macro with different values in the group needs a check per build configuration', () {
      verifiedApp();
      final f = finding(['PERMISSION_CAMERA=1', 'PERMISSION_CAMERA=0']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
      expect(f.detail, contains('PERMISSION_CAMERA'));
      expect(f.sources, contains('permission-handler-plists-merged'));
    });

    test('a macro whose value Ruby computes needs a check and takes no part in conflicts', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = finding([r'PERMISSION_CAMERA=#{camera_enabled ? 1 : 0}']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
      expect(f.detail, contains('cannot tell'));
      // Only 0 and 1 are read; another spelling, such as 00, is not judged.
      expect(finding(['PERMISSION_CAMERA=00']).verdict, Verdict.needsCheck);
      final mixed = finding([r'PERMISSION_CAMERA=#{flag}', 'PERMISSION_CAMERA=1']);
      expect(mixed.detail, isNot(contains('set to both')));
    });

    test('a literal value needs a check when another group computes the same macro', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = permissionHandlerFinding(
        file: 'ios/Podfile',
        lines: const [40],
        macros: ['PERMISSION_CAMERA=0'],
        setup: PermissionHandlerSetup.read(app.dir),
        podfileMacros: ['PERMISSION_CAMERA=0', r'PERMISSION_CAMERA=#{flag}'],
      );
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
    });

    test('a macro repeated with the same value is judged once', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = finding(['PERMISSION_CAMERA=1', 'PERMISSION_CAMERA=1']);
      expect(f.verdict, Verdict.notAffected);
      expect('PERMISSION_CAMERA=1:'.allMatches(f.detail), hasLength(1));
    });

    test('notifications are on by default, so 1 needs nothing and 0 needs the environment variable', () {
      verifiedApp();
      expect(finding(['PERMISSION_NOTIFICATIONS=1']).verdict, Verdict.notAffected);
      final off = finding(['PERMISSION_NOTIFICATIONS=0']);
      expect(off.verdict, Verdict.affected);
      expect(
          off.action,
          allOf(contains('export PERMISSION_NOTIFICATIONS=0'), contains('launchctl setenv PERMISSION_NOTIFICATIONS 0'),
              contains('DerivedData')));
      expect(off.sources, contains('permission-handler-notification-default'));
    });

    test('a macro set to 0 turns on when an Info.plist has its key, and stays off without it', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      expect(finding(['PERMISSION_CAMERA=0']).verdict, Verdict.affected);
      expect(finding(['PERMISSION_CONTACTS=0']).verdict, Verdict.notAffected);
    });

    test('critical alerts are off by default, so 1 needs the environment variable', () {
      verifiedApp();
      final f = finding(['PERMISSION_CRITICAL_ALERTS=1']);
      expect(f.verdict, Verdict.affected);
      expect(f.action, contains('export PERMISSION_CRITICAL_ALERTS=1'));
    });

    test('the worst verdict of the macros is the verdict of the finding', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      expect(finding(['PERMISSION_CAMERA=1', 'PERMISSION_MICROPHONE=1']).verdict, Verdict.affected);
    });

    test('a macro that the manifest does not define, or another macro, needs a check', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      expect(finding(['PERMISSION_CAMERA=1', 'PERMISSION_UNKNOWN=1']).verdict, Verdict.needsCheck);
      final mixed = finding(['PERMISSION_CAMERA=1', 'COCOAPODS=1']);
      expect(mixed.verdict, Verdict.needsCheck);
      expect(mixed.detail, contains('COCOAPODS=1'));
    });
  });

  group('needs a check', () {
    test('without pubspec.lock, or without permission_handler_apple in it', () {
      app.iosProject();
      expect(finding(['PERMISSION_CAMERA=1']).verdict, Verdict.needsCheck);
      app.write('pubspec.lock', 'packages:\n  args:\n    version: "2.7.0"\n');
      expect(finding(['PERMISSION_CAMERA=1']).verdict, Verdict.needsCheck);
    });

    test('for a version outside 9.6.2 to 9.6.5', () {
      app
        ..iosProject()
        ..write('ios/Runner/Info.plist', _plist(['NSCameraUsageDescription']));
      for (final v in ['9.4.7', '9.6.1', '9.7.0']) {
        app.write('pubspec.lock', _lock(v));
        final f = finding(['PERMISSION_CAMERA=1']);
        expect(f.verdict, Verdict.needsCheck, reason: v);
        expect(f.detail, contains(v), reason: v);
      }
      app.write('pubspec.lock', _lock('9.4.7'));
      expect(finding(['PERMISSION_CAMERA=1']).sources, contains('cocoapods-fallback'));
    });

    test('from 9.4.8, a Package.swift ignores the macros, so they do not keep working', () {
      app
        ..iosProject()
        ..write('ios/Runner/Info.plist', _plist(['NSCameraUsageDescription']));
      for (final v in ['9.4.8', '9.4.10', '9.5.0']) {
        app.write('pubspec.lock', _lock(v));
        final f = finding(['PERMISSION_CAMERA=1']);
        expect(f.verdict, Verdict.needsCheck, reason: v);
        expect(f.sources, isNot(contains('cocoapods-fallback')), reason: v);
        expect(f.detail, isNot(contains('keep working')), reason: v);
      }
    });

    test('a permission_handler_apple from a path or git, whose Package.swift may differ from the release', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      for (final source in ['path', 'git']) {
        app.write(
            'pubspec.lock',
            _lock('9.6.5')
                .replaceFirst('source: hosted\n    version: "9.6.5"', 'source: $source\n    version: "9.6.5"'));
        final f = finding(['PERMISSION_CAMERA=1']);
        expect(f.verdict, Verdict.needsCheck, reason: source);
        expect(f.detail, contains(source), reason: source);
      }
    });

    test('a permission_handler_apple from another package server', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      app.write('pubspec.lock', _lock('9.6.5').replaceAll('https://pub.dev', 'https://pub.example.com'));
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('https://pub.example.com'));
    });

    test('the geolocator macro in the same list is named with its environment variable', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      final f = finding(['PERMISSION_CAMERA=1', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('macro of geolocator'));
      expect(f.detail, contains('without permission_handler macros'));
      expect(f.detail, contains('if target.name == "geolocator_apple"'));
      expect(f.sources, contains('manual-podfile-edits'));
    });

    test('every early check keeps the other macros of the group', () {
      final paths = <String, void Function()>{
        'no lock': () => app.iosProject(),
        'too old': () => app
          ..iosProject()
          ..write('pubspec.lock', _lock('9.4.7')),
        'not verified': () => app
          ..iosProject()
          ..write('pubspec.lock', _lock('9.6.1')),
        'flavors': () {
          verifiedApp();
          app.write('permission_handler.yaml', 'flavors:\n');
        },
        'unreadable': () {
          verifiedApp();
          app.write('ios/Runner/Info.plist', 'bplist00binary');
        },
      };
      for (final MapEntry(key: name, value: arrange) in paths.entries) {
        app.delete();
        app = FixtureApp();
        arrange();
        final f = finding(['PERMISSION_CAMERA=1', 'FOO=1']);
        expect(f.verdict, Verdict.needsCheck, reason: name);
        expect(f.detail, contains('FOO=1'), reason: name);
        expect(f.sources, contains('manual-podfile-edits'), reason: name);
      }
    });

    test('with permission_handler.yaml, which selects one Info.plist per flavor', () {
      verifiedApp(keys: ['NSCameraUsageDescription']);
      app.write('permission_handler.yaml', 'flavors:\n  dev:\n    info-plist: ios/Runner/Info.plist\n');
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.sources, contains('permission-handler-flavors'));
    });

    test('when an Info.plist cannot be read', () {
      verifiedApp();
      app.write('ios/Runner/Info.plist', 'bplist00binary');
      final f = finding(['PERMISSION_CAMERA=1']);
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('ios/Runner/Info.plist'));
    });
  });

  test('every macro of the table names its Info.plist keys or a default', () {
    for (final MapEntry(key: name, value: m) in permissionMacros.entries) {
      expect(name, startsWith('PERMISSION_'));
      expect(m.keys.isNotEmpty || name == 'PERMISSION_NOTIFICATIONS' || name == 'PERMISSION_CRITICAL_ALERTS', isTrue,
          reason: name);
    }
    expect(permissionMacros, hasLength(19));
  });
}
