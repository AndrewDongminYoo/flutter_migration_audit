import 'package:flutter_migration_audit/src/podfile/podfile_reader.dart';
import 'package:test/test.dart';

void main() {
  List<String> blocksOf(List<PodfileLine> lines, String contains) =>
      lines.firstWhere((l) => l.text.contains(contains)).blocks;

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
after
''');
    expect(blocksOf(lines, 'after'), isEmpty);
  });
}
