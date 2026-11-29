import 'package:flutter_migration_audit/src/data/sources.g.dart';
import 'package:flutter_migration_audit/src/sources/source.dart';
import 'package:test/test.dart';

import '../../tool/src/sources_file.dart';

void main() {
  test('sources.g.dart matches tool/sources.yaml (run tool/generate_sources.dart)', () {
    final file = SourcesFile.read();
    expect(sources.keys.toSet(), file.sources.keys.toSet());
    for (final entry in file.sources.values) {
      final source = sources[entry.id]!;
      final doc = file.documents[entry.document]!;
      expect(source.quote, entry.quote, reason: entry.id);
      expect(source.document.id, doc.id, reason: entry.id);
      expect(source.document.pinnedRaw, doc.pinnedRaw, reason: entry.id);
      expect(source.document.liveRaw, doc.liveRaw, reason: entry.id);
    }
  });

  test('every pinned document is pinned to a full commit id', () {
    for (final source in sources.values) {
      final pinned = source.document.pinned;
      if (pinned == null) continue;
      expect(pinned, matches(RegExp(r'/[0-9a-f]{40}/')), reason: source.id);
      expect(source.document.pinnedRaw, matches(RegExp(r'/[0-9a-f]{40}/')), reason: source.id);
    }
  });

  test('normalizeQuoteText lets a quote span line breaks', () {
    expect(normalizeQuoteText('a  b\n   c\t d '), 'a b c d');
  });
}
