/// Parses the old-style (OpenStep) property list format of `project.pbxproj`:
/// dictionaries `{ key = value; }`, arrays `( a, b, )`, and quoted or bare
/// strings, with `/* */` and `//` comments. Values come back as
/// `Map<String, Object>`, `List<Object>` or `String`.
Object parseOpenStepPlist(String source) {
  final parser = _Parser(source);
  final value = parser.value();
  parser.skipSpace();
  if (!parser.atEnd) throw parser.error('Unexpected text after the top-level value');
  return value;
}

class _Parser {
  _Parser(this.s);

  final String s;
  int i = 0;

  bool get atEnd => i >= s.length;

  FormatException error(String message) => FormatException(message, s, i);

  void skipSpace() {
    while (!atEnd) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        i++;
      } else if (s.startsWith('/*', i)) {
        final end = s.indexOf('*/', i + 2);
        if (end < 0) throw error('Unterminated comment');
        i = end + 2;
      } else if (s.startsWith('//', i)) {
        final end = s.indexOf('\n', i);
        i = end < 0 ? s.length : end + 1;
      } else {
        return;
      }
    }
  }

  void expect(String ch) {
    skipSpace();
    if (atEnd || s[i] != ch) throw error('Expected "$ch"');
    i++;
  }

  Object value() {
    skipSpace();
    if (atEnd) throw error('Unexpected end of input');
    final ch = s[i];
    if (ch == '{') return dict();
    if (ch == '(') return array();
    if (ch == '"') return quoted();
    return bare();
  }

  Map<String, Object> dict() {
    expect('{');
    final map = <String, Object>{};
    while (true) {
      skipSpace();
      if (!atEnd && s[i] == '}') {
        i++;
        return map;
      }
      final key = value();
      if (key is! String) throw error('Dictionary key must be a string');
      expect('=');
      map[key] = value();
      expect(';');
    }
  }

  List<Object> array() {
    expect('(');
    final list = <Object>[];
    while (true) {
      skipSpace();
      if (!atEnd && s[i] == ')') {
        i++;
        return list;
      }
      list.add(value());
      skipSpace();
      if (!atEnd && s[i] == ',') i++;
    }
  }

  String quoted() {
    i++; // opening quote
    final out = StringBuffer();
    while (!atEnd && s[i] != '"') {
      if (s[i] == r'\' && i + 1 < s.length) {
        final next = s[i + 1];
        out.write(switch (next) {
          'n' => '\n',
          't' => '\t',
          _ => next,
        });
        i += 2;
      } else {
        out.write(s[i]);
        i++;
      }
    }
    if (atEnd) throw error('Unterminated string');
    i++; // closing quote
    return out.toString();
  }

  static final _bareChar = RegExp(r'[A-Za-z0-9_$+/:.\-]');

  String bare() {
    final start = i;
    while (!atEnd && _bareChar.hasMatch(s[i])) {
      i++;
    }
    if (i == start) throw error('Unexpected character "${s[i]}"');
    return s.substring(start, i);
  }
}
