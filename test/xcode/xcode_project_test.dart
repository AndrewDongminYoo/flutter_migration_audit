import 'dart:io';

import 'package:flutter_migration_audit/src/podfile/podfile_template.dart';
import 'package:flutter_migration_audit/src/xcode/openstep_plist.dart';
import 'package:flutter_migration_audit/src/xcode/xcode_project.dart';
import 'package:test/test.dart';

/// A trimmed `project.pbxproj` with the shape Xcode writes: a Runner target
/// with three configurations, one of which inherits the deployment target
/// from the project level.
const _pbxproj = r'''
// !$*UTF8*$!
{
	archiveVersion = 1;
	objects = {

/* Begin PBXNativeTarget section */
		97C146ED1CF9000F007C117D /* Runner */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 97C147051CF9000F007C117D /* Build configuration list for PBXNativeTarget "Runner" */;
			name = Runner;
			productName = Runner;
		};
		331C8080294A63A400263BE5 /* RunnerTests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 331C8087294A63A400263BE5;
			name = RunnerTests;
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		97C146E61CF9000F007C117D /* Project object */ = {
			isa = PBXProject;
			buildConfigurationList = 97C146E91CF9000F007C117D /* Build configuration list for PBXProject "Runner" */;
		};
/* End PBXProject section */

/* Begin XCBuildConfiguration section */
		97C147031CF9000F007C117D /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				IPHONEOS_DEPLOYMENT_TARGET = 13.0;
				"OTHER_LDFLAGS[arch=*]" = "-ObjC";
			};
			name = Debug;
		};
		97C147041CF9000F007C117D /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				IPHONEOS_DEPLOYMENT_TARGET = 13.0;
			};
			name = Release;
		};
		97C147061CF9000F007C117D /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				PRODUCT_BUNDLE_IDENTIFIER = com.example.app;
			};
			name = Debug;
		};
		97C147071CF9000F007C117D /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				INFOPLIST_FILE = "Runner/Info.plist";
			};
			name = Release;
		};
		97C147081CF9000F007C117D /* Debug-staging */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				INFOPLIST_FILE = "Runner/Info.plist";
			};
			name = "Debug-staging";
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		97C146E91CF9000F007C117D /* Build configuration list for PBXProject "Runner" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				97C147031CF9000F007C117D /* Debug */,
				97C147041CF9000F007C117D /* Release */,
			);
		};
		97C147051CF9000F007C117D /* Build configuration list for PBXNativeTarget "Runner" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				97C147061CF9000F007C117D /* Debug */,
				97C147071CF9000F007C117D /* Release */,
				97C147081CF9000F007C117D /* Debug-staging */,
			);
		};
/* End XCConfigurationList section */
	};
	rootObject = 97C146E61CF9000F007C117D /* Project object */;
}
''';

