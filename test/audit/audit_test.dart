import 'dart:io';

import 'package:flutter_migration_audit/src/audit/audit.dart';
import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/audit/podfile_rules.dart';
import 'package:flutter_migration_audit/src/data/sources.g.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_template.dart';
import 'package:test/test.dart';

import 'fixture_app.dart';

void main() {
  late FixtureApp app;
  setUp(() => app = FixtureApp());
  tearDown(() => app.delete());

  PlatformAudit ios() => audit(app.dir).platforms.singleWhere((p) => p.platform == ApplePlatform.ios);
  List<Finding> rule(String id) => ios().findings.where((f) => f.rule == id).toList();
  final template = podfileTemplate('ios');

  test('an unmodified Podfile gives the plugin reminder and the scheme check', () {
    app
      ..iosProject()
      ..write('ios/Podfile', template);
    final result = ios();
    expect(result.stage, MigrationStage.podfileOnly);
    expect(result.findings.map((f) => f.rule), ['plugins-support-swiftpm', 'scheme-not-migrated']);
  });

  group('hosted review findings', () {
    test('every finding of a Podfile cites a source', () {
      final podfile = [
        insertAfter(template, 'flutter_ios_podfile_setup', ['# a hand-written note']),
        "target 'Ext' do",
        "  script_phase :name => 'Hook', :script => 'echo hi'",
        'end',
      ].join('\n');
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      for (final f in ios().findings) {
        expect(f.sources, isNotEmpty, reason: f.rule);
      }
    });

    test('a target block with unknown code and no pod needs a check', () {
      final podfile = [
        template,
        "target 'Ext' do",
        '  use_frameworks!',
        "  script_phase :name => 'Hook', :script => 'echo hi'",
        'end',
      ].join('\n');
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      final f = rule('podfile-target-unknown').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('script_phase'));
      expect(rule('podfile-target-settings'), isEmpty);
    });

    test('a conditional deployment target in the project needs a check', () {
      final withPlatform = template.replaceFirst("# platform :ios, '15.0'", "platform :ios, '15.0'");
      final conditional = pbxproj({'Debug': '16.0'}).replaceFirst(
          'IPHONEOS_DEPLOYMENT_TARGET = 16.0;',
          'IPHONEOS_DEPLOYMENT_TARGET = 16.0; '
              '"IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*]" = 13.0;');
      app
        ..write('ios/Runner.xcodeproj/project.pbxproj', conditional)
        ..write('ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', plainScheme)
        ..write('ios/Podfile', withPlatform);
      expect(rule('podfile-platform').single.verdict, Verdict.needsCheck);
    });
  });

  group('second hosted review findings', () {
    test('only a Runner scheme with the pre-action starts SwiftPM integration', () {
      final migratedExtension = migratedIosScheme
          .replaceAll(iosRunnerId, 'E00000000000000000000000')
          .replaceAll('BlueprintName = "Runner"', 'BlueprintName = "ImageNotification"');
      app
        ..iosProject(schemes: {'Runner': plainScheme, 'ImageNotification': migratedExtension})
        ..write('ios/Podfile', template);
      expect(ios().stage, MigrationStage.podfileOnly);
    });

    test('a Pods path in a comment of an include line is not a CocoaPods include', () {
      app
        ..iosProject()
        ..write('ios/Flutter/Debug.xcconfig', '#include "Generated.xcconfig" // Replaces Pods/Old.xcconfig\n');
      expect(rule('xcconfig-pods-include'), isEmpty);
    });

    test('an xcodeproj import in the Runner block does not swallow a later pod', () {
      final podfile =
          template.replaceFirst("target 'Runner' do", "target 'Runner' do\n  require 'xcodeproj'\n  pod 'Nimble'");
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-xcodeproj-script').single.lines, hasLength(1));
      expect(rule('podfile-target-pods').single.title, contains("target 'Runner': Nimble"));
    });

    test('a hand-written comment needs a check and gives no action', () {
      app
        ..iosProject()
        ..write('ios/Podfile', insertAfter(template, 'flutter_ios_podfile_setup', ['', '# a hand-written note', '']));
      final f = rule('podfile-comment').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
    });

    test('a top-level xcodeproj import does not swallow a later pod', () {
      final podfile = insertAfter(template, 'flutter_ios_podfile_setup', ["require 'xcodeproj'"])
          .replaceFirst("target 'Runner' do", "target 'Runner' do\n  pod 'Nimble'");
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-xcodeproj-script').single.lines, hasLength(1));
      expect(rule('podfile-target-pods').single.title, contains("target 'Runner': Nimble"));
    });

    test('a pod in the RunnerTests block is for RunnerTests', () {
      final podfile =
          template.replaceFirst('    inherit! :search_paths', "    inherit! :search_paths\n    pod 'Nimble'");
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-target-pods').single.title, contains("target 'RunnerTests': Nimble"));
    });

    test('each platform declaration is compared on its own', () {
      final podfile = template
          .replaceFirst("# platform :ios, '15.0'", "platform :ios, '13.0'")
          .replaceFirst("target 'Runner' do", "target 'Runner' do\n  platform :ios, '16.0'");
      app
        ..iosProject(deploymentTarget: '15.0')
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-platform').map((f) => f.verdict), unorderedEquals([Verdict.notAffected, Verdict.affected]));
    });

    test('a comment between two platform declarations goes with the second', () {
      final podfile = insertAfter(template, 'flutter_ios_podfile_setup', [
        "platform :ios, '12.0'",
        '# bump',
        "platform :ios, '13.0'",
      ]);
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      final lines = rule('podfile-platform').map((f) => f.lines.length).toList();
      expect(lines, [1, 2]);
    });

    test('a platform declaration in the RunnerTests block is not compared with Runner', () {
      final podfile =
          template.replaceFirst('    inherit! :search_paths', "    inherit! :search_paths\n    platform :ios, '16.0'");
      app
        ..iosProject(deploymentTarget: '15.0')
        ..write('ios/Podfile', podfile);
      final f = rule('podfile-platform').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.title, contains('RunnerTests'));
      expect(f.action, isNull);
    });
  });

  group('renamed Xcode project', () {
    test('a renamed project is audited, with its own name in the paths', () {
      app
        ..iosProject(name: 'MaidKit', schemes: {'MaidKit': plainScheme})
        ..write('ios/Podfile', template);
      final result = ios();
      expect(result.stage, MigrationStage.podfileOnly);
      final f = rule('scheme-not-migrated').single;
      expect(f.file, 'ios/MaidKit.xcodeproj/xcshareddata/xcschemes/MaidKit.xcscheme');
      expect(f.action, contains('--flavor MaidKit'));
    });

    // A public app (see #59): the app target and its test target use the new
    // name in the Podfile too.
    String maidKitPodfile() => template
        .replaceFirst("target 'Runner' do", "target 'MaidKit' do")
        .replaceFirst("target 'RunnerTests' do", "target 'MaidKitTests' do");

    test('a renamed app target and its test target in the Podfile are the template targets', () {
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', maidKitPodfile());
      expect(ios().findings.map((f) => f.rule), ['plugins-support-swiftpm', 'scheme-not-migrated']);
    });

    test('a renamed app target with the test target still named RunnerTests is the template target', () {
      // Renaming the app target in Xcode leaves the test target's name as it was.
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', template.replaceFirst("target 'Runner' do", "target 'MaidKit' do"));
      expect(ios().findings.map((f) => f.rule), ['plugins-support-swiftpm', 'scheme-not-migrated']);
    });

    test('a pod in a RunnerTests block under a renamed app target is for RunnerTests', () {
      final podfile = template
          .replaceFirst("target 'Runner' do", "target 'MaidKit' do")
          .replaceFirst('    inherit! :search_paths', "    inherit! :search_paths\n    pod 'Nimble'");
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', podfile);
      expect(
          rule('podfile-target-pods').single.title, "Pods that only CocoaPods gives to target 'RunnerTests': Nimble");
      expect(rule('podfile-nested-target'), isEmpty);
    });

    test('a pod in the renamed test target is for that target', () {
      final podfile =
          maidKitPodfile().replaceFirst('    inherit! :search_paths', "    inherit! :search_paths\n    pod 'Nimble'");
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', podfile);
      final f = rule('podfile-target-pods').single;
      expect(f.title, "Pods that only CocoaPods gives to target 'MaidKitTests': Nimble");
      // Only the pod line: the target declaration is a template line.
      expect(f.lines, hasLength(1));
      expect(f.detail, isNot(contains('nested target')));
      expect(rule('podfile-nested-target'), isEmpty);
    });

    test('the platform finding names the renamed app target', () {
      final podfile = maidKitPodfile().replaceFirst("# platform :ios, '15.0'", "platform :ios, '15.0'");
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', podfile);
      final f = rule('podfile-platform').single;
      expect(f.verdict, Verdict.affected);
      expect(f.title, 'Podfile platform 15.0 is higher than the MaidKit target');
      expect(f.action, contains('Minimum Deployments of the MaidKit target to 15.0'));
      expect(f.detail, contains('every MaidKit build configuration (3) targets 13.0'));
      expect('${f.detail} ${f.action} ${f.verification}', isNot(contains('Runner')));
    });

    test('a platform declaration in the renamed app target block is compared with that target', () {
      final podfile =
          maidKitPodfile().replaceFirst("target 'MaidKit' do", "target 'MaidKit' do\n  platform :ios, '16.0'");
      app
        ..iosProject(name: 'MaidKit', targetName: 'MaidKit', deploymentTarget: '15.0', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-platform').single.verdict, Verdict.affected);
    });

    test('a renamed app target without a test target in the Podfile is the template target', () {
      // chaldea-center/chaldea: `target 'Chaldea' do` and no test target.
      final podfile = template
          .replaceFirst("target 'Runner' do", "target 'Chaldea' do")
          .replaceFirst(RegExp(r"  target 'RunnerTests' do\n.*?\n  end\n", dotAll: true), '');
      expect(podfile, isNot(contains('RunnerTests')));
      app
        ..iosProject(name: 'Chaldea', targetName: 'Chaldea', schemes: {'Runner': plainScheme})
        ..write('ios/Podfile', podfile);
      expect(ios().findings.where((f) => f.rule.startsWith('podfile-target') || f.rule == 'podfile-nested-target'),
          isEmpty);
    });

    test('scheme findings name the renamed app target', () {
      app
        ..iosProject(
          name: 'MaidKit',
          targetName: 'MaidKit',
          schemes: {'Runner': plainScheme, 'ImageNotification': extensionScheme},
        )
        ..write('ios/Podfile', maidKitPodfile());
      final f = rule('scheme-without-runner').single;
      expect(f.title, 'Schemes that do not build the MaidKit target: ImageNotification');
      expect(f.detail, contains('BuildableReference to the MaidKit target'));
    });

    test('more than one Xcode project needs a check', () {
      app
        ..iosProject()
        ..iosProject(name: 'Other')
        ..write('ios/Podfile', template);
      final f = rule('xcode-project-ambiguous').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.detail, contains('Other.xcodeproj'));
      expect(f.sources, contains('host-app-project-name'));
      expect(ios().stage, MigrationStage.severalXcodeProjects);
    });

    test('a project without the template id of the app target needs a check', () {
      app
        ..iosProject()
        ..write(
            'ios/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': '13.0'}, targetId: 'X00000000000000000000000'))
        ..write('ios/Podfile', template);
      final f = rule('runner-target-not-found').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.sources, contains('runner-target-id-ios'));
      expect(rule('scheme-not-migrated'), isEmpty);
    });

    test('without the template id, whether integration started is not known', () {
      for (final scheme in [plainScheme, migratedIosScheme]) {
        app
          ..iosProject(schemes: {'Runner': scheme.replaceAll(iosRunnerId, 'X00000000000000000000000')})
          ..write(
              'ios/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': '13.0'}, targetId: 'X00000000000000000000000'))
          ..write('ios/Podfile', template);
        expect(ios().stage, MigrationStage.podfileAndUnknownIntegration);
        final f = rule('runner-target-not-found').single;
        expect(f.detail, contains('already'));
        expect(f.sources, contains('migration-skips-migrated-project'));
      }
    });
  });

  group('review findings', () {
    test('pod with parentheses is a pod, in an extension target and in Runner', () {
      final podfile = [
        insertAfter(template, 'use_frameworks!', ["  pod('Extra', '~> 1.0')"]),
        "target 'Ext' do",
        "  pod('A')",
        'end',
      ].join('\n');
      app
        ..iosProject()
        ..write('ios/Podfile', podfile);
      final pods = rule('podfile-target-pods');
      expect(pods.map((f) => f.title), [
        "Pods that only CocoaPods gives to target 'Runner': Extra",
        "Pods that only CocoaPods gives to target 'Ext': A",
      ]);
    });

    test('a scheme that does not build Runner gets no Flutter command', () {
      app
        ..iosProject(schemes: {'Runner': migratedIosScheme, 'ImageNotification': extensionScheme})
        ..write('ios/Podfile', template);
      expect(rule('scheme-not-migrated'), isEmpty);
      expect(rule('scheme-without-runner').single.title, contains('ImageNotification'));
    });

    test('the script name outside a prepare pre-action needs a check, not a pass', () {
      app
        ..iosProject(schemes: {'Runner': migratedIosScheme, 'staging': markerInPostActionScheme})
        ..write('ios/Podfile', template);
      final f = rule('scheme-marker-without-pre-action').single;
      expect(f.verdict, Verdict.needsCheck);
      expect(f.file, endsWith('staging.xcscheme'));
      expect(rule('scheme-migrated').single.title, isNot(contains('staging')));
    });

    test('flavor schemes are checked without a Podfile configuration map', () {
      app
        ..iosProject(schemes: {'Runner': plainScheme, 'staging': plainScheme})
        ..write('ios/Podfile', template);
      expect(ios().stage, MigrationStage.podfileOnly);
      expect(rule('scheme-not-migrated').map((f) => f.action), [
        contains('`flutter build ios --config-only`'),
        contains('--flavor staging'),
      ]);
    });

    test(r'$(inherited) takes the project-level value; another reference needs a check', () {
      final withPlatform = template.replaceFirst("# platform :ios, '15.0'", "platform :ios, '15.0'");
      final inherited = pbxproj({'Debug': r'"$(inherited)"'})
          .replaceFirst('buildConfigurations = ();', 'buildConfigurations = (P0);')
          .replaceFirst(
              'objects = {',
              'objects = {\n    P0 = { isa = XCBuildConfiguration; '
                  'buildSettings = { IPHONEOS_DEPLOYMENT_TARGET = 16.0; }; name = Debug; };');
      app
        ..write('ios/Runner.xcodeproj/project.pbxproj', inherited)
        ..write('ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', plainScheme)
        ..write('ios/Podfile', withPlatform);
      expect(rule('podfile-platform').single.verdict, Verdict.notAffected);

      app.write('ios/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': r'"$(APP_MIN_IOS)"'}));
      expect(rule('podfile-platform').single.verdict, Verdict.needsCheck);
    });
  });

  group('platform', () {
    String withPlatform(String version) =>
        template.replaceFirst("# platform :ios, '15.0'", "platform :ios, '$version'");

    test('is affected when a Runner configuration targets less', () {
      app
        ..iosProject(deploymentTarget: '13.0')
        ..write('ios/Podfile', withPlatform('15.0'));
      final f = rule('podfile-platform').single;
      expect(f.verdict, Verdict.affected);
      expect(f.lines, [2]);
      expect(f.action, contains('Minimum Deployments of the Runner target to 15.0'));
      expect(f.action, contains('flutter build ios --config-only'));
      expect(f.detail, contains('every Runner build configuration (3) targets 13.0'));
    });

    test('names only the configurations below the Podfile platform', () {
      app
        ..write('ios/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': '13.0', 'Release': '16.0'}))
        ..write('ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', plainScheme)
        ..write('ios/Podfile', withPlatform('15.0'));
      final f = rule('podfile-platform').single;
      expect(f.verdict, Verdict.affected);
      expect(f.detail, contains('target less: Debug (13.0)'));
      expect(f.detail, isNot(contains('Release')));
    });

    test('is not affected when every configuration already targets it', () {
      app
        ..iosProject(deploymentTarget: '15.0')
        ..write('ios/Podfile', withPlatform('12.0'));
      final f = rule('podfile-platform').single;
      expect(f.verdict, Verdict.notAffected);
      expect(f.action, isNull);
    });

    test('compares versions as numbers', () {
      expect(compareVersions('9.0', '12.0'), lessThan(0));
      expect(compareVersions('12.0', '12'), 0);
      expect(compareVersions('15.0.1', '15.0'), greaterThan(0));
    });

    test('needs a check when the project cannot be read', () {
      app
        ..iosProject()
        ..write('ios/Runner.xcodeproj/project.pbxproj', '{ broken')
        ..write('ios/Podfile', withPlatform('15.0'));
      expect(rule('podfile-platform').single.verdict, Verdict.needsCheck);
    });
  });

  test('flavors: the configuration map, and each scheme without the pre-action', () {
    final configs = [
      for (final f in ['development', 'staging', 'production'])
        for (final b in ['Debug', 'Profile', 'Release']) '$b-$f',
    ];
    var podfile = template;
    for (final c in configs.reversed) {
      podfile = insertAfter(
          podfile, "'Release' => :release,", ["  '$c' => :${c.startsWith('Debug') ? 'debug' : 'release'},"]);
    }
    app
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
    final result = ios();
    expect(result.stage, MigrationStage.podfileAndSwiftPm);

    final map = rule('podfile-build-configurations').single;
    expect(map.verdict, Verdict.notAffected);
    expect(map.lines, hasLength(9));
    expect(map.title, contains('Debug-staging'));

    final schemes = rule('scheme-not-migrated');
    expect(schemes.map((f) => f.file), [
      'ios/Runner.xcodeproj/xcshareddata/xcschemes/production.xcscheme',
      'ios/Runner.xcodeproj/xcshareddata/xcschemes/staging.xcscheme',
    ]);
    expect(schemes.last.action, contains('flutter build ios --config-only --flavor staging'));
    expect(schemes.last.verification, contains('xcode_backend.sh'));
    expect(rule('scheme-migrated').single.title, contains('Runner, development'));
  });

  test('use_modular_headers! goes away with the Podfile', () {
    app
      ..iosProject()
      ..write('ios/Podfile', insertAfter(template, 'use_frameworks!', ['  use_modular_headers!']));
    expect(rule('podfile-modular-headers').single.verdict, Verdict.notAffected);
  });

  test('a preprocessor list of other macros is one general finding that needs a check', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'MY_FEATURE=1']",
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final f = rule('podfile-preprocessor-definitions').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.title, contains('MY_FEATURE=1'));
    expect(ios().findings.where((f) => f.rule == 'podfile-permission-handler'), isEmpty);
  });

  test('a preprocessor list of permission_handler macros with its comments is one permission_handler finding', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      '      # You can remove unused permissions here',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [",
      "        '\$(inherited)',",
      '        ## dart: PermissionGroup.notification',
      "        'PERMISSION_NOTIFICATIONS=1',",
      '      ]',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    // Without pubspec.lock, the permission_handler_apple version is not known.
    final f = rule('podfile-permission-handler').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.title, contains('PERMISSION_NOTIFICATIONS=1'));
    expect(f.action, isNull);
    expect(ios().findings.where((f) => f.rule == 'podfile-preprocessor-definitions'), isEmpty);
    // The comment and every line of the list belong to the finding. A trailing
    // `end` may line up with a template `end` instead, so it is not counted.
    final podfileLines = podfile.split('\n');
    final covered = [for (final n in f.lines) podfileLines[n - 1].trim()];
    expect(covered, containsAll(['# You can remove unused permissions here', "'PERMISSION_NOTIFICATIONS=1',", ']']));
    expect(ios().findings.where((f) => f.rule == 'podfile-comment'), isEmpty);
  });

  test('permission_handler macros that differ per build configuration need a check in every group', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      if config.name == 'Debug'",
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'PERMISSION_CAMERA=1']",
      '      else',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'PERMISSION_CAMERA=0']",
      '      end',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  permission_handler_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "9.6.5"\n')
      ..write('ios/Runner/Info.plist', '<plist version="1.0"><dict><key>CFBundleName</key></dict></plist>');
    // The Debug and the Release line are two groups, one finding each.
    final findings = rule('podfile-permission-handler');
    expect(findings, hasLength(2));
    for (final f in findings) {
      expect(f.verdict, Verdict.needsCheck);
      expect(f.action, isNull);
      expect(f.detail, contains('set to both 1 and 0'));
    }
  });

  test('a macro in a trailing comment is not a macro of the list', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [",
      "        '\$(inherited)',",
      "        'PERMISSION_CAMERA=1', # Previously also 'PERMISSION_MICROPHONE=1'",
      '      ]',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  permission_handler_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "9.6.5"\n')
      ..write('ios/Runner/Info.plist',
          '<plist version="1.0"><dict><key>NSCameraUsageDescription</key><string>x</string></dict></plist>');
    final f = rule('podfile-permission-handler').single;
    expect(f.title, isNot(contains('PERMISSION_MICROPHONE')));
    expect(f.verdict, Verdict.notAffected);
  });

  test('the geolocator macro of the README is one geolocator finding', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    if target.name == "geolocator_apple"',
      '      target.build_configurations.each do |config|',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n');
    final f = rule('podfile-geolocator').single;
    expect(f.verdict, Verdict.affected);
    // The `if target.name` lines belong to the finding, not to another one.
    expect(ios().findings.map((f) => f.rule).toSet(),
        {'plugins-support-swiftpm', 'scheme-not-migrated', 'podfile-geolocator'});
  });

  test('a geolocator block next to a permission_handler block is a finding of its own, in either order', () {
    const geolocator = [
      '    if target.name == "geolocator_apple"',
      '      target.build_configurations.each do |config|',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ];
    const permissions = [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'PERMISSION_CAMERA=1']",
      '    end',
    ];
    for (final (name, first, second) in [
      ('geolocator first', geolocator, permissions),
      ('permissions first', permissions, geolocator)
    ]) {
      app.delete();
      app = FixtureApp()
        ..iosProject()
        ..write('ios/Podfile',
            insertAfter(template, 'flutter_additional_ios_build_settings(target)', [...first, ...second]))
        ..write('pubspec.lock',
            'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n');
      final geo = rule('podfile-geolocator');
      final perm = rule('podfile-permission-handler');
      expect(geo, hasLength(1), reason: name);
      expect(perm, hasLength(1), reason: name);
      expect(geo.single.title, isNot(contains('PERMISSION_CAMERA')), reason: name);
      expect(perm.single.detail, isNot(contains('BYPASS')), reason: name);
      // The code lines of each block belong to its finding. A closing `end`
      // may line up with a template `end` instead, so it is not counted.
      final lines = File('${app.dir.path}/ios/Podfile').readAsStringSync().split('\n');
      List<String> covered(Finding f) => [for (final n in f.lines) lines[n - 1].trim()];
      expect(covered(geo.single), containsAll([geolocator[0].trim(), geolocator[2].trim()]), reason: name);
      expect(covered(perm.single), contains(permissions[1].trim()), reason: name);
      expect(ios().findings.where((f) => f.rule == 'podfile-unknown'), isEmpty, reason: name);
    }
  });

  test('the geolocator macro for other targets than geolocator_apple keeps the general finding', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    unless target.name == "geolocator_apple"',
      '      target.build_configurations.each do |config|',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n');
    expect(rule('podfile-geolocator'), isEmpty);
    expect(rule('podfile-preprocessor-definitions').single.verdict, Verdict.needsCheck);
  });

  test('the geolocator rule reads only a list for every pod target or the README guard', () {
    const lock = 'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n'
        '    source: hosted\n    version: "2.4.4"\n';
    const setting = "config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', ";
    // The else branch of the README guard sets the macro for other pods.
    final elseBranch = [
      '    if target.name == "geolocator_apple"',
      '      puts target.name',
      '    else',
      '      target.build_configurations.each do |config|',
      "        ${setting}'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ];
    app
      ..iosProject()
      ..write('ios/Podfile', insertAfter(template, 'flutter_additional_ios_build_settings(target)', elseBranch))
      ..write('pubspec.lock', lock);
    expect(rule('podfile-geolocator'), isEmpty);

    // Any other condition around the list keeps the general finding.
    for (final condition in ["if target.name != 'geolocator_apple'", "if config.name == 'Debug'"]) {
      app.delete();
      app = FixtureApp()
        ..iosProject()
        ..write(
            'ios/Podfile',
            insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
              '    target.build_configurations.each do |config|',
              '      $condition',
              "        ${setting}'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
              '      end',
              '    end',
            ]))
        ..write('pubspec.lock', lock);
      expect(rule('podfile-geolocator'), isEmpty, reason: condition);
    }

    // A 0 for another pod target does not conflict with the 1 for geolocator_apple.
    final twoGuards = [
      '    if target.name == "geolocator_apple"',
      '      target.build_configurations.each do |config|',
      "        ${setting}'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
      '    if target.name == "other_pod"',
      '      target.build_configurations.each do |config|',
      "        ${setting}'BYPASS_PERMISSION_LOCATION_ALWAYS=0']",
      '      end',
      '    end',
    ];
    app.delete();
    app = FixtureApp()
      ..iosProject()
      ..write('ios/Podfile', insertAfter(template, 'flutter_additional_ios_build_settings(target)', twoGuards))
      ..write('pubspec.lock', lock);
    final f = rule('podfile-geolocator').single;
    expect(f.verdict, Verdict.affected);
    expect(f.action, isNotNull);
  });

  test('comments above, inside, and after the README guard stay with the geolocator finding', () {
    final block = [
      '    # Skip the "Always" request: we ask only if the user opens the map',
      '    if target.name == "geolocator_apple" # geolocator README',
      '      # Set it if the app never needs background location',
      '      target.build_configurations.each do |config|',
      "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=1']",
      '      end',
      '    end',
    ];
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', block);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n');
    final f = rule('podfile-geolocator').single;
    expect(f.verdict, Verdict.affected);
    final lines = podfile.split('\n');
    final covered = [for (final n in f.lines) lines[n - 1].trim()];
    expect(covered, containsAll([block[0].trim(), block[1].trim(), block[2].trim()]));
    for (final other in ['podfile-preprocessor-definitions', 'podfile-unknown', 'podfile-comment']) {
      expect(rule(other), isEmpty, reason: other);
    }
  });

  test('a macro defined without a value is a macro of the list, not the build setting name', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= ['\$(inherited)', 'BYPASS_PERMISSION_LOCATION_ALWAYS=0', 'MY_FEATURE']",
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile)
      ..write('pubspec.lock',
          'packages:\n  geolocator_apple:\n    description:\n      url: "https://pub.dev"\n    source: hosted\n    version: "2.4.4"\n');
    final f = rule('podfile-geolocator').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.detail, contains('MY_FEATURE'));
    expect(f.detail, isNot(contains('GCC_PREPROCESSOR_DEFINITIONS,')));
  });

  test('the global that selects Analytics without the ad ID is a firebase_analytics finding', () {
    const lock = 'packages:\n  firebase_analytics:\n    description:\n      url: "https://pub.dev"\n'
        '    source: hosted\n    version: "13.1.0"\n';
    // The podspec checks `defined?`, so false selects it too.
    for (final line in [
      r'$FirebaseAnalyticsWithoutAdIdSupport = true',
      r'$FirebaseAnalyticsWithoutAdIdSupport = false # set for review',
    ]) {
      app.delete();
      app = FixtureApp()
        ..iosProject()
        ..write('ios/Podfile', '$line\n$template')
        ..write('pubspec.lock', lock);
      final f = rule('podfile-firebase-analytics').single;
      expect(f.verdict, Verdict.affected, reason: line);
      expect(f.lines, [1], reason: line);
      expect(rule('podfile-unknown'), isEmpty, reason: line);
    }
  });

  test('another global, or the analytics global inside a block, keeps the general finding', () {
    for (final podfile in [
      '\$Foo = 1\n$template',
      "\$FirebaseAnalyticsWithoutAdIdSupport = true if ENV['NO_AD_ID'] == '1'\n$template",
      '\$FirebaseAnalyticsWithoutAdIdSupport = ENV.key?("NO_AD_ID")\n$template',
      insertAfter(template, 'flutter_additional_ios_build_settings(target)',
          [r'    $FirebaseAnalyticsWithoutAdIdSupport = true']),
    ]) {
      app.delete();
      app = FixtureApp()
        ..iosProject()
        ..write('ios/Podfile', podfile);
      expect(rule('podfile-firebase-analytics'), isEmpty);
      expect(rule('podfile-unknown'), hasLength(1));
    }
  });

  test('a post_install deployment target floor is not affected', () {
    final podfile = insertAfter(template, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 14.0",
      "        config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'",
      '      end',
      '    end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final f = rule('podfile-pod-deployment-target').single;
    expect(f.verdict, Verdict.notAffected);
    final podfileLines = podfile.split('\n');
    final covered = [for (final n in f.lines) podfileLines[n - 1].trim()];
    expect(covered, containsAll(["config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'"]));
    expect(ios().findings.map((f) => f.rule), isNot(contains('podfile-unknown')));
  });

  test('an xcodeproj script is one finding that needs a check', () {
    final podfile = insertAfter(template, 'post_install do |installer|', [
      "  require 'xcodeproj'",
      "  project = Xcodeproj::Project.open(File.join(__dir__, 'Runner.xcodeproj'))",
      "  runner = project.targets.find { |t| t.name == 'Runner' }",
      '  if runner',
      "    runner.build_phases.select { |p| p.name == 'Upload Symbols' }.each(&:remove_from_project)",
      '    project.save',
      '  end',
    ]);
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final f = rule('podfile-xcodeproj-script').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.lines, hasLength(7));
    expect(rule('podfile-unknown'), isEmpty);
  });

  test('a pod in a target nested in an extension target is for the nested target', () {
    final podfile = [
      template,
      "target 'Ext' do",
      "  pod 'Firebase/Messaging'",
      "  target 'ExtTests' do",
      "    pod 'Nimble'",
      '  end',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    expect(rule('podfile-target-pods').map((f) => f.title), [
      "Pods that only CocoaPods gives to target 'Ext': Firebase/Messaging",
      "Pods that only CocoaPods gives to target 'ExtTests': Nimble",
    ]);
    // The `end` of the nested block does not become a finding of its own.
    expect(rule('podfile-target-settings'), isEmpty);
  });

  test('a nested target without pods of its own needs a check, as it may inherit them', () {
    final podfile = [
      template,
      "target 'Ext' do",
      "  pod 'Firebase/Messaging'",
      "  target 'ExtTests' do",
      '    inherit! :complete',
      '  end',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final f = rule('podfile-nested-target').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.title, contains("'ExtTests'"));
    expect(f.action, isNull);
    expect(rule('podfile-target-settings'), isEmpty);
  });

  test('settings of the outer target after a nested block are not a nested target', () {
    final podfile = [
      template,
      "target 'Ext' do",
      "  pod 'Firebase/Messaging'",
      "  target 'ExtTests' do",
      "    pod 'Nimble'",
      '  end',
      '  use_frameworks!',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    expect(rule('podfile-nested-target'), isEmpty);
  });

  test('a nested target with pods of its own also says it may inherit pods', () {
    final podfile = [
      template,
      "target 'Ext' do",
      "  pod 'Firebase/Messaging'",
      "  target 'ExtTests' do",
      "    pod 'Nimble'",
      '  end',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final nested = rule('podfile-target-pods').singleWhere((f) => f.title.contains("'ExtTests'"));
    expect(nested.detail, contains("pods of target 'Ext'"));
    final outer = rule('podfile-target-pods').singleWhere((f) => f.title.contains("'Ext':"));
    expect(outer.detail, isNot(contains('nested')));
  });

  test('a comment above a nested target declaration does not hide it', () {
    final podfile = template.replaceFirst("target 'Runner' do",
        "target 'Runner' do\n  # an extra target\n  target 'RunnerExtra' do\n    inherit! :complete\n  end");
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    expect(rule('podfile-nested-target').single.title, contains("'RunnerExtra' is nested in target 'Runner'"));
  });

  test('a nested target still reports code that no rule knows', () {
    final podfile = [
      template,
      "target 'Ext' do",
      "  target 'ExtTests' do",
      "    script_phase :name => 'Hook', :script => 'echo hi'",
      '  end',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    expect(rule('podfile-nested-target').single.detail, contains('script_phase'));
  });

  test('an extension target with pods is affected; a test target without pods is not', () {
    final podfile = [
      template,
      "target 'ImageNotification' do",
      '  use_frameworks! :linkage => :static',
      "  pod 'GoogleUtilities'",
      "  pod 'Firebase/Messaging'",
      'end',
      "target 'RunnerUITests' do",
      '  inherit! :complete',
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile);
    final pods = rule('podfile-target-pods').single;
    expect(pods.verdict, Verdict.affected);
    expect(pods.title, contains('GoogleUtilities, Firebase/Messaging'));
    expect(pods.action, contains('Add Package Dependency'));
    expect(pods.lines, hasLength(5));
    expect(rule('podfile-target-settings').single.title, contains('RunnerUITests'));
  });

  test('an unknown hand edit needs a check', () {
    app
      ..iosProject()
      ..write('ios/Podfile', insertAfter(template, 'flutter_ios_podfile_setup', [r"$static_framework = ['Thing']"]));
    final f = rule('podfile-unknown').single;
    expect(f.verdict, Verdict.needsCheck);
    expect(f.action, isNull);
  });

  test('after CocoaPods removal: leftover Pods includes, and schemes without the pre-action', () {
    app
      ..iosProject(schemes: {'Runner': plainScheme})
      ..write('ios/Flutter/Debug.xcconfig',
          '#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.debug.xcconfig"\n#include "Generated.xcconfig"\n')
      ..write('ios/Flutter/Release.xcconfig', '#include "Generated.xcconfig"\n');
    final result = ios();
    expect(result.stage, MigrationStage.noPodfile);
    final f = rule('xcconfig-pods-include').single;
    expect(f.file, 'ios/Flutter/Debug.xcconfig');
    expect(f.lines, [1]);
    expect(f.verdict, Verdict.affected);
    expect(rule('scheme-not-migrated').single.action, contains('`flutter build ios --config-only`'));
  });

  test('macOS uses its own commands and marker', () {
    app
      ..write(
          'macos/Runner.xcodeproj/project.pbxproj', pbxproj({'Debug': '10.15'}, setting: 'MACOSX_DEPLOYMENT_TARGET'))
      ..write('macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
          migratedIosScheme.replaceAll(iosRunnerId, macosRunnerId))
      // The 3.50.0 macOS template already says 12.0, so 13.0 is the hand edit.
      ..write('macos/Podfile', podfileTemplate('macos').replaceFirst("platform :osx, '12.0'", "platform :osx, '13.0'"));
    final mac = audit(app.dir).platforms.singleWhere((p) => p.platform == ApplePlatform.macos);
    final platform = mac.findings.singleWhere((f) => f.rule == 'podfile-platform');
    expect(platform.verdict, Verdict.affected);
    expect(platform.action, contains('flutter build macos --config-only'));
    expect(mac.stage, MigrationStage.podfileOnly, reason: 'xcode_backend.sh does not migrate a macOS scheme');
  });

  test('an app without Xcode projects gives no findings', () {
    final platforms = audit(app.dir).platforms;
    expect(platforms.map((p) => p.stage), everyElement(MigrationStage.noXcodeProject));
    expect(platforms.map((p) => p.findings), everyElement(isEmpty));
  });

  test('a Podfile without an Xcode project needs a check', () {
    app.write('ios/Podfile', template);

    final result = ios();
    expect(result.stage, MigrationStage.noXcodeProject);
    final finding = result.findings.single;
    expect(finding.rule, 'xcode-project-missing');
    expect(finding.file, 'ios/Podfile');
    expect(finding.verdict, Verdict.needsCheck);
    expect(finding.detail, contains('full Flutter app root'));
    expect(finding.action, isNull);
  });

  test('every source id that a finding cites exists', () {
    final podfile = [
      insertAfter(template, 'use_frameworks!', ['  use_modular_headers!', "  pod 'Extra'"]),
      "target 'Ext' do",
      "  pod 'A'",
      'end',
    ].join('\n');
    app
      ..iosProject()
      ..write('ios/Podfile', podfile.replaceFirst("# platform :ios, '15.0'", "platform :ios, '15.0'"));
    final cited = {for (final f in ios().findings) ...f.sources};
    expect(cited, isNotEmpty);
    expect(sources.keys, containsAll(cited));
  });
}
