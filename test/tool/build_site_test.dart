import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('builds both locales with real reports, CLI reference, and relative assets', () async {
    final output = await Directory.systemTemp.createTemp('audit-site-test-');
    addTearDown(() => output.delete(recursive: true));
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/build_site.dart',
      output.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(File('site/content.json').readAsStringSync(), isNot(contains('—')));
    expect(File('site/index.html').readAsStringSync(), isNot(contains('—')));
    for (final locale in ['en', 'ko']) {
      final html = File('${output.path}/$locale/index.html').readAsStringSync();
      expect(html, contains('lang="$locale"'));
      expect(html, contains('../style.css'));
      expect(html, contains('../${locale == 'en' ? 'ko' : 'en'}/'));
      expect(html, isNot(contains('{{')));
      expect(RegExp('class="case-panel"').allMatches(html), hasLength(3));
      expect(RegExp(r'<article[^>]*\bhidden\b').hasMatch(html), isFalse);
      expect(html, contains('id="builder"'));
      expect(html, contains('id="reference"'));
      expect(html, contains('id="evidence"'));
      expect(html, contains('permission_handler_apple'));
      expect(html, contains('appsflyer_sdk'));
      expect(html, contains('--from 3.32.5 --to 3.50.1'));
      expect(html, contains('docs/resource-qualifiers.md'));
      expect(html, contains('<span class="ansi-red">[affected]</span>'));
      expect(html, contains('<span class="ansi-cyan">'));
      expect(html, contains('<span class="ansi-dim">'));
      final golden = File(
        'test/goldens/edge_to_edge_player_default_3.24.5-3.27.1.txt',
      ).readAsStringSync();
      final stripped = html.replaceAll(RegExp(r'</?span(?:\s+class="ansi-[a-z]+")?>'), '');
      expect(stripped, contains(const HtmlEscape().convert(golden)));
    }
    expect(
      File('${output.path}/images/upgrade-3.24-to-3.27.png').existsSync(),
      isTrue,
    );
    expect(File('${output.path}/.nojekyll').existsSync(), isTrue);
    expect(
      File('${output.path}/robots.txt').readAsStringSync(),
      contains('Allow: /'),
    );
    expect(
      File('${output.path}/llms.txt').readAsStringSync(),
      contains('# flutter_migration_audit'),
    );
    expect(File('${output.path}/index.html').readAsStringSync(), contains('en/'));
  });
}
