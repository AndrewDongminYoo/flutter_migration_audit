import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../../tool/src/source_check.dart';
import '../../tool/src/sources_file.dart';

/// Two documents: `pinned` has a pinned and a live copy, `live` has only a
/// live copy. Each has one source that quotes "the quote".
SourcesFile _file() {
  final yaml = loadYaml('''
documents:
  pinned:
    title: Pinned
    pinned: https://example.com/pinned
    pinned_raw: https://example.com/pinned.raw
    live: https://example.com/live
    live_raw: https://example.com/live.raw
  live:
    title: Live only
    pinned: null
    pinned_raw: null
    live: https://example.com/only
    live_raw: https://example.com/only.raw
sources:
  a:
    document: pinned
    quote: the quote
  b:
    document: live
    quote: the quote
''') as YamlMap;
  return SourcesFile(
    {
      for (final e in (yaml['documents'] as YamlMap).entries)
        e.key as String: DocumentEntry(e.key as String, e.value as YamlMap),
    },
    {
      for (final e in (yaml['sources'] as YamlMap).entries)
        e.key as String: SourceEntry(e.key as String, e.value as YamlMap),
    },
  );
}

void main() {
  late StringBuffer out;
  late StringBuffer err;
  setUp(() {
    out = StringBuffer();
    err = StringBuffer();
  });

  Future<SourceCheckResult> run(Map<String, Object> pages) => checkSources(
        _file(),
        (url) async {
          final page = pages[url];
          if (page is Exception) throw page;
          return page! as String;
        },
        out: out,
        err: err,
      );

  test('every quote found passes', () async {
    final result = await run({
      'https://example.com/pinned.raw': 'has the quote',
      'https://example.com/live.raw': 'has the quote',
      'https://example.com/only.raw': 'has the quote',
    });
    expect(result.failures, 0);
    expect(result.warnings, 0);
    expect(out.toString(), contains('2 quotes checked: 0 failed, 0 changed on the live page.'));
  });

  test('a pinned document that cannot be read fails that source and the rest are still checked', () async {
    final result = await run({
      'https://example.com/pinned.raw': const HttpException('HTTP 503 for https://example.com/pinned.raw'),
      'https://example.com/live.raw': 'has the quote',
      'https://example.com/only.raw': 'has the quote',
    });
    expect(result.failures, 1);
    expect(err.toString(), contains('FAIL a: pinned document could not be read'));
    expect(out.toString(), contains('2 quotes checked: 1 failed'));
  });

  test('a live-only document that cannot be read fails, and so does an unparsable one', () async {
    for (final error in [const HttpException('HTTP 404'), const FormatException('bad json')]) {
      out.clear();
      err.clear();
      final result = await run({
        'https://example.com/pinned.raw': 'has the quote',
        'https://example.com/live.raw': 'has the quote',
        'https://example.com/only.raw': error,
      });
      expect(result.failures, 1, reason: '$error');
      expect(err.toString(), contains('FAIL b: live page could not be read'), reason: '$error');
    }
  });

  test('a live copy of a pinned document that cannot be read is only a warning', () async {
    final result = await run({
      'https://example.com/pinned.raw': 'has the quote',
      'https://example.com/live.raw': const HttpException('HTTP 404'),
      'https://example.com/only.raw': 'has the quote',
    });
    expect(result.failures, 0);
    expect(result.warnings, 1);
    expect(out.toString(), contains('CHANGED a: live page could not be read'));
  });
}
