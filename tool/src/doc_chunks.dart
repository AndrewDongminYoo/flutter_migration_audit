/// Docs split into sections, and the match of a spec in a section. A port of
/// `split_sections` and `normalize` in the removed Python `corpus.py`, and of
/// `accept` and `quote_for` in `evidence.py`, with Python `re` semantics:
/// only `\n` breaks a line, and `\s` is Python's whitespace.
library;

import 'package:flutter_migration_audit/src/edge_to_edge/python_text.dart';

import 'evidence_specs.dart';

/// One section of a doc.
class Chunk {
  Chunk({
    required this.chunkId,
    required this.docId,
    required this.snapshotId,
    required this.kind,
    required this.title,
    required this.heading,
    required this.text,
    required this.url,
    required this.revision,
  });

  final String chunkId;
  final String docId;
  final String snapshotId;
  final String kind;
  final String title;

  /// The section heading. Empty for text before the first heading.
  final String heading;
  final String text;
  final String url;

  /// The flutter/website commit or the flutter/flutter release tag.
  final String revision;

  late final String normalized = normalize(text);
}

final _whitespaceRun = pyRegExp('$pyWhitespace+');

/// Python's `re.sub(r"\s+", " ", text).strip()`.
String normalize(String text) => pyStrip(text.replaceAll(_whitespaceRun, ' '));

final _frontMatter = RegExp(r'^---\n.*?\n---\n', dotAll: true);
final _heading = RegExp(r'(?:^|(?<=\n))(#{1,3}) ([^\n]+)(?=\n|$)');

/// The sections of a doc as (heading, text) pairs, without the front matter.
/// A section's text starts at its heading line. Text before the first heading
/// has the heading `''`. Sections of only whitespace are dropped.
List<(String, String)> splitSections(String text) {
  final body = text.replaceFirst(_frontMatter, '');
  final marks = _heading.allMatches(body).toList();
  final sections = <(String, String)>[];
  if (marks.isEmpty || marks.first.start > 0) {
    sections.add(('', marks.isEmpty ? body : body.substring(0, marks.first.start)));
  }
  for (var i = 0; i < marks.length; i++) {
    final end = i + 1 < marks.length ? marks[i + 1].start : body.length;
    sections.add((pyStrip(marks[i][2]!), body.substring(marks[i].start, end)));
  }
  return [
    for (final s in sections)
      if (pyStrip(s.$2).isNotEmpty) s,
  ];
}

/// Whether [chunk] holds the evidence of [spec] for an upgrade to
/// [targetSnapshot]: the heading matches, if the spec sets one, and the text
/// contains the spec's `must_contain` for that target. The caller checks the
/// snapshot and the kind.
bool accept(Chunk chunk, EvidenceSpec spec, String targetSnapshot) {
  final heading = spec.heading;
  if (heading != null && heading.isNotEmpty && chunk.heading != heading) return false;
  return chunk.normalized.toLowerCase().contains(normalize(spec.mustContainAt(targetSnapshot)).toLowerCase());
}

/// The chunks of [chunks] that hold the evidence of [spec] for an upgrade to
/// [targetSnapshot].
List<Chunk> matches(Iterable<Chunk> chunks, EvidenceSpec spec, String targetSnapshot) {
  final snapshot = spec.requiredSnapshot(targetSnapshot);
  final kinds = spec.kinds;
  return [
    for (final c in chunks)
      if (c.snapshotId == snapshot && (kinds == null || kinds.contains(c.kind)) && accept(c, spec, targetSnapshot)) c,
  ];
}

final _paragraphBreak = pyRegExp('\n$pyWhitespace*\n');
final _listItem = pyRegExp('(?:^|(?<=\n))$pyWhitespace*[*-]$pyWhitespace+');
final _refLink = RegExp(r'\[([^\]]+)\]\[[^\]]*\]');
final _inlineLink = RegExp(r'\[([^\]]+)\]\([^)]*\)');

/// Python's `pattern.split(text)` for a pattern without groups that never
/// matches the empty string.
List<String> _pySplit(RegExp pattern, String text) {
  final parts = <String>[];
  var start = 0;
  for (final m in pattern.allMatches(text)) {
    parts.add(text.substring(start, m.start));
    start = m.end;
  }
  parts.add(text.substring(start));
  return parts;
}

/// The paragraph of [chunk] that contains [mustContain], with whitespace
/// collapsed and Markdown links reduced to their labels. In a bullet list,
/// only the item that contains it. Numbered lists stay whole. If no paragraph
/// contains it, the collapsed [mustContain].
String quoteFor(Chunk chunk, String mustContain) {
  final needle = normalize(mustContain).toLowerCase();
  for (final para in _pySplit(_paragraphBreak, chunk.text)) {
    final parts = _listItem.matchAsPrefix(para) != null ? _pySplit(_listItem, para) : [para];
    for (final part in parts) {
      final flat = normalize(part);
      if (flat.toLowerCase().contains(needle)) {
        return flat.replaceAllMapped(_refLink, (m) => m[1]!).replaceAllMapped(_inlineLink, (m) => m[1]!);
      }
    }
  }
  return normalize(mustContain);
}
