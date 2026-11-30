/// A quote from a versioned Flutter docs snapshot that backs an edge-to-edge
/// rule. `lib/src/data/edge_to_edge_evidence.g.dart` holds one for each spec.
class DocEvidence {
  const DocEvidence({
    required this.specKey,
    required this.quote,
    required this.title,
    required this.heading,
    required this.url,
    required this.pinned,
    required this.snapshotId,
    required this.revision,
    required this.laterCorrection,
  });

  final String specKey;

  /// The paragraph or list item that contains the required sentence.
  final String quote;

  final String title;

  /// The section heading of the quote. Empty for text before the first heading.
  final String heading;

  /// The page for readers.
  final String url;

  /// The source file at the commit or release tag that the snapshot pins.
  final String pinned;

  /// The docs snapshot, such as `flutter-3.27`, or `latest`.
  final String snapshotId;

  /// The flutter/website commit or the flutter/flutter release tag.
  final String revision;

  /// True when the quote comes from a docs revision after the target release,
  /// which fixes an omission in the target revision.
  final bool laterCorrection;
}
