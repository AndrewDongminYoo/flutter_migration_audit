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

import 'src/source_check.dart';
import 'src/sources_file.dart';

Future<void> main(List<String> args) async {
  final file = SourcesFile.read(args.isEmpty ? sourcesFile : args.first);
  final client = HttpClient()..userAgent = 'flutter_migration_audit source check';
  final cache = <String, String>{};
  Future<String> text(String url) async => cache[url] ??= await _fetchText(client, url);

  try {
    final result = await checkSources(file, text, out: stdout, err: stderr);
    if (result.failures > 0) exitCode = 1;
  } finally {
    client.close();
  }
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
