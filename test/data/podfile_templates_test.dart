import 'package:flutter_migration_audit/src/data/podfile_templates.g.dart';
import 'package:flutter_migration_audit/src/podfile/podfile_template.dart';
import 'package:test/test.dart';

void main() {
  PodfileTemplate withOrigin(String origin) => podfileTemplates.singleWhere((t) => t.origins.contains(origin));

  test('every template text is distinct per platform', () {
    for (final platform in ApplePlatform.values) {
      final texts = podfileTemplates.where((t) => t.platform == platform).map((t) => t.text).toList();
      expect(texts.toSet().length, texts.length, reason: '$platform');
    }
  });

  test('covers every file name the cocoapods template directory has used', () {
    for (final origin in ['v1.0.0/Podfile-swift', '2.0.0/Podfile-ios-swift', '3.50.0/Podfile-ios']) {
      expect(withOrigin(origin).platform, ApplePlatform.ios, reason: origin);
    }
    expect(withOrigin('3.50.0/Podfile-macos').platform, ApplePlatform.macos);
  });

  test('keeps the template that a bugfix release changed', () {
    expect(withOrigin('3.16.6/Podfile-ios-swift').text, contains("# platform :ios, '12.0'"));
    expect(withOrigin('3.16.0/Podfile-ios-swift').text, contains("# platform :ios, '11.0'"));
  });
}
