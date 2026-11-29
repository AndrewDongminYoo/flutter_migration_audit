import 'package:flutter_migration_audit/src/data/podfile_templates.g.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_reader.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_template.dart';
import 'package:flutter_migration_audit/src/podfile/template_match.dart';
import 'package:test/test.dart';

String template(String origin) => podfileTemplates.singleWhere((t) => t.origins.contains(origin)).text;

/// Inserts [added] after the first line that contains [after].
String insertAfter(String source, String after, List<String> added) {
  final lines = source.split('\n');
  final at = lines.indexWhere((l) => l.contains(after));
  if (at < 0) throw ArgumentError('No line contains $after');
  lines.insertAll(at + 1, added);
  return lines.join('\n');
}

void main() {
  final ios = template('3.50.0/Podfile-ios');
  final macos = template('3.50.0/Podfile-macos');

  TemplateMatch match(String source, [ApplePlatform platform = ApplePlatform.ios]) =>
      matchTemplate(readPodfile(source), platform);

  test('an unmodified template has no hand edits and matches itself', () {
    final m = match(ios);
    expect(m.handEdits, isEmpty);
    expect(m.template.origins, contains('3.50.0/Podfile-ios'));
    expect(m.missingTemplateLines, isEmpty);
  });

  test('the template targets are compared under the name of the app target', () {
    final renamed = ios
        .replaceFirst("target 'Runner' do", "target 'MaidKit' do")
        .replaceFirst("target 'RunnerTests' do", "target 'MaidKitTests' do");
    expect(match(renamed).handEdits.map((l) => l.line.trimmed), ["target 'MaidKit' do", "target 'MaidKitTests' do"]);
    final m = matchTemplate(readPodfile(renamed), ApplePlatform.ios, appTarget: 'MaidKit');
    expect(m.changed, isEmpty);
    expect(m.missingTemplateLines, isEmpty);
    expect(m.template.origins, contains('3.50.0/Podfile-ios'));
  });

  test('a RunnerTests target matches the template test target under a renamed app target', () {
    final renamed = ios.replaceFirst("target 'Runner' do", "target 'MaidKit' do");
    final m = matchTemplate(readPodfile(renamed), ApplePlatform.ios, appTarget: 'MaidKit');
    expect(m.changed, isEmpty);
    expect(m.missingTemplateLines, isEmpty);
  });

  test('an app target name with a run of spaces matches the template targets', () {
    final renamed = ios
        .replaceFirst("target 'Runner' do", "target 'My  App' do")
        .replaceFirst("target 'RunnerTests' do", "target 'My  AppTests' do");
    final m = matchTemplate(readPodfile(renamed), ApplePlatform.ios, appTarget: 'My  App');
    expect(m.changed, isEmpty);
    expect(m.missingTemplateLines, isEmpty);
  });

  test('indentation changes are not hand edits', () {
    final m = match(ios.replaceAll('  use_frameworks!', '      use_frameworks!'));
    expect(m.handEdits, isEmpty);
  });

  test('finds a hand edit with its line number and block', () {
    final source = insertAfter(ios, 'use_frameworks!', ["  pod 'FirebaseMessaging'"]);
    final edits = match(source).handEdits.toList();
    expect(edits, hasLength(1));
    final line = edits.single.line;
    expect(line.trimmed, "pod 'FirebaseMessaging'");
    expect(source.split('\n')[line.number - 1], "  pod 'FirebaseMessaging'");
    expect(line.blocks, ["target 'Runner'"]);
  });

  test('a hand edit that equals an early template line is drift, and still a changed line', () {
    // `use_modular_headers!` is not in the 3.50.0 template but was in early ones.
    final source = insertAfter(ios, 'use_frameworks!', ['  use_modular_headers!']);
    final m = match(source);
    expect(m.handEdits, isEmpty);
    final changed = m.changed.single;
    expect(changed.origin, LineOrigin.drift);
    expect(changed.line.trimmed, 'use_modular_headers!');
  });

  test('finds a post_install build settings edit inside nested blocks', () {
    final source = insertAfter(ios, 'flutter_additional_ios_build_settings(target)', [
      '    target.build_configurations.each do |config|',
      "      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'",
      '    end',
    ]);
    final changed = match(source).changed.toList();
    final setting = changed.singleWhere((e) => e.line.trimmed.startsWith('config.build_settings'));
    expect(setting.origin, LineOrigin.handEdit);
    expect(setting.line.blocks, [
      'post_install',
      'installer.pods_project.targets.each',
      'target.build_configurations.each',
    ]);
    expect(changed.map((e) => e.line.trimmed), contains('target.build_configurations.each do |config|'));
  });

  test('a removed template block is reported as missing, not as a hand edit', () {
    final source = ios.replaceFirst("  target 'RunnerTests' do\n    inherit! :search_paths\n  end\n", '');
    final m = match(source);
    expect(m.handEdits, isEmpty);
    expect(m.missingTemplateLines, containsAll(["target 'RunnerTests' do", 'inherit! :search_paths']));
  });

  test('a line from another template is drift, not a hand edit', () {
    const older = PodfileTemplate(platform: ApplePlatform.ios, origins: ['1.0.0/Podfile-ios'], text: '''
# platform :ios, '9.0'
target 'Runner' do
  use_frameworks!
end
''');
    const newer = PodfileTemplate(platform: ApplePlatform.ios, origins: ['2.0.0/Podfile-ios'], text: '''
# platform :ios, '12.0'
flutter_ios_podfile_setup
target 'Runner' do
  use_frameworks!
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
  end
end
''');
    // The app is the newer template with the older comment line and one
    // extra pod. Of its 9 lines, the newer template matches 7 (cost 2 + 1 = 3)
    // and the older one 4 (cost 5 + 0 = 5).
    final m = matchTemplate(
      readPodfile('''
# platform :ios, '9.0'
flutter_ios_podfile_setup
target 'Runner' do
  use_frameworks!
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  pod 'Extra'
  target 'RunnerTests' do
  end
end
'''),
      ApplePlatform.ios,
      templates: const [older, newer],
    );
    expect(m.template.origins, ['2.0.0/Podfile-ios']);
    final byText = {for (final l in m.lines) l.line.trimmed: l.origin};
    expect(byText["# platform :ios, '9.0'"], LineOrigin.drift);
    expect(byText["pod 'Extra'"], LineOrigin.handEdit);
    expect(byText['use_frameworks!'], LineOrigin.template);
  });

  test('an old shipped template line in a new Podfile is never a hand edit', () {
    final source = ios.replaceFirst("# platform :ios, '15.0'", "# platform :ios, '11.0'");
    final line = match(source).lines.firstWhere((l) => l.line.trimmed == "# platform :ios, '11.0'");
    expect(line.origin, isNot(LineOrigin.handEdit));
  });

  test('matches macOS templates', () {
    final source = insertAfter(macos, 'use_frameworks!', ["  pod 'FirebaseMessaging'"]);
    final m = match(source, ApplePlatform.macos);
    expect(m.template.platform, ApplePlatform.macos);
    expect(m.template.origins, contains('3.50.0/Podfile-macos'));
    expect(m.handEdits.single.line.trimmed, "pod 'FirebaseMessaging'");
  });
}
