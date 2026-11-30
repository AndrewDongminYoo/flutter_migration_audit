import 'package:flutter_migration_audit/src/sources/source.dart';

import 'sources_file.dart';

typedef SourceCheckResult = ({int failures, int warnings});

/// Checks every quote of [file] against the text that [fetch] returns for a
/// URL. The pinned text decides: a miss fails, and so does a pinned document
/// that cannot be read. For a document without a pinned version, the live text
/// decides the same way. For a pinned document, a miss in the live text, or a
/// live page that cannot be read, is only reported. Every source is checked
/// whatever happens to the others. Failures go to [err], everything else to
/// [out].
Future<SourceCheckResult> checkSources(
  SourcesFile file,
  Future<String> Function(String url) fetch, {
  required StringSink out,
  required StringSink err,
}) async {
  var failures = 0;
  var warnings = 0;

  /// The text at [url], or null after writing why it could not be read.
  Future<String?> read(String url, void Function(Object error) onError) async {
    try {
      return await fetch(url);
    } on Exception catch (e) {
      onError(e);
      return null;
    }
  }

  for (final s in file.sources.values) {
    final doc = file.documents[s.document]!;
    final quote = normalizeQuoteText(s.quote);
    final pinnedRaw = doc.pinnedRaw;
    if (pinnedRaw != null) {
      final pinned = await read(pinnedRaw, (e) {
        failures++;
        err.writeln('FAIL ${s.id}: pinned document could not be read: $e');
      });
      if (pinned != null && !normalizeQuoteText(pinned).contains(quote)) {
        failures++;
        err.writeln('FAIL ${s.id}: quote not found at $pinnedRaw');
      }
      final live = await read(doc.liveRaw, (e) {
        warnings++;
        out.writeln('CHANGED ${s.id}: live page could not be read: $e');
      });
      if (live != null && !normalizeQuoteText(live).contains(quote)) {
        warnings++;
        out.writeln('CHANGED ${s.id}: quote no longer found at ${doc.liveRaw}');
      }
    } else {
      final live = await read(doc.liveRaw, (e) {
        failures++;
        err.writeln('FAIL ${s.id}: live page could not be read: $e');
      });
      if (live != null && !normalizeQuoteText(live).contains(quote)) {
        failures++;
        err.writeln('FAIL ${s.id}: quote not found at ${doc.liveRaw}');
      }
    }
  }
  out.writeln('${file.sources.length} quotes checked: $failures failed, $warnings changed on the live page.');
  return (failures: failures, warnings: warnings);
}
