// Reproduces every flutter/website record of the evidence file from the docs
// at the pinned commits. It needs the clone data/raw/website.git, which
// `dart run tool/extract_evidence.dart --check-website` makes; without it, it
// skips. CI does not make the clone yet (#81), so it skips there.
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:test/test.dart';

import '../../tool/src/evidence_specs.dart';
import '../../tool/src/website_check.dart';
import '../../tool/src/website_docs.dart';

void main() {
  final clone = WebsiteClone.open();

  test(
    'the website docs reproduce every website record of the evidence file',
    () async {
      final specs = EvidenceSpecs.read();
      final sources = await readWebsiteSources(
        clone!,
        neededSnapshots(specs, edgeToEdgeEvidence),
      );
      final result = checkWebsite(
        specs: specs,
        frozen: edgeToEdgeEvidence,
        sources: sources,
      );
      // Counted from the url, not with isWebsiteEvidence, so a record that
      // the check skips by mistake changes the count.
      final expected = [
        for (final records in edgeToEdgeEvidence.values)
          for (final e in records.values)
            if (e.url.startsWith('https://docs.flutter.dev/')) e,
      ];
      expect(expected, isNotEmpty);
      expect(result.compared, expected.length);
      expect(result.differences, isEmpty);
    },
    skip: clone == null
        ? 'No flutter/website clone at $websiteClonePath. '
            'Run `dart run tool/extract_evidence.dart --check-website` to make it.'
        : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
