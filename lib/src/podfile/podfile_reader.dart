/// One line of a `Podfile`, with the blocks that contain it.
class PodfileLine {
  const PodfileLine({
    required this.number,
    required this.text,
    required this.blocks,
    this.inBlockComment = false,
    this.inHeredoc = false,
  });

  /// 1-based line number.
  final int number;

  /// The line as written, without the line break.
  final String text;

  /// The headers of the enclosing blocks, outermost first, for example
  /// `["target 'Runner'", 'post_install']`.
  final List<String> blocks;

  final bool inBlockComment;
  final bool inHeredoc;

  String get trimmed => text.trim();

  /// Heredoc contents belong to the expression on the opening line.
  bool get isBlank => inHeredoc || trimmed.isEmpty;

  bool get isComment => inBlockComment || trimmed.startsWith('#');

  /// The line without a trailing comment outside strings, trimmed.
  String get code => inBlockComment || inHeredoc ? '' : _scan(text, keepStrings: true).trim();

  @override
  String toString() => '$number: $text';
}

/// Reads a `Podfile` line by line without running Ruby.
///
/// Blocks are found by counting openers (`do`, `{`, and `def`/`if`/`unless`/
/// `case`/`while`/`until`/`for`/`begin` at the start of a statement, where a
/// loop's optional `do` adds no second block) and closers
/// (`end`, `}`) outside strings and comments. Unusual Ruby can confuse the
/// count; callers treat block paths as a hint, never as proof.
List<PodfileLine> readPodfile(String source) {
  final lines = <PodfileLine>[];
  final stack = <String>[];
  final rawLines = source.split('\n');
  if (rawLines.isNotEmpty && rawLines.last.isEmpty) rawLines.removeLast();
  final lastBlockCommentEnd = rawLines.lastIndexWhere(_blockCommentEnd.hasMatch);
  var inBlockComment = false;
  var heredocEnd = -1;
  for (var i = 0; i < rawLines.length; i++) {
    final text = rawLines[i].endsWith('\r') ? rawLines[i].substring(0, rawLines[i].length - 1) : rawLines[i];
    if (i <= heredocEnd) {
      lines.add(PodfileLine(number: i + 1, text: text, blocks: List.unmodifiable(stack), inHeredoc: true));
      continue;
    }
    if (i < lastBlockCommentEnd && _blockCommentStart.hasMatch(text)) inBlockComment = true;
    if (inBlockComment) {
      lines.add(PodfileLine(number: i + 1, text: text, blocks: List.unmodifiable(stack), inBlockComment: true));
      if (_blockCommentEnd.hasMatch(text)) inBlockComment = false;
      continue;
    }
    final heredocStarts = <Match>[];
    final code = _scan(text, keepStrings: false, heredocStarts: heredocStarts).trim();
    heredocEnd = _heredocEnd(rawLines, i, heredocStarts);
    final closes = _closers(code);
    for (var c = 0; c < closes && stack.isNotEmpty; c++) {
      stack.removeLast();
    }
    lines.add(PodfileLine(number: i + 1, text: text, blocks: List.unmodifiable(stack)));
    final opens = _openers(code);
    for (var o = 0; o < opens; o++) {
      stack.add(_header(_scan(text, keepStrings: true).trim()));
    }
  }
  return lines;
}

// Ruby's embedded documentation markers are recognized at column one.
final _blockCommentStart = RegExp(r'^=begin(?:\s|$)');
final _blockCommentEnd = RegExp(r'^=end(?:\s|$)');

final _heredocStart = RegExp(r'''<<([-~]?)(?:([a-zA-Z_]\w*)|'([^']+)'|"([^"]+)"|`([^`]+)`)''');
final _heredocPrefix = RegExp(r'[\s=(:,\[]');

int _heredocEnd(List<String> lines, int opener, List<Match> heredocStarts) {
  var end = opener;
  for (final match in heredocStarts) {
    final indented = match[1]!.isNotEmpty;
    final label = match[2] ?? match[3] ?? match[4] ?? match[5]!;
    final next = lines.indexWhere((line) {
      final candidate = indented ? line.trimLeft() : line;
      return candidate == label || candidate == '$label\r';
    }, end + 1);
    if (next < 0) break;
    end = next;
  }
  return end;
}

final _openKeyword = RegExp(r'^(def|if|unless|case|while|until|for|begin|class|module)\b');

/// A loop whose `do` is optional: `while x do`, `until x do` and
/// `for x in y do` open one block, with or without the `do`.
final _loopKeyword = RegExp(r'^(while|until|for)\b');
final _doKeyword = RegExp(r'\bdo\b(\s*\|[^|]*\|)?\s*$');

/// An `end` that closes a statement on the same line: `def f; end` or
/// `if x then y end`.
final _endKeyword = RegExp(r'(^|;\s*)end\b|\send\s*$');

final _leadingEnd = RegExp(r'^end\b');

int _braceBalance(String code) => '{'.allMatches(code).length - '}'.allMatches(code).length;

int _openers(String code) {
  if (code.isEmpty) return 0;
  var count = 0;
  if (_openKeyword.hasMatch(code)) count++;
  if (_doKeyword.hasMatch(code) && !_loopKeyword.hasMatch(code)) count++;
  final braces = _braceBalance(code);
  if (braces > 0) count += braces;
  // A one-line `if x then y end` or `def f; end` opens and closes.
  if (_endKeyword.hasMatch(code) && !_leadingEnd.hasMatch(code)) count--;
  return count < 0 ? 0 : count;
}

int _closers(String code) {
  var count = 0;
  if (_leadingEnd.hasMatch(code)) count++;
  final braces = _braceBalance(code);
  if (braces < 0 && code.startsWith('}')) count += -braces;
  return count;
}

/// A short label for a block opener: `target 'Runner'` for
/// `target 'Runner' do`, `post_install` for `post_install do |installer|`.
String _header(String code) {
  var h = code.replaceFirst(_doKeyword, '').trim();
  if (h.endsWith('{')) h = h.substring(0, h.length - 1).trim();
  if (h.endsWith(',')) h = h.substring(0, h.length - 1).trim();
  return h;
}

/// The line without a trailing comment. With [keepStrings] false, string
/// contents are dropped too, so that `do`, `end`, `{` and `}` inside them are
/// not counted. Each line is scanned on its own: a string that spans lines is
/// not tracked, so that a quote in a Ruby regex such as `/"/` cannot open a
/// string for the rest of the file.
String _scan(String line, {required bool keepStrings, List<Match>? heredocStarts}) {
  final out = StringBuffer();
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == r'\' && i + 1 < line.length) {
        if (keepStrings) out.write(line.substring(i, i + 2));
        i++;
        continue;
      }
      if (ch == quote) {
        quote = null;
        out.write(ch);
      } else if (keepStrings) {
        out.write(ch);
      }
      continue;
    }
    // `#{` is interpolation, as in the regex `/^\s*#{symbol}/` of early
    // Flutter templates, not the start of a comment.
    if (ch == '#' && !line.startsWith('#{', i)) break;
    if (heredocStarts != null && ch == '<' && (i == 0 || _heredocPrefix.hasMatch(line[i - 1]))) {
      if (_heredocStart.matchAsPrefix(line, i) case final match?) heredocStarts.add(match);
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
      out.write(ch);
      continue;
    }
    out.write(ch);
  }
  return out.toString();
}
