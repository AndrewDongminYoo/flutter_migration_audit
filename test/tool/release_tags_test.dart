import 'package:test/test.dart';

import '../../tool/src/release_tags.dart';
import '../../tool/src/template_selection.dart';

void main() {
  group('ReleaseTag', () {
    test('parses release tags with and without the v prefix', () {
      expect(ReleaseTag.tryParse('v1.0.0')!.isFeature, isTrue);
      expect(ReleaseTag.tryParse('1.17.0')!.isFeature, isTrue);
      expect(ReleaseTag.tryParse('3.16.6')!.isBugfix, isTrue);
    });

    test('rejects pre-release, dev and hotfix tags', () {
      expect(ReleaseTag.tryParse('3.24.0-0.1.pre'), isNull);
      expect(ReleaseTag.tryParse('1.17.0-dev.0.0'), isNull);
      expect(ReleaseTag.tryParse('v1.12.13+hotfix.1'), isNull);
    });

    test('a higher patch before 1.17.0 is not a bugfix release', () {
      final old = ReleaseTag.tryParse('v1.15.22')!;
      expect(old.isFeature, isFalse);
      expect(old.isBugfix, isFalse);
    });

    test('orders by version, not by name', () {
      final tags = ['3.10.0', 'v1.0.0', '3.9.0', '1.17.0'].map((n) => ReleaseTag.tryParse(n)!).toList()..sort();
      expect(tags.map((t) => t.name), ['v1.0.0', '1.17.0', '3.9.0', '3.10.0']);
    });
  });

  group('selectTemplates', () {
    TemplateFile file(String tag, String blob, [String name = 'Podfile-ios']) =>
        TemplateFile(tag: ReleaseTag.tryParse(tag)!, fileName: name, blob: blob);

    test('skips a bugfix release whose template equals its X.Y.0', () {
      final s = selectTemplates([file('3.16.0', 'a'), file('3.16.5', 'a')]);
      expect(s.files.map((f) => f.tag.name), ['3.16.0']);
      expect(s.bugfixAdditions, isEmpty);
    });

    test('ships and reports a bugfix template that differs from its X.Y.0', () {
      final s = selectTemplates([file('3.16.0', 'a'), file('3.16.6', 'b')]);
      expect(s.files.map((f) => f.blob), ['a', 'b']);
      expect(s.bugfixAdditions.single.tag.name, '3.16.6');
    });

    test('never reads old dev-numbered tags', () {
      final s = selectTemplates([file('v1.15.0', 'a'), file('v1.15.9', 'b')]);
      expect(s.files.map((f) => f.tag.name), ['v1.15.0']);
    });

    test('a macos file name marks a macOS template', () {
      expect(file('3.50.0', 'a', 'Podfile-macos').isMacos, isTrue);
      expect(file('3.50.0', 'a', 'Podfile-ios').isMacos, isFalse);
    });
  });
}
