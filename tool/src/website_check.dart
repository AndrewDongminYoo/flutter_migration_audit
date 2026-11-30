/// Compares the evidence that the website docs give for each spec with the
/// frozen records of `lib/src/data/edge_to_edge_evidence.g.dart`.
library;

import 'package:flutter_migration_audit/src/edge_to_edge/doc_evidence.dart';

import 'doc_chunks.dart';
import 'evidence_specs.dart';
import 'partial_clone.dart';
import 'website_docs.dart';

final _commit = RegExp(r'^[0-9a-f]{40}$');

const _websitePinned = 'https://github.com/flutter/website/';
const _websiteUrl = 'https://docs.flutter.dev/';

/// The fields of [evidence] that each say it comes from a flutter/website
/// doc: a website pinned URL, a docs.flutter.dev URL, and a commit revision
/// (an API doc has a flutter/flutter release tag).
List<bool> _websiteMarks(DocEvidence evidence) => [
      evidence.pinned.startsWith(_websitePinned),
      evidence.url.startsWith(_websiteUrl),
      _commit.hasMatch(evidence.revision),
    ];

/// True when any field of [evidence] says it comes from a flutter/website
/// doc. A record with one such field is compared, so a change to one field
/// cannot drop it from the comparison.
bool isWebsiteEvidence(DocEvidence evidence) => _websiteMarks(evidence).contains(true);

/// True when the fields of [evidence] do not agree on its source.
bool hasMixedSource(DocEvidence evidence) => _websiteMarks(evidence).toSet().length > 1;

/// The evidence record that [chunk] gives for [spec] in an upgrade to
/// [targetSnapshot].
DocEvidence evidenceFrom(Chunk chunk, EvidenceSpec spec, String targetSnapshot, String pinned) => DocEvidence(
      specKey: spec.key,
      quote: quoteFor(chunk, spec.mustContainAt(targetSnapshot)),
      title: chunk.title,
      heading: chunk.heading,
      url: chunk.url,
      pinned: pinned,
      snapshotId: chunk.snapshotId,
      revision: chunk.revision,
      laterCorrection: spec.laterCorrectionAt(targetSnapshot),
    );

/// The fields of a record, by name, for comparison.
Map<String, Object> evidenceFields(DocEvidence e) => {
      'specKey': e.specKey,
      'quote': e.quote,
      'title': e.title,
      'heading': e.heading,
      'url': e.url,
      'pinned': e.pinned,
      'snapshotId': e.snapshotId,
      'revision': e.revision,
      'laterCorrection': e.laterCorrection,
    };

class WebsiteCheckResult {
  WebsiteCheckResult(this.compared, this.differences);

  /// The number of frozen website records compared.
  final int compared;

  /// One line per difference. Empty when the docs reproduce every record.
  final List<String> differences;
}

/// Scans the website [sources] for every spec that [frozen] answers from a
/// website doc. Each spec must match exactly one website chunk and give the
/// same record. The `expected_absent` pairs are not checked here: their specs
/// read API docs only, and `extractEvidence` checks them.
WebsiteCheckResult checkWebsite({
  required EvidenceSpecs specs,
  required Map<String, Map<String, DocEvidence>> frozen,
  required List<WebsiteSource> sources,
}) {
  final chunks = <Chunk>[];
  final pinned = <String, String>{}; // doc id -> pinned URL
  for (final source in sources) {
    chunks.addAll(source.chunks());
    pinned[source.doc.docId] = source.pinned;
  }
  final differences = <String>[];
  var compared = 0;

  for (final MapEntry(key: target, value: records) in frozen.entries) {
    for (final MapEntry(key: key, value: want) in records.entries) {
      if (!isWebsiteEvidence(want)) continue;
      compared++;
      final pair = '($target, $key)';
      if (hasMixedSource(want)) {
        differences.add(
          '$pair: pinned, url, and revision do not agree on the source '
          '(pinned ${want.pinned}, url ${want.url}, revision ${want.revision})',
        );
      }
      final spec = specs.specs[key];
      if (spec == null || !spec.targets.contains(target)) {
        differences.add('$pair: no spec in the spec file requests it for $target');
        continue;
      }
      final found = matches(chunks, spec, target);
      if (found.length != 1) {
        final names = found.isEmpty ? 'none' : found.map((c) => c.chunkId).join(', ');
        differences.add('$pair: expected one chunk with "${spec.mustContainAt(target)}", found $names');
        continue;
      }
      final got = evidenceFields(evidenceFrom(found.single, spec, target, pinned[found.single.docId]!));
      for (final MapEntry(key: field, value: value) in evidenceFields(want).entries) {
        if (got[field] != value) {
          differences.add('$pair: $field differs\n  frozen: $value\n  docs:   ${got[field]}');
        }
      }
    }
  }
  return WebsiteCheckResult(compared, differences);
}

/// The docs snapshots that the specs of the website records of [frozen] read.
Set<String> neededSnapshots(EvidenceSpecs specs, Map<String, Map<String, DocEvidence>> frozen) => {
      for (final MapEntry(key: target, value: records) in frozen.entries)
        for (final MapEntry(key: key, value: e) in records.entries)
          if (isWebsiteEvidence(e))
            if (specs.specs[key]?.requiredSnapshot(target) case final s?) s,
    };

/// Reads the website docs of [snapshots] from [clone].
Future<List<WebsiteSource>> readWebsiteSources(WebsiteClone clone, Set<String> snapshots) async {
  final manifest = readWebsiteManifest();
  final sources = <WebsiteSource>[];
  for (final id in snapshots) {
    final docs = manifest[id];
    if (docs == null) throw DocsError('$docsManifestPath has no website docs for $id');
    sources.addAll(await clone.read(docs));
  }
  return sources;
}
