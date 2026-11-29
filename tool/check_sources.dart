// Checks that every quote in tool/sources.yaml occurs in its document.
//
// Usage: dart run tool/check_sources.dart [sources.yaml]
//
// The pinned text must contain the quote: a miss fails the check. The live
// text is checked too, and a miss there is only reported, so that a changed
// page is noticed. For a document without a pinned version, the live text must
// contain the quote. Markdown and source files are compared as text; a JSON
// document (Apple's documentation) is compared on the strings it contains; a
// Ruby file is compared with the `#` of its comment lines removed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_migration_audit/src/sources/source.dart';

import 'src/sources_file.dart';

Future<void> main(List<String> args) async {
  final file = SourcesFile.read(args.isEmpty ? sourcesFile : args.first);
  final client = HttpClient()..userAgent = 'flutter_migration_audit source check';
  final cache = <String, String>{};
  Future<String> text(String url) async => cache[url] ??= await _fetchText(client, url);

  var failures = 0;
  var warnings = 0;
  try {
    for (final s in file.sources.values) {
      final doc = file.documents[s.document]!;
      final quote = normalizeQuoteText(s.quote);
      final pinnedRaw = doc.pinnedRaw;
      if (pinnedRaw != null) {
        if (!normalizeQuoteText(await text(pinnedRaw)).contains(quote)) {
          failures++;
          stderr.writeln('FAIL ${s.id}: quote not found at $pinnedRaw');
        }
        // The pinned text decides; a live page that fails to load is only
        // reported.
        String? live;
        try {
          live = await text(doc.liveRaw);
        } on IOException catch (e) {
          warnings++;
          stdout.writeln('CHANGED ${s.id}: live page could not be read: $e');
        }
        if (live != null && !normalizeQuoteText(live).contains(quote)) {
          warnings++;
          stdout.writeln('CHANGED ${s.id}: quote no longer found at ${doc.liveRaw}');
        }
      } else if (!normalizeQuoteText(await text(doc.liveRaw)).contains(quote)) {
        failures++;
        stderr.writeln('FAIL ${s.id}: quote not found at ${doc.liveRaw}');
      }
    }
  } finally {
    client.close();
  }
  stdout.writeln('${file.sources.length} quotes checked: $failures failed, $warnings changed on the live page.');
  if (failures > 0) exitCode = 1;
}

Future<String> _fetchText(HttpClient client, String url) async {
  final request = await client.getUrl(Uri.parse(url));
  final response = await request.close();
  final body = await response.transform(utf8.decoder).join();
  if (response.statusCode != 200) {
    throw HttpException('HTTP ${response.statusCode} for $url');
  }
  if (url.endsWith('.json')) {
    final strings = <String>[];
    void collect(Object? node) {
      if (node is String) {
        strings.add(node);
      } else if (node is List) {
        node.forEach(collect);
      } else if (node is Map) {
        node.values.forEach(collect);
      }
    }

    collect(jsonDecode(body));
    return strings.join(' ');
  }
  if (url.endsWith('.rb')) {
    // Documentation comments: drop the leading `#` of each line, so that a
    // sentence spanning comment lines can be quoted.
    return body.replaceAll(RegExp(r'^[ \t]*# ?', multiLine: true), '');
  }
  return body;
}
