/// A document that rules cite.
class SourceDocument {
  const SourceDocument({
    required this.id,
    required this.title,
    required this.pinned,
    required this.pinnedRaw,
    required this.live,
    required this.liveRaw,
  });

  final String id;
  final String title;

  /// The document at a fixed commit, where the quote is guaranteed. Null when
  /// the publisher has no versioned source.
  final String? pinned;
  final String? pinnedRaw;

  /// The page for readers, and the current text behind it.
  final String live;
  final String liveRaw;
}

/// One exact quote from a [SourceDocument].
class Source {
  const Source({required this.id, required this.document, required this.quote});

  final String id;
  final SourceDocument document;
  final String quote;
}

/// Collapses runs of whitespace, so that a quote can span line breaks.
String normalizeQuoteText(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
