import 'dart:io';

import 'package:flutter_migration_audit/src/edge_to_edge/qualifiers.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/rules.dart' as edge;
import 'package:flutter_migration_audit/src/edge_to_edge/signals.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/xml_events.dart';
import 'package:test/test.dart';

void main() {
  test('discover finds nothing below a missing path or a plain file, like Python', () {
    final base = Directory.systemTemp.createTempSync('fma_discover_');
    addTearDown(() => base.deleteSync(recursive: true));
    final file = File('${base.path}/plain.txt')..writeAsStringSync('x');
    for (final root in ['${base.path}/missing', file.path]) {
      final inputs = discover(root);
      expect(inputs.toJson(), AppInputs().toJson(), reason: root);
    }
  });

  group('app input discovery', () {
    late Directory app;

    setUp(() {
      app = Directory.systemTemp.createTempSync('fma_app_inputs_');
      addTearDown(() => app.deleteSync(recursive: true));
    });

    void write(String path, String contents) {
      File('${app.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    test('a nested example app cannot override the main app Gradle file', () {
      write('android/app/build.gradle', 'targetSdk = flutter.targetSdkVersion');
      write('example/android/app/build.gradle', 'targetSdk 34');
      write('example/android/app/src/main/AndroidManifest.xml', '<manifest/>');
      final inputs = discover(app.path);

      expect(inputs.targetSdk!.usesFlutterDefault, isTrue);
      expect(inputs.files, ['android/app/build.gradle']);
    });

    test('an Android project directory can be audited without the Flutter root', () {
      write('android/app/build.gradle.kts', 'targetSdk = flutter.targetSdkVersion');
      write('android/app/src/main/AndroidManifest.xml', '<manifest/>');
      final inputs = discover('${app.path}/android');

      expect(inputs.targetSdk?.usesFlutterDefault, isTrue);
      expect(inputs.files, ['app/build.gradle.kts', 'app/src/main/AndroidManifest.xml']);
    });

    test('an Android src directory keeps main and variant resources separate', () {
      const source = 'android/app/src';
      write('$source/main/AndroidManifest.xml', '<manifest/>');
      write('$source/main/res/values/themes.xml', '<resources><style name="NormalTheme"/></resources>');
      write('$source/example/res/values/themes.xml', '<resources><style name="NormalTheme"/></resources>');
      final inputs = discover('${app.path}/$source');

      expect(inputs.manifestProvided, isTrue);
      expect(inputs.styles.single.clue.file, 'main/res/values/themes.xml');
      expect(inputs.variantStyles.single.clue.file, 'example/res/values/themes.xml');
    });

    test('tests cannot supply runtime Dart clues', () {
      write('lib/main.dart', 'Scaffold()');
      write('lib/example/screen.dart', 'SafeArea()');
      write('test/edge_test.dart', 'SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);');
      write('integration_test/edge_test.dart', 'AppBar()');
      final inputs = discover(app.path);

      expect(inputs.files, ['lib/example/screen.dart', 'lib/main.dart']);
      expect(inputs.uiModes, isEmpty);
      expect(inputs.safeAreas.single.file, 'lib/example/screen.dart');
      expect(inputs.appBars, isEmpty);
    });

    test('the Android 16 audit finds dark mode opt-out in themes.xml', () {
      const resources = 'android/app/src/main/res';
      write('android/app/build.gradle.kts', 'targetSdk = flutter.targetSdkVersion');
      write('$resources/values/styles.xml', '<resources><style name="NormalTheme"/></resources>');
      write('$resources/values-night/themes.xml', '''
<resources>
  <style name="NormalTheme">
    <item name="android:windowOptOutEdgeToEdgeEnforcement">true</item>
  </style>
</resources>
''');
      write('$resources/values/strings.xml', '<resources><string name="name">Player</string></resources>');

      final inputs = discover(app.path);
      final report = edge.audit('3.32.5', '3.35.1', inputs);
      final optOut = report.findings.singleWhere((finding) => finding.key == 'opt_out');
      expect(optOut.verdict.label, 'affected');
      expect(report.findings.any((finding) => finding.key == 'opt_out_android16'), isTrue);
      expect(inputs.files, contains('$resources/values-night/themes.xml'));
      expect(inputs.files, isNot(contains('$resources/values/strings.xml')));
    });

    test('conflicting flavor targetSdk declarations keep later checks open', () {
      write('android/app/build.gradle', '''
android {
  defaultConfig {
    targetSdk = flutter.targetSdkVersion
  }
  productFlavors {
    store { targetSdk 34 }
  }
}
''');
      final report = edge.audit('3.24.5', '3.27.1', discover(app.path));
      final sdk = report.findings.singleWhere((finding) => finding.key == 'target_sdk');

      expect(sdk.verdict.label, 'needs check');
      expect(sdk.clues.map((clue) => clue.line), [3, 6]);
      expect(report.findings.any((finding) => finding.key == 'opt_out'), isTrue);
    });

    test('a qualified Kotlin DSL flavor override is not the default targetSdk', () {
      write('android/app/build.gradle.kts', '''
android {
  defaultConfig { targetSdk = flutter.targetSdkVersion }
  productFlavors.getByName("store").targetSdk = 34
  productFlavors
    .getByName("direct")
    .targetSdk = 35
}
''');
      final report = edge.audit('3.24.5', '3.27.1', discover(app.path));
      final sdk = report.findings.singleWhere((finding) => finding.key == 'target_sdk');

      expect(sdk.verdict.label, 'needs check');
      expect(sdk.clues.map((clue) => clue.line), [2, 3, 6]);
    });

    test('a directly created flavor SDK alone cannot establish the default', () {
      write('android/app/build.gradle.kts', '''
android {
  productFlavors.create("store") { targetSdk = 34 }
  productFlavors.create("direct") {}
}
''');
      final report = edge.audit('3.24.5', '3.27.1', discover(app.path));
      expect(report.findings.first.verdict.label, 'needs check');
      expect(report.findings.first.clues.single.line, 2);
    });
  });

  test('Gradle block comments and inline comments cannot change targetSdk', () {
    final inputs = AppInputs();
    readGradle('''
targetSdk = flutter.targetSdkVersion // use the Flutter default
/*
targetSdk 34
*/
''', 'build.gradle', inputs);

    expect(inputs.targetSdk!.usesFlutterDefault, isTrue);
    expect(inputs.targetSdk!.clue.line, 1);
  });

  test('targetSdk in a nested Kotlin comment remains ignored', () {
    final inputs = AppInputs();
    readGradle('''
targetSdk = flutter.targetSdkVersion
/* outer /* inner */
targetSdk = 34
*/
''', 'build.gradle.kts', inputs);
    expect(inputs.targetSdk?.usesFlutterDefault, isTrue);
  });

  test('discover skips a directory that it cannot list, like Python rglob', () {
    final base = Directory.systemTemp.createTempSync('fma_discover_');
    final locked = Directory('${base.path}/locked')..createSync();
    File('${locked.path}/hidden.dart').writeAsStringSync('Scaffold()');
    File('${base.path}/lib/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('SafeArea()');
    Process.runSync('chmod', ['000', locked.path]);
    addTearDown(() {
      Process.runSync('chmod', ['755', locked.path]);
      base.deleteSync(recursive: true);
    });
    try {
      locked.listSync();
      // Root, or a file system without modes, lists it anyway.
      markTestSkipped('chmod 000 does not stop this process from listing a directory');
      return;
    } on FileSystemException {
      // The directory is unreadable, as the test needs.
    }
    expect(discover(base.path).files, ['lib/main.dart']);
  }, testOn: '!windows');

  test('pathParts splits on a backslash only on Windows', () {
    expect(pathParts(r'C:\app\android\app\build.gradle', windows: true), [
      'C:/',
      'app',
      'android',
      'app',
      'build.gradle',
    ]);
    expect(pathParts(r'res/values\night/styles.xml', windows: true), ['res', 'values', 'night', 'styles.xml']);
    expect(pathParts(r'res/values\night/styles.xml', windows: false), ['res', r'values\night', 'styles.xml']);
    expect(pathParts('/a/./b//c', windows: false), ['/', 'a', 'b', 'c']);
  });

  test('a Windows drive or UNC share stays the root of an absolute path', () {
    expect(pathParts(r'\\server\share\app\res', windows: true), ['//server/share/', 'app', 'res']);
    expect(normalizePath(r'\\server\share\app\res', windows: true), '//server/share/app/res');
    expect(normalizePath(r'C:\app\res', windows: true), 'C:/app/res');
    expect(normalizePath(r'C:\', windows: true), 'C:/');
    expect(normalizePath(r'\app\res', windows: true), '/app/res');
    expect(normalizePath(r'C:\app', windows: false), r'C:\app');
  });

  test('relativeTo ignores the case of the root only on Windows, like Python', () {
    expect(relativeTo(r'c:\work\app\res\Values\styles.xml', r'C:\Work\App', windows: true), 'res/Values/styles.xml');
    expect(relativeTo(r'\\Server\Share\app\x.dart', r'\\server\share', windows: true), 'app/x.dart');
    expect(relativeTo('/work/app/lib/main.dart', '/work/app', windows: false), 'lib/main.dart');
    expect(() => relativeTo('/work/app/lib/main.dart', '/Work/App', windows: false), throwsArgumentError);
    expect(() => relativeTo(r'C:\work\other\x.dart', r'C:\Work\App', windows: true), throwsArgumentError);
  });

  test('a targetSdk beyond 64 bits reads as an exact number', () {
    final inputs = AppInputs();
    readGradle('android {\n  defaultConfig {\n    targetSdk = 99999999999999999999\n  }\n}\n', 'build.gradle', inputs);
    expect(inputs.targetSdk!.explicit, BigInt.parse('99999999999999999999'));
    expect((inputs.toJson()['target_sdk'] as Map)['explicit'], '99999999999999999999');
    final padded = AppInputs();
    readGradle('        targetSdkVersion 035\n', 'build.gradle', padded);
    expect((padded.toJson()['target_sdk'] as Map)['explicit'], 35);
  });

  test('paths sort part by part, ignoring case only on Windows', () {
    final paths = ['b/x', 'A/y', 'a/z'];
    expect([...paths]..sort((a, b) => comparePaths(a, b, windows: false)), ['A/y', 'a/z', 'b/x']);
    expect([...paths]..sort((a, b) => comparePaths(a, b, windows: true)), ['A/y', 'a/z', 'b/x']);
    expect(comparePaths('A/z', 'a/y', windows: true), greaterThan(0));
    expect(comparePaths('A/z', 'a/y', windows: false), lessThan(0));
  });

  test('path parts sort by code point, as Python str does', () {
    // U+E000 is one UTF-16 code unit above the high surrogate of U+1F600.
    const private = 'res/\u{E000}';
    const emoji = 'res/\u{1F600}';
    expect(private.compareTo(emoji), greaterThan(0), reason: 'Dart orders by code unit');
    expect(comparePaths(private, emoji, windows: false), lessThan(0));
    expect(comparePaths(emoji, private, windows: false), greaterThan(0));
    expect(comparePaths('res/ab', 'res/a', windows: false), greaterThan(0));
    expect(comparePaths('res/a', 'res/a', windows: false), 0);
  });

  test('a qualifier number beyond 64 bits parses and compares exactly', () {
    expect(qualifierParts('values-v99999999999999999999')['version'], BigInt.parse('99999999999999999999'));
    expect(qualifierParts('values-v35')['version'], 35);
    expect(bestMatch({'values', 'values-v99999999999999999999'}, deviceConfig('values')), 'values');
    expect(
      bestMatch(
        {'values-sw99999999999999999998dp', 'values-sw99999999999999999999dp'},
        deviceConfig('values-sw99999999999999999999dp'),
      ),
      'values-sw99999999999999999999dp',
    );
    expect(
      configName(qualifierParts('values-sw99999999999999999999dp')),
      'values-sw99999999999999999999dp',
    );
  });

  test('deeply nested XML parses without a stack overflow', () {
    const depth = 200000;
    final doc = '${'<a>' * depth}${'</a>' * depth}';
    final events = parseXmlEvents(doc);
    expect(events, isNotNull);
    expect(events!.length, depth * 2);
    expect(parseXmlEvents('${'<a>' * depth}${'</a>' * (depth - 1)}'), isNull);
  });
}
