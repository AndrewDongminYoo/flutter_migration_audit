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

    test('requires a comma between array elements', () {
      expect(() => parseOpenStepPlist('( C1 C2 )'), throwsFormatException);
      expect(parseOpenStepPlist('()'), isEmpty);
      expect(parseOpenStepPlist('( C1 )'), ['C1']);
      expect(parseOpenStepPlist('( C1, )'), ['C1']);
    });

    test(r'decodes \U escapes in quoted strings', () {
      expect(parseOpenStepPlist(r'"Flutter/\U00E9.xcconfig"'), 'Flutter/é.xcconfig');
      expect(parseOpenStepPlist(r'"say \"hi\""'), 'say "hi"');
    });
  });

  group('runnerConfigurations', () {
    test('reads each Runner configuration, falling back to the project level', () {
      final configs = runnerConfigurations(_pbxproj, ApplePlatform.ios)!;
      expect(configs.map((c) => c.name), ['Debug', 'Release', 'Debug-staging']);
      expect(configs.map((c) => c.deploymentTarget), ['13.0', '15.0', null]);
    });

    // The Debug configuration of Runner gets the base xcconfig
    // `Flutter/Debug.xcconfig`.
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

    /// A temporary `ios` directory whose `Flutter/Debug.xcconfig` is [debug].
    Directory projectWith(String debug) {
      final dir = Directory.systemTemp.createTempSync('fma_xcconfig_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/Flutter/Debug.xcconfig')
        ..createSync(recursive: true)
        ..writeAsStringSync(debug);
      return dir;
    }

    RunnerConfiguration debugOf(Directory dir) =>
        runnerConfigurations(withBase, ApplePlatform.ios, projectRoot: dir.path)!.first;

    test('reads the target xcconfig before the project level, and an unreadable one is unknown', () {
      // The base xcconfig includes another file that sets the deployment target.
      final dir = projectWith('#include? "Pods/missing.xcconfig"\n#include "Extra.xcconfig"\n');
      File('${dir.path}/Flutter/Extra.xcconfig').writeAsStringSync('IPHONEOS_DEPLOYMENT_TARGET = 16.0 // pods\n');
      expect(debugOf(dir).deploymentTarget, '16.0', reason: 'target xcconfig beats the project level (13.0)');

      File('${dir.path}/Flutter/Extra.xcconfig').deleteSync();
      expect(debugOf(dir).isNumeric, isFalse, reason: 'a missing #include makes the value unknown');
    });

    test('an absolute include path is used as it is', () {
      final shared = Directory.systemTemp.createTempSync('fma_shared_');
      addTearDown(() => shared.deleteSync(recursive: true));
      File('${shared.path}/Shared.xcconfig').writeAsStringSync('IPHONEOS_DEPLOYMENT_TARGET = 14.0\n');
      expect(debugOf(projectWith('#include "${shared.path}/Shared.xcconfig"\n')).deploymentTarget, '14.0');
    });

    test('a conditional setting stays unknown after a later plain assignment', () {
      final dir = projectWith('IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*] = 13.0\nIPHONEOS_DEPLOYMENT_TARGET = 16.0\n');
      expect(debugOf(dir).isNumeric, isFalse);
    });

    test('a conditional setting in the target is not replaced by the project value', () {
      // Runner's Debug has no plain value; the project's Debug says 13.0.
      final qualified = _pbxproj.replaceFirst(
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.app;',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.app; "IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*]" = 12.0;',
      );
      expect(runnerConfigurations(qualified, ApplePlatform.ios)!.first.isNumeric, isFalse);
    });

    test('a setting with more than one qualifier makes the value unknown', () {
      final dir = projectWith('IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*][arch=arm64] = 13.0\n');
      expect(debugOf(dir).isNumeric, isFalse);
    });

    test('an xcconfig that exists but cannot be read makes the value unknown', () {
      final dir = projectWith('IPHONEOS_DEPLOYMENT_TARGET = 16.0\n');
      final debug = File('${dir.path}/Flutter/Debug.xcconfig');
      Process.runSync('chmod', ['000', debug.path]);
      addTearDown(() => Process.runSync('chmod', ['644', debug.path]));
      try {
        debug.readAsStringSync();
        markTestSkipped('the file is still readable (for example as root)');
        return;
      } on FileSystemException {
        // The precondition holds.
      }
      expect(debugOf(dir).isNumeric, isFalse);
    }, testOn: '!windows');

    test('finds the app target by the template id, even when it is renamed', () {
      final renamed = _pbxproj.replaceAll('name = Runner;', 'name = MaidKit;');
      expect(runnerConfigurations(renamed, ApplePlatform.ios)!.map((c) => c.deploymentTarget), ['13.0', '15.0', null]);
      expect(hasFlutterRunnerTarget(renamed, ApplePlatform.ios), isTrue);
      expect(flutterAppTargetName(renamed, ApplePlatform.ios), 'MaidKit');
    });

    test('the app target name is Runner without a target with the template id', () {
      expect(flutterAppTargetName(_pbxproj, ApplePlatform.ios), 'Runner');
      final otherId = _pbxproj
          .replaceAll('name = Runner;', 'name = MaidKit;')
          .replaceAll('97C146ED1CF9000F007C117D', '97C146ED1CF9000F007C1000');
      expect(flutterAppTargetName(otherId, ApplePlatform.ios), 'Runner');
    });

    test('without the template id, a target named Runner stands in for the deployment target', () {
      final otherId = _pbxproj.replaceAll('97C146ED1CF9000F007C117D', '97C146ED1CF9000F007C1000');
      expect(runnerConfigurations(otherId, ApplePlatform.ios), hasLength(3));
      expect(hasFlutterRunnerTarget(otherId, ApplePlatform.ios), isFalse);
    });

    test('returns null when there is no Runner target', () {
      final noRunner = _pbxproj
          .replaceAll('name = Runner;', 'name = App;')
          .replaceAll('97C146ED1CF9000F007C117D', '97C146ED1CF9000F007C1000');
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

    String preAction(String script) => '<Scheme><BuildAction><PreActions><ActionContent '
        'scriptText = "$script"></ActionContent></PreActions></BuildAction></Scheme>';

    test('a macOS scheme counts as migrated only with macos_assemble.sh', () {
      const quoted = '&quot;\$FLUTTER_ROOT&quot;/packages/flutter_tools/bin';
      write('Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', preAction('$quoted/xcode_backend.sh prepare'));
      expect(readXcodeProject(dir, ApplePlatform.macos).schemes.single.migrated, isFalse);
      write('Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme', preAction('$quoted/macos_assemble.sh prepare'));
      expect(readXcodeProject(dir, ApplePlatform.macos).schemes.single.migrated, isTrue);
    });

    test('readScheme: only a command that runs the script counts', () {
      const path = '&quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot;';
      for (final script in [
        '$path prepare',
        '/bin/sh $path prepare&#10;',
        '  $path prepare # Flutter',
        '$path prepare; echo ok',
        'echo Preparing; $path prepare',
      ]) {
        expect(readScheme('x', 'x', preAction(script), ApplePlatform.ios).migrated, isTrue, reason: script);
      }
      for (final script in ['echo $path prepare', '# /bin/sh $path prepare', 'echo done&#10;# $path prepare']) {
        final s = readScheme('x', 'x', preAction(script), ApplePlatform.ios);
        expect(s.migrated, isFalse, reason: script);
        expect(s.markerElsewhere, isTrue, reason: script);
      }
    });

    test('readScheme: variable assignments before the command are skipped', () {
      const path = '&quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot;';
      // A form seen in a public app (see #56).
      const assigned = 'ARCHS=&quot;\${ARCHS_STANDARD:-\$ARCHS}&quot; ONLY_ACTIVE_ARCH=NO /bin/sh $path prepare';
      expect(readScheme('x', 'x', preAction(assigned), ApplePlatform.ios).migrated, isTrue);
      final echo = readScheme('x', 'x', preAction('FOO=1 echo $path prepare'), ApplePlatform.ios);
      expect(echo.migrated, isFalse);
      expect(echo.markerElsewhere, isTrue);
      // A quoted word is a command name, not an assignment.
      final quoted = readScheme('x', 'x', preAction('&quot;FOO=1&quot; /bin/sh $path prepare'), ApplePlatform.ios);
      expect(quoted.migrated, isFalse);
    });

    test('readScheme: a backslash outside quotes escapes the next character', () {
      const path = '&quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot;';
      // The escaped space keeps the path in the value of FLAGS.
      for (final script in [
        r'FLAGS=foo\ '
            '$path prepare',
        r'echo ignored\; xcode_backend.sh prepare',
        // An assignment with a command substitution, a backtick or a
        // backslash is not skipped; the scheme then needs a check.
        r'FLAGS=$(echo xcode_backend.sh prepare ignored)',
        r'FLAGS=&quot;\&quot; xcode_backend.sh prepare ignored&quot;',
        'FLAGS=`echo` xcode_backend.sh prepare',
        // Nested quotes in a substitution can look like a later command.
        r'FLAGS=&quot;$(echo &quot;foo; ARCHS=arm64 xcode_backend.sh prepare bar&quot;)&quot;',
        // So can a separator in a parameter expansion.
        r'FLAGS=${FLAGS:-foo; ARCHS=arm64 xcode_backend.sh prepare bar}',
        r'FLAGS=&quot;${X:-&quot;a; ARCHS=1 xcode_backend.sh prepare&quot;}&quot;',
      ]) {
        final s = readScheme('x', 'x', preAction(script), ApplePlatform.ios);
        expect(s.migrated, isFalse, reason: script);
        expect(s.markerElsewhere, isTrue, reason: script);
      }
    });

    test('readScheme: text inside another attribute value is not an attribute', () {
      const inTitle = '<Scheme><BuildAction><PreActions><ActionContent '
          "title = \"scriptText='/bin/sh xcode_backend.sh prepare'\" scriptText = \"echo hi\">"
          '<BuildableReference BuildableName = "BlueprintIdentifier=\'R1\'" BlueprintIdentifier = "E1">'
          '</BuildableReference></ActionContent></PreActions></BuildAction></Scheme>';
      final s = readScheme('x', 'x', inTitle, ApplePlatform.ios, runnerId: 'R1');
      expect(s.migrated, isFalse);
      expect(s.buildsRunner, isFalse);
    });

    test('readScheme: attributes in single quotes are read', () {
      // A form seen in a public app (see #56).
      const scheme = "<Scheme><BuildAction buildImplicitDependencies='YES'><PreActions><ExecutionAction>"
          "<ActionContent title='Run Prepare Flutter Framework Script' scriptText='/bin/sh "
          "&quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot; prepare&#10;'>"
          "<EnvironmentBuildable><BuildableReference BuildableIdentifier='primary' BlueprintIdentifier='R1' "
          "BlueprintName='Runner'> </BuildableReference></EnvironmentBuildable>"
          '</ActionContent></ExecutionAction></PreActions></BuildAction></Scheme>';
      final s = readScheme('x', 'x', scheme, ApplePlatform.ios, runnerId: 'R1');
      expect(s.migrated, isTrue);
      expect(s.buildsRunner, isTrue);
      expect(readScheme('x', 'x', scheme, ApplePlatform.ios).buildsRunner, isTrue, reason: 'BlueprintName fallback');
    });

    test('readScheme: a commented-out element does not count', () {
      const scheme = '<Scheme><!-- <BuildableReference BlueprintIdentifier = "R1"></BuildableReference> -->'
          '<BuildableReference BlueprintIdentifier = "E1"></BuildableReference></Scheme>';
      expect(readScheme('x', 'x', scheme, ApplePlatform.ios, runnerId: 'R1').buildsRunner, isFalse);
      expect(readScheme('x', 'x', scheme, ApplePlatform.ios, runnerId: 'E1').buildsRunner, isTrue);
    });

    test('a missing project gives no configurations and no schemes', () {
      final project = readXcodeProject(dir, ApplePlatform.ios);
      expect(project.configurations, isNull);
      expect(project.schemes, isEmpty);
    });

    test('xcodeProjectNames lists the projects that Flutter can pick, without hidden ones', () {
      write('MaidKit.xcodeproj/project.pbxproj', _pbxproj);
      write('.Old.xcodeproj/project.pbxproj', _pbxproj);
      expect(xcodeProjectNames(dir), ['MaidKit']);
      // Flutter lists files too, so a file with the extension is a candidate.
      write('notes.xcodeproj', 'a file, not a project');
      expect(xcodeProjectNames(dir), ['MaidKit', 'notes']);
    });

    test('a renamed project is read under its own name', () {
      write('MaidKit.xcodeproj/project.pbxproj', _pbxproj.replaceAll('name = Runner;', 'name = MaidKit;'));
      write('MaidKit.xcodeproj/xcshareddata/xcschemes/MaidKit.xcscheme',
          '<Scheme><BuildableReference BlueprintIdentifier = "97C146ED1CF9000F007C117D"></BuildableReference></Scheme>');
      final project = readXcodeProject(dir, ApplePlatform.ios, name: 'MaidKit');
      expect(project.pbxprojPath, endsWith('MaidKit.xcodeproj/project.pbxproj'));
      expect(project.configurations, hasLength(3));
      expect(project.hasRunnerTarget, isTrue);
      expect(project.schemes.single.buildsRunner, isTrue);
    });

    test('a scheme builds Runner only through the template id, as Flutter reads it', () {
      write('Runner.xcodeproj/project.pbxproj',
          _pbxproj.replaceAll('97C146ED1CF9000F007C117D', '97C146ED1CF9000F007C1000'));
      write(
          'Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
          '<Scheme><BuildableReference BlueprintIdentifier = "97C146ED1CF9000F007C1000" BlueprintName = "Runner">'
              '</BuildableReference></Scheme>');
      final project = readXcodeProject(dir, ApplePlatform.ios);
      expect(project.hasRunnerTarget, isFalse);
      expect(project.schemes.single.buildsRunner, isFalse);
    });
  });
}