void main() {
  group('parseOpenStepPlist', () {
    test('reads dictionaries, arrays, quoted and bare strings, and skips comments', () {
      final value = parseOpenStepPlist('{ a = 1; "b c" = ( x, "y z", ); d = { e = "say \\"hi\\""; }; /* c */ }');
      expect(value, {
        'a': '1',
        'b c': ['x', 'y z'],
        'd': {'e': 'say "hi"'},
      });
    });

    test('rejects broken input', () {
      expect(() => parseOpenStepPlist('{ a = 1 '), throwsFormatException);
    });
  });

  group('runnerConfigurations', () {
    test('reads each Runner configuration, falling back to the project level', () {
      final configs = runnerConfigurations(_pbxproj, ApplePlatform.ios)!;
      expect(configs.map((c) => c.name), ['Debug', 'Release', 'Debug-staging']);
      expect(configs.map((c) => c.deploymentTarget), ['13.0', '15.0', null]);
    });

    test('reads the target xcconfig before the project level, and an unreadable one is unknown', () {
      final dir = Directory.systemTemp.createTempSync('fma_xcconfig_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // The Debug configuration of Runner gets a base xcconfig that includes
      // another file setting the deployment target.
      final withBase = _pbxproj
          .replaceFirst(
            '97C147061CF9000F007C117D /* Debug */ = {',
            '97C147061CF9000F007C117D /* Debug */ = { baseConfigurationReference = F1;',
          )
          .replaceFirst(
            '/* Begin PBXNativeTarget section */',
            'G1 = { isa = PBXGroup; children = ( F1 ); name = Flutter; sourceTree = "<group>"; };\n'
                'F1 = { isa = PBXFileReference; path = Flutter/Debug.xcconfig; sourceTree = "<group>"; };\n'
                '/* Begin PBXNativeTarget section */',
          );
      File('${dir.path}/Flutter/Debug.xcconfig')
        ..createSync(recursive: true)
        ..writeAsStringSync('#include? "Pods/missing.xcconfig"\n#include "Extra.xcconfig"\n');
      File('${dir.path}/Flutter/Extra.xcconfig').writeAsStringSync('IPHONEOS_DEPLOYMENT_TARGET = 16.0 // pods\n');

      final configs = runnerConfigurations(withBase, ApplePlatform.ios, projectRoot: dir.path)!;
      expect(configs.first.deploymentTarget, '16.0', reason: 'target xcconfig beats the project level (13.0)');

      File('${dir.path}/Flutter/Extra.xcconfig').deleteSync();
      final unreadable = runnerConfigurations(withBase, ApplePlatform.ios, projectRoot: dir.path)!;
      expect(unreadable.first.isNumeric, isFalse, reason: 'a missing #include makes the value unknown');
    });

    test('returns null when there is no Runner target', () {
      final noRunner = _pbxproj.replaceAll('name = Runner;', 'name = App;');
      expect(runnerConfigurations(noRunner, ApplePlatform.ios), isNull);
    });
  });

  group('readXcodeProject', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fma_xcode_'));
    tearDown(() => dir.deleteSync(recursive: true));

    void write(String path, String content) => File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    test('finds schemes and whether SwiftPM migrated them', () {
      write('Runner.xcodeproj/project.pbxproj', _pbxproj);
      write(
          'Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
          '<Scheme><BuildAction><PreActions><ExecutionAction><ActionContent '
              'title = "Run Prepare Flutter Framework Script" '
              'scriptText = "/bin/sh &quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot; prepare&#10;">'
              '</ActionContent></ExecutionAction></PreActions>'
              '<BuildableReference BlueprintIdentifier = "97C146ED1CF9000F007C117D" BlueprintName = "Runner">'
              '</BuildableReference></BuildAction></Scheme>');
      write('Runner.xcodeproj/xcshareddata/xcschemes/staging.xcscheme', '<Scheme></Scheme>');

      final project = readXcodeProject(dir, ApplePlatform.ios);
      expect(project.schemes.map((s) => '${s.name}:${s.migrated}:${s.buildsRunner}'),
          ['Runner:true:true', 'staging:false:false']);
      expect(project.configurations, hasLength(3));
    });

    test('readScheme: a prepare script outside the build pre-actions does not count', () {
      const post = '<Scheme><BuildAction><PostActions><ActionContent scriptText = "xcode_backend.sh prepare">'
          '</ActionContent></PostActions></BuildAction></Scheme>';
      final s = readScheme('x', 'x', post, ApplePlatform.ios);
      expect(s.migrated, isFalse);
      expect(s.markerElsewhere, isTrue);
    });

    test('readScheme: the script and the word prepare in separate commands do not count', () {
      const separate = '<Scheme><BuildAction><PreActions><ActionContent '
          'scriptText = "&quot;\$FLUTTER_ROOT/bin/xcode_backend.sh&quot; build&#10;echo prepare&#10;">'
          '</ActionContent></PreActions></BuildAction></Scheme>';
      final s = readScheme('x', 'x', separate, ApplePlatform.ios);
      expect(s.migrated, isFalse);
      expect(s.markerElsewhere, isTrue);
    });

    test('readScheme: matches attributes without spaces around =', () {
      const tight = '<Scheme><BuildAction><PreActions><ActionContent '
          'scriptText="&quot;\$FLUTTER_ROOT/bin/xcode_backend.sh&quot; prepare">'
          '<BuildableReference BlueprintIdentifier="R1"></BuildableReference>'
          '</ActionContent></PreActions></BuildAction></Scheme>';
      final s = readScheme('x', 'x', tight, ApplePlatform.ios, runnerId: 'R1');
      expect(s.migrated, isTrue);
      expect(s.buildsRunner, isTrue);
    });

    test('readScheme: a pre-action that runs the script without prepare does not count', () {
      const build = '<Scheme><BuildAction><PreActions><ActionContent scriptText = "xcode_backend.sh build">'
          '</ActionContent></PreActions></BuildAction></Scheme>';
      expect(readScheme('x', 'x', build, ApplePlatform.ios).migrated, isFalse);
    });

    test('readScheme: without a Runner id, BlueprintName stands in', () {
      const scheme = '<Scheme><BuildableReference BlueprintName = "Runner"></BuildableReference></Scheme>';
      expect(readScheme('x', 'x', scheme, ApplePlatform.ios).buildsRunner, isTrue);
      expect(readScheme('x', 'x', scheme, ApplePlatform.ios, runnerId: 'OTHER').buildsRunner, isFalse);
    });

    test('a macOS scheme counts as migrated only with macos_assemble.sh', () {
      write('Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', 'xcode_backend.sh');
      expect(readXcodeProject(dir, ApplePlatform.macos).schemes.single.migrated, isFalse);
    });

    test('a missing project gives no configurations and no schemes', () {
      final project = readXcodeProject(dir, ApplePlatform.ios);
      expect(project.configurations, isNull);
      expect(project.schemes, isEmpty);
    });
  });
}
