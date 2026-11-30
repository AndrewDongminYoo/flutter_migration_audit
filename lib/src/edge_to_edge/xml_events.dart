/// A small XML reader that accepts and rejects documents as expat does, for
/// the parts that `res/values*/styles.xml` snippets use.
///
/// The Python reader parses a styles snippet with expat and falls back to a
/// regular expression scan when expat rejects it, so the Dart port must
/// reject the same documents. This reader checks that the document is well
/// formed (tags, attributes, references, comments, CDATA, processing instructions, and
/// characters) and reports start tags with their line, as expat's
/// `CurrentLineNumber` does. It reads no DTD, so it knows only the five
/// predefined entities, as expat does without one.
///
/// Known difference: names use Unicode letters, digits and marks for the
/// characters beyond ASCII, where expat uses the tables of XML 1.0 Appendix B.
library;

sealed class XmlEvent {}

class XmlStart extends XmlEvent {
  XmlStart(this.name, this.attributes, this.line);

  final String name;

  /// Attribute values after expat's normalization, in document order.
  final Map<String, String> attributes;

  /// The line of the `<` that starts the tag, counted from 1.
  final int line;
}

class XmlText extends XmlEvent {
  XmlText(this.text);

  final String text;
}

class XmlEnd extends XmlEvent {
  XmlEnd(this.name);

  final String name;
}

class _Malformed implements Exception {}

final _nameStart = RegExp(r'[:A-Z_a-z\p{L}]', unicode: true);
final _nameChar = RegExp(r'[:A-Z_a-z\p{L}\p{M}\p{Nd}.\-·]', unicode: true);

/// The events of [document], or null when expat would reject it.
List<XmlEvent>? parseXmlEvents(String document) {
  try {
    return _Reader(document).read();
  } on _Malformed {
    return null;
  }
}

class _Reader {
  _Reader(this.s);

  final String s;
  int pos = 0;
  int _linePos = 0;
  int _line = 1;
  final events = <XmlEvent>[];

  Never fail() => throw _Malformed();

