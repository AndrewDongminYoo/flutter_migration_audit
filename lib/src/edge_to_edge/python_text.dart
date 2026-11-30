/// Text operations that behave as the Python `str` methods and `re` classes
/// of the original `fma` readers, so that line numbers, names and values come
/// out the same.
library;

/// Python's `\s` for `str` patterns: the characters for which `str.isspace()`
/// is true. Dart's `\s` differs (it has U+FEFF and lacks U+001C to U+001F).
const pyWhitespace = r'[\t\n\x0b\x0c\r\x1c-\x20\x85\xa0  - '
    r'    　]';

/// Python's `\w` for `str` patterns, without the brackets. Use it inside a
/// character class of a pattern with `unicode: true`.
const pyWordChars = r'\p{L}\p{N}_';

/// Python's `\b` before a word character.
const pyWordStart = '(?<![$pyWordChars])';

/// Python's `\b` after a word character.
const pyWordEnd = '(?![$pyWordChars])';

/// A pattern with the Unicode flag, which [pyWordChars] needs.
RegExp pyRegExp(String source, {bool dotAll = false}) => RegExp(source, unicode: true, dotAll: dotAll);

final _space = pyRegExp('^$pyWhitespace\$');

bool _isSpace(int codeUnit) => _space.hasMatch(String.fromCharCode(codeUnit));

/// Python's `str.strip()`.
String pyStrip(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isSpace(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isSpace(s.codeUnitAt(end - 1))) {
    end--;
  }
  return s.substring(start, end);
}

/// Python's `str.strip(chars)`.
String pyStripChars(String s, String chars) {
  var start = 0;
  var end = s.length;
  while (start < end && chars.contains(s[start])) {
    start++;
  }
  while (end > start && chars.contains(s[end - 1])) {
    end--;
  }
  return s.substring(start, end);
}

const _lineBreaks = {
  0x0a, 0x0b, 0x0c, 0x0d, 0x1c, 0x1d, 0x1e, 0x85, 0x2028, 0x2029, //
};

/// Python's `str.splitlines()`: it also breaks at `\v`, `\f`, U+001C to
/// U+001E, U+0085, U+2028 and U+2029, takes `\r\n` as one break, and gives
/// no empty last line.
List<String> pySplitLines(String s) {
  final lines = <String>[];
  var start = 0;
  var i = 0;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (_lineBreaks.contains(c)) {
      lines.add(s.substring(start, i));
      if (c == 0x0d && i + 1 < s.length && s.codeUnitAt(i + 1) == 0x0a) {
        i++;
      }
      start = i + 1;
    }
    i++;
  }
  if (start < s.length) lines.add(s.substring(start));
  return lines;
}

/// Python's `str.count("\n", 0, end)`.
int countNewlines(String s, int end) {
  var n = 0;
  for (var i = 0; i < end; i++) {
    if (s.codeUnitAt(i) == 0x0a) n++;
  }
  return n;
}

/// The text with every character but `\n` replaced by a space, so that
/// offsets and line numbers hold. Works on UTF-16 code units, so the result
/// has the same length as the input in Dart.
String blank(String s) => s.replaceAll(RegExp(r'[^\n]'), ' ');

/// Python's universal newlines for `Path.read_text()`: `\r\n` and `\r` become
/// `\n`.
String universalNewlines(String s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// The number of code points, as Python's `len()` counts them.
int pyLength(String s) => s.runes.length;

/// Python's order of `str`: code point by code point. Dart's
/// `String.compareTo` compares UTF-16 code units, which puts a character
/// above U+FFFF before one in U+E000 to U+FFFF.
int pyCompare(String a, String b) {
  final ra = a.runes.iterator;
  final rb = b.runes.iterator;
  while (true) {
    final hasA = ra.moveNext();
    final hasB = rb.moveNext();
    if (!hasA || !hasB) return (hasA ? 1 : 0) - (hasB ? 1 : 0);
    final c = ra.current.compareTo(rb.current);
    if (c != 0) return c;
  }
}

final _letters = pyRegExp(r'^\p{L}+$');

/// Python's `str.isalpha()`.
bool pyIsAlpha(String s) => _letters.hasMatch(s);

/// Python's `str.isdigit()`, for ASCII digits only.
bool pyIsAsciiDigits(String s) => RegExp(r'^[0-9]+$').hasMatch(s);

/// Python's `str.isupper()` for one character.
bool pyIsUpperChar(String c) => c != c.toLowerCase() && c == c.toUpperCase();

/// Python's `str.title()` for a word of letters.
String pyTitleWord(String s) {
  if (s.isEmpty) return s;
  final first = String.fromCharCode(s.runes.first);
  return first.toUpperCase() + s.substring(first.length).toLowerCase();
}
