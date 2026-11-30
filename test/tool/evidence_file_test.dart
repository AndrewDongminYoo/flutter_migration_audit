// Rebuilds the API docs that the generator reads and every record of the
// evidence file from the docs at the pinned commits and release tags. It
// needs the clones data/raw/website.git and data/raw/flutter.git, which
// `dart run tool/extract_evidence.dart` makes; without them, it skips. CI
// runs the generator, and so makes the clones, before the tests.
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';
import 'package:test/test.dart';

import '../../tool/src/api_docs.dart';
import '../../tool/src/evidence_generator.dart';
import '../../tool/src/evidence_specs.dart';
import '../../tool/src/website_docs.dart';

void main() {
  final website = WebsiteClone.open();
  final flutter = FlutterClone.open();
  final skip = website == null || flutter == null
      ? 'No clone at $websiteClonePath or $flutterClonePath. '
          'Run `dart run tool/extract_evidence.dart` to make them.'
      : false;

  // Only the snapshots that the generator reads, so the test needs no tag or
  // blob that the generator did not fetch into the clone.
  test(
    'every API doc of the snapshots that the specs read rebuilds from its release tag',
    () async {
      final manifest = readApiManifest();
      final specs = EvidenceSpecs.read();
      final snapshots = snapshotsFor(specs, [for (final r in targetReleases()) r.snapshotId]);
      var rebuilt = 0;
      var listed = 0;
      for (final id in snapshots) {
        final docs = manifest[id] ?? [];
        listed += docs.length;
        rebuilt += (await flutter!.read(docs)).length;
      }
      expect(rebuilt, listed);
      expect(rebuilt, greaterThan(0));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'the docs give every record and absent pair of the evidence file',
    () async {
      final specs = EvidenceSpecs.read();
      final targets = [for (final r in targetReleases()) r.snapshotId];
      final docs = await readEvidenceDocs(website!, flutter!, snapshotsFor(specs, targets));
      final evidence = extractEvidence(specs, targets, docs);
      expect(compareEvidence(evidence, edgeToEdgeEvidence, edgeToEdgeNoEvidence), isEmpty);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