  /// The line of offset [at]. `\r\n`, `\r` and `\n` each end a line.
  int lineAt(int at) {
    for (var i = _linePos; i < at; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x0a) {
        if (i == 0 || s.codeUnitAt(i - 1) != 0x0d) _line++;
      } else if (c == 0x0d) {
        _line++;
      }
    }
    _linePos = at;
    return _line;
  }

  List<XmlEvent> read() {
    _checkCharacters();
    _misc();
    if (!s.startsWith('<', pos) || s.startsWith('<!', pos) || s.startsWith('</', pos)) {
      fail();
    }
    _element();
    _misc();
    if (pos < s.length) fail();
    return events;
  }

  void _checkCharacters() {
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x09 || c == 0x0a || c == 0x0d) continue;
      if (c < 0x20 || c == 0xfffe || c == 0xffff) fail();
      if (c >= 0xd800 && c <= 0xdbff) {
        if (i + 1 >= s.length) fail();
        final d = s.codeUnitAt(i + 1);
        if (d < 0xdc00 || d > 0xdfff) fail();
        i++;
      } else if (c >= 0xdc00 && c <= 0xdfff) {
        fail();
      }
    }
  }

  bool _isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d;

  bool _skipSpace() {
    final start = pos;
    while (pos < s.length && _isSpace(s.codeUnitAt(pos))) {
      pos++;
    }
    return pos > start;
  }

  /// Comments, processing instructions and white space outside the root.
  void _misc() {
    while (true) {
      _skipSpace();
      if (s.startsWith('<!--', pos)) {
        _comment();
      } else if (s.startsWith('<?', pos)) {
        _processingInstruction();
      } else {
        return;
      }
    }
  }

  String? _name() {
    if (pos >= s.length) return null;
    final first = String.fromCharCode(_runeAt(pos));
    if (!_nameStart.hasMatch(first)) return null;
    final start = pos;
    pos += first.length;
    while (pos < s.length) {
      final c = String.fromCharCode(_runeAt(pos));
      if (!_nameChar.hasMatch(c)) break;
      pos += c.length;
    }
    return s.substring(start, pos);
  }

  int _runeAt(int i) {
    final c = s.codeUnitAt(i);
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
      return 0x10000 + ((c - 0xd800) << 10) + (s.codeUnitAt(i + 1) - 0xdc00);
    }
    return c;
  }

  void _comment() {
    pos += 4;
    final dashes = s.indexOf('--', pos);
    if (dashes < 0 || !s.startsWith('-->', dashes)) fail();
    pos = dashes + 3;
  }

  void _processingInstruction() {
    pos += 2;
    final target = _name();
    if (target == null || target.toLowerCase() == 'xml') fail();
    if (s.startsWith('?>', pos)) {
      pos += 2;
      return;
    }
    if (!_skipSpace()) fail();
    final end = s.indexOf('?>', pos);
    if (end < 0) fail();
    pos = end + 2;
  }

  /// Reads the element at [pos] and everything in it. Open elements are
  /// kept on a list instead of the call stack, so deep nesting cannot
  /// overflow it; expat does not recurse per element either.
  void _element() {
    final open = <String>[];
    var name = _startTag();
    if (name != null) open.add(name);
    while (open.isNotEmpty) {
      if (pos >= s.length) fail();
      if (s.startsWith('</', pos)) {
        pos += 2;
        final end = _name();
        _skipSpace();
        name = open.removeLast();
        if (end != name || !s.startsWith('>', pos)) fail();
        pos++;
        events.add(XmlEnd(name));
      } else if (s.startsWith('<!--', pos)) {
        _comment();
      } else if (s.startsWith('<![CDATA[', pos)) {
        final end = s.indexOf(']]>', pos + 9);
        if (end < 0) fail();
        events.add(XmlText(_newlines(s.substring(pos + 9, end))));
        pos = end + 3;
      } else if (s.startsWith('<!', pos)) {
        fail();
      } else if (s.startsWith('<?', pos)) {
        _processingInstruction();
      } else if (s.startsWith('<', pos)) {
        name = _startTag();
        if (name != null) open.add(name);
      } else if (s.startsWith('&', pos)) {
        events.add(XmlText(_reference()));
      } else {
        final start = pos;
        while (pos < s.length && s[pos] != '<' && s[pos] != '&') {
          pos++;
        }
        final text = s.substring(start, pos);
        if (text.contains(']]>')) fail();
        events.add(XmlText(_newlines(text)));
      }
    }
  }

  /// Reads the start tag at [pos]. Returns its name, or null for an empty
  /// element (`<a/>`), whose end event it also adds.
  String? _startTag() {
    final start = pos;
    pos++;
    final name = _name() ?? fail();
    final attributes = <String, String>{};
    while (true) {
      final spaced = _skipSpace();
      if (s.startsWith('/>', pos)) {
        pos += 2;
        events
          ..add(XmlStart(name, attributes, lineAt(start)))
          ..add(XmlEnd(name));
        return null;
      }
      if (s.startsWith('>', pos)) {
        pos++;
        break;
      }
      if (!spaced) fail();
      final attr = _name() ?? fail();
      _skipSpace();
      if (!s.startsWith('=', pos)) fail();
      pos++;
      _skipSpace();
      if (pos >= s.length) fail();
      final quote = s[pos];
      if (quote != '"' && quote != "'") fail();
      final close = s.indexOf(quote, pos + 1);
      if (close < 0) fail();
      final raw = s.substring(pos + 1, close);
      pos = close + 1;
      if (raw.contains('<') || attributes.containsKey(attr)) fail();
      attributes[attr] = _attributeValue(raw);
    }
    events.add(XmlStart(name, attributes, lineAt(start)));
    return name;
  }

  /// Reads `&...;` at [pos] and returns the text it stands for.
  String _reference() {
    final end = s.indexOf(';', pos);
    if (end < 0) fail();
    final body = s.substring(pos + 1, end);
    pos = end + 1;
    return _decode(body);
  }

  String _decode(String body) {
    const predefined = {
      'amp': '&',
      'apos': "'",
      'gt': '>',
      'lt': '<',
      'quot': '"',
    };
    final named = predefined[body];
    if (named != null) return named;
    final match = RegExp(r'^#(?:([0-9]+)|x([0-9a-fA-F]+))$').firstMatch(body);
    if (match == null) fail();
    final digits = match.group(1);
    final value = digits != null ? int.tryParse(digits) : int.tryParse(match.group(2)!, radix: 16);
    if (value == null || !_isXmlChar(value)) fail();
    return String.fromCharCode(value);
  }

  bool _isXmlChar(int c) =>
      c == 0x09 ||
      c == 0x0a ||
      c == 0x0d ||
      (c >= 0x20 && c <= 0xd7ff) ||
      (c >= 0xe000 && c <= 0xfffd) ||
      (c >= 0x10000 && c <= 0x10ffff);

  /// Attribute-value normalization: line ends become `\n`, then each white
  /// space character becomes a space. Characters from references stay.
  String _attributeValue(String raw) {
    final out = StringBuffer();
    final text = _newlines(raw);
    var i = 0;
    while (i < text.length) {
      final c = text[i];
      if (c == '&') {
        final end = text.indexOf(';', i);
        if (end < 0) fail();
        out.write(_decode(text.substring(i + 1, end)));
        i = end + 1;
        continue;
      }
      out.write(c == '\t' || c == '\n' || c == '\r' ? ' ' : c);
      i++;
    }
    return out.toString();
  }

  String _newlines(String text) => text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}
