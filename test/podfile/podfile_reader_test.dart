import 'package:flutter_migration_audit/src/data/podfile_templates.g.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_reader.dart';
import 'package:test/test.dart';

void main() {
  List<String> blocksOf(List<PodfileLine> lines, String contains) =>
      lines.firstWhere((l) => l.text.contains(contains)).blocks;

  test('every Flutter template closes all its blocks', () {
    for (final t in podfileTemplates) {
      final lines = readPodfile(t.text);
      final last = lines.lastWhere((l) => !l.isBlank);
      // The closing `end` of the last block is read outside that block.
      expect(last.blocks, isEmpty, reason: '${t.origins.first}: $last');
      final install = lines.where((l) => l.text.contains('flutter_install_all_'));
      for (final l in install) {
        expect(l.blocks, contains("target 'Runner'"), reason: '${t.origins.first}: $l');
      }
    }
  });

  test('keeps line numbers and text', () {
    final lines = readPodfile('a\n\nb\n');
    expect(lines.map((l) => l.number), [1, 2, 3]);
    expect(lines[1].isBlank, isTrue);
  });

  test('tracks do blocks with block parameters', () {
    final lines = readPodfile('''
post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['X'] = 'Y'
    end
  end
end
top_level
''');
    expect(blocksOf(lines, "build_settings['X']"), [
      'post_install',
      'installer.pods_project.targets.each',
      'target.build_configurations.each',
    ]);
    expect(blocksOf(lines, 'top_level'), isEmpty);
  });

  test('tracks a hash literal, def, unless and a statement if', () {
    final lines = readPodfile('''
project 'Runner', {
  'Debug' => :debug,
}

def flutter_root
  unless File.exist?(path)
    raise "missing"
  end
  return matches[1].strip if matches
end

target 'Runner' do
  if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 14.0
    config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'
  end
  use_frameworks!
end
''');
    expect(blocksOf(lines, "'Debug'"), ["project 'Runner'"]);
    expect(blocksOf(lines, 'raise'), ['def flutter_root', 'unless File.exist?(path)']);
    expect(blocksOf(lines, 'return matches'), ['def flutter_root']);
    expect(blocksOf(lines, "= '14.0'"), [
      "target 'Runner'",
      "if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 14.0",
    ]);
    expect(blocksOf(lines, 'use_frameworks!'), ["target 'Runner'"]);
  });

  test('ignores do, end and braces inside strings and comments', () {
    final lines = readPodfile('''
target 'Runner' do
  pod 'Thing', :git => 'https://example.com/do/end{.git' # do end {
  raise "#{path} must exist, do run pub get"
  use_frameworks!
end
''');
    expect(blocksOf(lines, 'use_frameworks!'), ["target 'Runner'"]);
  });

  test('a one-line block opens and closes', () {
    final lines = readPodfile('''
def noop; end
if ENV['CI'] then puts 'CI' end
after
''');
    expect(blocksOf(lines, 'after'), isEmpty);
  });

  test('a loop with the optional do opens one block', () {
    for (final loop in ['while running do', 'until done do', 'for x in list do', 'for x in list']) {
      final lines = readPodfile('''
target 'Runner' do
  $loop
    step
  end
  pod 'Extra'
end
after
''');
      expect(blocksOf(lines, 'step'), ["target 'Runner'", isNotEmpty], reason: loop);
      expect(blocksOf(lines, "pod 'Extra'"), ["target 'Runner'"], reason: loop);
      expect(blocksOf(lines, 'after'), isEmpty, reason: loop);
    }
  });

  test('a quote in a regex does not open a string for later lines', () {
    final lines = readPodfile('''
pattern = /"/
target 'Runner' do
  pod 'Extra'
end
''');
    expect(blocksOf(lines, "pod 'Extra'"), ["target 'Runner'"]);
  });
}
