/// Reads clues from the settings and code snippets the user provides. A port
/// of the removed Python `signals.py`.
///
/// Inputs are snippets, not a full project. Every reader records where a
/// clue came from (file and line) so the report can point back to it, and
/// records which inputs were missing so a rule can stop instead of guessing.
///
/// The original Python fixtures cover the shared string, path, and XML behavior.
library;

import 'dart:convert';
import 'dart:io';

import 'python_text.dart';
import 'xml_events.dart';

const optOutAttr = 'android:windowOptOutEdgeToEdgeEnforcement';

class Clue {
  const Clue(this.file, this.line, this.text);

  final String file;
  final int line;
  final String text;

  String render() => '$file:$line  ${pyStrip(text)}';

  Map<String, Object?> toJson() => {'file': file, 'line': line, 'text': text};

  @override
  bool operator ==(Object other) => other is Clue && other.file == file && other.line == line && other.text == text;

  @override
  int get hashCode => Object.hash(file, line, text);
}

/// A theme or mode name with the line that names it.
typedef Named = (String, Clue);

Object? _namedJson(Named? t) => t == null ? null : [t.$1, t.$2.toJson()];

class TargetSdk {
  TargetSdk(this.raw, this.clue);

  final String raw;
  final Clue clue;

  bool get usesFlutterDefault => raw == 'flutter.targetSdkVersion';

  /// The API level, if [raw] is a number. Like Python's `int`, it has no
  /// upper bound. Known difference: Python's `str.isdigit()` also takes
  /// digits beyond ASCII.
  BigInt? get explicit => pyIsAsciiDigits(raw) ? BigInt.parse(raw) : null;
}

/// [value] as a JSON number when it fits in an `int`, otherwise as its
/// decimal text, because a Dart JSON number cannot be above the `int` range.
Object? _bigJson(BigInt? value) => value == null ? null : (value.isValidInt ? value.toInt() : value.toString());

class Style {
  Style({
    required this.name,
    required this.qualifier,
    required this.optOut,
    required this.clue,
    this.optOutValue,
    this.optOutRaw,
    this.parent,
  });

  final String name;

  /// The resource directory, such as `values` or `values-night`.
  final String qualifier;

  /// The opt-out item, whatever its value.
  final Clue? optOut;
  final Clue clue;

  /// Null if the item is absent or its value is not a literal.
  final bool? optOutValue;

  /// The item's text, such as `true` or `@bool/x`.
  final String? optOutRaw;

  /// The `parent` attribute, if any: `NormalBase` for a local style,
  /// `@android:style/...` for a framework style.
  final String? parent;

  Map<String, Object?> toJson() => {
        'clue': clue.toJson(),
        'name': name,
        'opt_out': optOut?.toJson(),
        'opt_out_raw': optOutRaw,
        'opt_out_value': optOutValue,
        'parent': parent,
        'qualifier': qualifier,
      };
}

class AppInputs {
  final files = <String>[];
  bool gradleProvided = false;
  bool manifestProvided = false;
  bool stylesProvided = false;
  bool dartProvided = false;
  TargetSdk? targetSdk;
  final _targetSdkDeclarations = <TargetSdk>[];
  bool _hasBaseTargetSdk = false;

  List<TargetSdk> get unresolvedTargetSdks => targetSdk == null ? List.unmodifiable(_targetSdkDeclarations) : const [];

  Named? normalTheme;
  Named? launchTheme;

  /// A launch theme that is not an app style, such as `@android:style/...`.
  Named? frameworkTheme;

  /// A NormalTheme meta-data that names a theme that is not an app style.
  Named? normalFramework;

  /// The manifest that decided the themes.
  String? themeManifest;

  /// Themes a later manifest (such as src/debug) names but the audit does
  /// not judge.
  final otherThemes = <Named>[];

  /// Several activities name a NormalTheme and none is the launcher.
  List<Named> ambiguousThemes = [];

  /// Manifest merger directives (tools:node, tools:replace) in a later
  /// manifest.
  final mergeDirectives = <Clue>[];

  /// Styles from build-type source sets (src/debug, ...); not judged.
  final variantStyles = <Style>[];
  final styles = <Style>[];
  final uiModes = <Named>[];
  final safeAreas = <Clue>[];
  final appBars = <Clue>[];
  final scaffolds = <Clue>[];
  final overlayColors = <Clue>[];

  Map<String, Object?> toJson() {
    final sdk = targetSdk;
    List<Object?> clues(List<Clue> list) => [for (final c in list) c.toJson()];
    return {
      'ambiguous_themes': [for (final t in ambiguousThemes) _namedJson(t)],
      'app_bars': clues(appBars),
      'dart_provided': dartProvided,
      'files': files,
      'framework_theme': _namedJson(frameworkTheme),
      'gradle_provided': gradleProvided,
      'launch_theme': _namedJson(launchTheme),
      'manifest_provided': manifestProvided,
      'merge_directives': clues(mergeDirectives),
      'normal_framework': _namedJson(normalFramework),
      'normal_theme': _namedJson(normalTheme),
      'other_themes': [for (final t in otherThemes) _namedJson(t)],
      'overlay_colors': clues(overlayColors),
      'safe_areas': clues(safeAreas),
      'scaffolds': clues(scaffolds),
      'styles': [for (final s in styles) s.toJson()],
      'styles_provided': stylesProvided,
      'target_sdk': sdk == null
          ? null
          : {
              'clue': sdk.clue.toJson(),
              'explicit': _bigJson(sdk.explicit),
              'raw': sdk.raw,
              'uses_flutter_default': sdk.usesFlutterDefault,
            },
      'theme_manifest': themeManifest,
      'ui_modes': [for (final t in uiModes) _namedJson(t)],
      'variant_styles': [for (final s in variantStyles) s.toJson()],
    };
  }
}

/// The lines of [text] with their numbers, without comment lines.
Iterable<(int, String)> _lines(String text) sync* {
  final lines = pySplitLines(text);
  for (var i = 0; i < lines.length; i++) {
    final stripped = pyStrip(lines[i]);
    if (stripped.startsWith('//') || stripped.startsWith('#') || stripped.startsWith('*')) {
      continue;
    }
    yield (i + 1, lines[i]);
  }
}

// --- Gradle -----------------------------------------------------------------

final _targetSdk = pyRegExp(
  '^$pyWhitespace*targetSdk(?:Version)?$pyWhitespace*'
  '(?:=$pyWhitespace*|(?=\\()|$pyWhitespace+)([^\\n]+?)$pyWhitespace*\$',
);

// Quoted strings are single tokens, so braces and comment markers in them
// do not stand for Gradle syntax.
final _gradleToken = RegExp(
  r'''//[^\n]*|/\*|"{3}[\s\S]*?"{3}|'{3}[\s\S]*?'{3}|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[{};\n]''',
);
final _blockCommentToken = RegExp(r'/\*|\*/');
const _memberChain = r'(?:\s*\.\s*\w+(?:\([^()\n]*\))?|\[[^\]\n]*\])*';
const _flavorReceiver = r'(?:android\s*\.\s*)?productFlavors' + _memberChain;
final _flavorBlock = RegExp('^\\s*$_flavorReceiver\\s*\$');
final _qualifiedFlavor = RegExp('^\\s*$_flavorReceiver\\s*\\.\\s*(?=targetSdk)');
final _flavorMember = RegExp('^\\s*\\w+(?:\\([^()\\n]*\\))?$_memberChain\\s*\\.\\s*(?=targetSdk)');
final _gradleContinuation = RegExp(r'[ \t]*\.');

String _withoutGradleComments(String text, {required bool nested}) {
  final result = StringBuffer();
  var start = 0;
  while (start < text.length) {
    final comment = _gradleToken.allMatches(text, start).where((match) => match[0]!.startsWith('/')).firstOrNull;
    if (comment == null) break;
    var end = comment.end;
    if (comment[0] == '/*') {
      var depth = 1;
      end = text.length;
      for (final token in _blockCommentToken.allMatches(text, comment.end)) {
        if (token[0] == '*/') {
          if (--depth == 0) {
            end = token.end;
            break;
          }
        } else if (nested) {
          depth++;
        }
      }
    }
    result
      ..write(text.substring(start, comment.start))
      ..write(blank(text.substring(comment.start, end)));
    start = end;
  }
  result.write(text.substring(start));
  return result.toString();
}

void readGradle(String text, String name, AppInputs inputs) {
  inputs.gradleProvided = true;
  final cleaned = _withoutGradleComments(text, nested: name.endsWith('.kts'));
  final lines = pySplitLines(text);
  var start = 0;
  var depth = 0;
  int? flavorsDepth;
  void readStatement(int end) {
    final statement = cleaned.substring(start, end);
    final flavor = (flavorsDepth == null ? _qualifiedFlavor : _flavorMember).firstMatch(statement);
    final match = _targetSdk.firstMatch(statement.substring(flavor?.end ?? 0));
    if (match == null) return;
    var value = pyStrip(match[1]!);
    if (value.startsWith('(') && value.endsWith(')')) {
      value = pyStrip(value.substring(1, value.length - 1));
    }
    final line = countNewlines(text, start + (flavor?.end ?? 0)) + 1;
    inputs._targetSdkDeclarations.add(TargetSdk(pyStripChars(value, '"\''), Clue(name, line, lines[line - 1])));
    if (flavorsDepth == null && flavor == null) inputs._hasBaseTargetSdk = true;
  }

  for (final match in _gradleToken.allMatches(cleaned)) {
    final token = match[0]!;
    if (token.length != 1) continue;
    if (token == '\n' && _gradleContinuation.matchAsPrefix(cleaned, match.end) != null) continue;
    readStatement(match.start);
    if (token == '{') {
      depth++;
      if (flavorsDepth == null && _flavorBlock.hasMatch(cleaned.substring(start, match.start))) flavorsDepth = depth;
    } else if (token == '}') {
      if (flavorsDepth == depth) flavorsDepth = null;
      depth--;
    }
    start = match.end;
  }
  readStatement(cleaned.length);

  final declarations = inputs._targetSdkDeclarations;
  inputs.targetSdk = inputs._hasBaseTargetSdk && declarations.every((sdk) => sdk.raw == declarations.first.raw)
      ? declarations.first
      : null;
}

// --- AndroidManifest.xml ----------------------------------------------------

const normalThemeMeta = 'io.flutter.embedding.android.NormalTheme';
final _manifestTag = pyRegExp(
  '<(application|activity-alias|activity|meta-data)$pyWordEnd([^>]*?)(/?)>',
);
final _activityStart = pyRegExp('<activity(?:-alias)?$pyWordEnd');
final _applicationEnd = pyRegExp('</application$pyWhitespace*>');
final _mergeDirective = pyRegExp('${pyWordStart}tools:(?:node|replace|remove)$pyWhitespace*=');
final _activityEnd = {
  'activity': pyRegExp('</activity$pyWhitespace*>'),
  'activity-alias': pyRegExp('</activity-alias$pyWhitespace*>'),
};
final _cdata = pyRegExp(r'<!\[CDATA\[.*?\]\]>', dotAll: true);
final _appStyle = pyRegExp('^@style/([$pyWordChars.]+)\$');

/// Attribute values as the Python reader reads them: an empty double-quoted
/// value counts as missing, and a later duplicate wins.
Map<String, String?> _attrs(String tagBody) => {
      for (final m in _attr.allMatches(tagBody)) m.group(1)!: (m.group(2) ?? '').isNotEmpty ? m.group(2) : m.group(3),
    };

/// A theme reference.
typedef _Theme = ({String name, Clue clue, bool isApp});

/// An attribute's theme reference, with the line that names it and whether
/// it is an app style (@style/...). The name is the style name for an app
/// style, else the raw value (such as @android:style/...).
_Theme? _themeAttr(String text, String name, RegExpMatch tag, String attr) {
  final body = tag.group(2)!;
  final bodyStart = tag.start + 1 + tag.group(1)!.length;
  for (final m in _attr.allMatches(body)) {
    if (m.group(1) != attr) continue;
    final g2 = m.group(2);
    final raw = pyStrip(
      (g2 != null && g2.isNotEmpty ? g2 : m.group(3)) ?? '',
    );
    final line = countNewlines(text, bodyStart + m.start) + 1;
    final clue = Clue(name, line, pySplitLines(text)[line - 1]);
    final style = _appStyle.firstMatch(raw);
    return style != null ? (name: style.group(1)!, clue: clue, isApp: true) : (name: raw, clue: clue, isApp: false);
  }
  return null;
}

/// Whether two android:name values can name the same class. A relative name
/// (.Main, or Main without a package) matches the end of a qualified one,
/// since the manifest's package may not be in the snippet.
bool _sameActivity(String? name, String target) {
  String? relative(String? n) {
    // The Python reader fails on an empty android:name here.
    if (n == null) throw StateError('activity without android:name');
    if (n.startsWith('.')) return n;
    return n.contains('.') ? null : '.$n';
  }

  if (name == target) return true;
  for (final (a, b) in [(name, target), (target, name)]) {
    final rel = relative(a);
    if (rel != null && (b!.endsWith(rel) || relative(b) == rel)) return true;
  }
  return false;
}

class _Activity {
  _Activity(this.name, this.theme, this.launcher);

  final String? name;
  final _Theme? theme;
  _Theme? normal;
  bool launcher;
}

/// Reads the FlutterActivity's themes. The NormalTheme meta-data names the
/// theme Flutter switches to after the launch screen; the activity's
/// android:theme (or, without one, the application's) is the launch theme.
///
/// The activity is the launcher among those with the meta-data, else the
/// only one with it, else the launcher (directly or through an
/// activity-alias), else the only activity. Flutter reads the meta-data of
/// the activity, so application-level meta-data does not count; a bare
/// meta-data snippet does. The first manifest that names a theme
/// ([readPaths] reads src/main first) decides them all; a later one is only
/// recorded, with any manifest merger directives it carries.
void readManifest(String text, String name, AppInputs inputs) {
  inputs.manifestProvided = true;
  final body =
      text.replaceAllMapped(_xmlComment, (m) => blank(m.group(0)!)).replaceAllMapped(_cdata, (m) => blank(m.group(0)!));
  _Theme? appTheme;
  var appEnd = -1;
  _Theme? loose; // NormalTheme meta-data outside any activity (a snippet)
  final activities = <_Activity>[];
  final aliasTargets = <String>[]; // targetActivity of launcher aliases
  final directives = <Clue>[];
  _Activity? current;
  var end = -1;
  for (final tag in _manifestTag.allMatches(body)) {
    final kind = tag.group(1)!;
    final attrs = _attrs(tag.group(2)!);
    if (_mergeDirective.hasMatch(tag.group(2)!)) {
      final line = countNewlines(text, tag.start) + 1;
      directives.add(Clue(name, line, pySplitLines(text)[line - 1]));
    }
    if (current != null && tag.start >= end) current = null;
    if (kind == 'application') {
      appTheme = _themeAttr(text, name, tag, 'android:theme');
      final close = _applicationEnd.allMatches(body, tag.end).firstOrNull;
      appEnd = tag.group(3)!.isNotEmpty ? tag.end : (close != null ? close.end : body.length);
    } else if (_activityEnd.containsKey(kind)) {
      if (tag.group(3)!.isNotEmpty) {
        end = tag.end;
      } else {
        // A snippet may omit the closing tag: stop at the next activity.
        final sibling = _activityStart.allMatches(body, tag.end).firstOrNull;
        final limit = sibling != null ? sibling.start : body.length;
        final close = _activityEnd[kind]!.allMatches(body.substring(0, limit), tag.end).firstOrNull;
        end = close != null ? close.end : limit;
      }
      final launcher =
          body.substring(tag.end, end < tag.end ? tag.end : end).contains('android.intent.category.LAUNCHER');
      if (kind == 'activity-alias') {
        current = null; // its meta-data does not theme the activity
        final target = attrs['android:targetActivity'];
        if (launcher && target != null && target.isNotEmpty) {
          aliasTargets.add(target);
        }
        continue;
      }
      current = _Activity(
        attrs.containsKey('android:name') ? attrs['android:name'] : '',
        _themeAttr(text, name, tag, 'android:theme'),
        launcher,
      );
      activities.add(current);
    } else if (attrs['android:name'] == normalThemeMeta) {
      final node = attrs['tools:node'];
      if (node == 'remove' || node == 'removeAll') {
        continue; // removes a declaration; it declares nothing
      }
      final theme = _themeAttr(text, name, tag, 'android:resource');
      if (current != null) {
        current.normal = theme;
      } else if (tag.start > appEnd) {
        loose = theme; // outside the application: a bare snippet
      }
    }
  }
  for (final target in aliasTargets) {
    final matches = activities.where((a) => _sameActivity(a.name, target)).toList();
    if (matches.length == 1) {
      matches.single.launcher = true; // an ambiguous target chooses nothing
    }
  }
  final flutter = activities.where((a) => a.normal != null).toList();
  var ambiguous = <Named>[];
  _Activity? chosen;
  if (flutter.length > 1) {
    final launchers = flutter.where((a) => a.launcher).toList();
    chosen = launchers.length == 1 ? launchers.single : null;
    if (chosen == null) {
      ambiguous = [for (final a in flutter) (a.normal!.name, a.normal!.clue)];
    }
  } else {
    final launchers = activities.where((a) => a.launcher).toList();
    chosen = flutter.firstOrNull ??
        (launchers.length == 1 ? launchers.single : null) ??
        (activities.length == 1 ? activities.single : null);
  }
  _Theme? normal;
  _Theme? launch;
  if (chosen != null) {
    normal = chosen.normal;
    launch = chosen.theme ?? appTheme;
  } else if (activities.isEmpty) {
    normal = loose;
    launch = appTheme;
  }
  if (inputs.themeManifest != null) {
    // A later manifest (such as src/debug) does not decide the themes.
    inputs.mergeDirectives.addAll(directives);
    final baseNormal = inputs.normalTheme ?? inputs.normalFramework;
    final baseLaunch = inputs.launchTheme ?? inputs.frameworkTheme;
    for (final (added, base) in [(normal, baseNormal), (launch, baseLaunch)]) {
      if (added != null && (base == null || added.name != base.$1)) {
        inputs.otherThemes.add((added.name, added.clue));
      }
    }
    final existing = List.of(inputs.otherThemes);
    inputs.otherThemes.addAll(ambiguous.where((t) => !existing.contains(t)));
    return;
  }
  if (normal == null && launch == null && ambiguous.isEmpty) {
    return; // names no theme (such as src/profile with permissions only)
  }
  inputs.themeManifest = name;
  inputs.ambiguousThemes = ambiguous;
  if (normal != null) {
    inputs.normalTheme = normal.isApp ? (normal.name, normal.clue) : null;
    inputs.normalFramework = normal.isApp ? null : (normal.name, normal.clue);
  }
  if (launch != null) {
    inputs.launchTheme = launch.isApp ? (launch.name, launch.clue) : null;
    inputs.frameworkTheme = launch.isApp ? null : (launch.name, launch.clue);
  }
}

// --- res/values*/styles.xml -------------------------------------------------

final _xmlDecl = pyRegExp(r'<\?xml[^>]*\?>');
final _xmlComment = pyRegExp('<!--.*?-->', dotAll: true);
final _styleTag = pyRegExp('<style$pyWordEnd([^>]*?)(/?)>');
final _styleEnd = pyRegExp('</style$pyWhitespace*>');
final _attr = pyRegExp(
  '([$pyWordChars:]+)$pyWhitespace*=$pyWhitespace*'
  '(?:"([^"]*)"|\'([^\']*)\')',
);
final _item = pyRegExp('<item$pyWordEnd([^>]*)>(.*?)</item$pyWhitespace*>', dotAll: true);

/// A style as the scanners find it.
class _FoundStyle {
  _FoundStyle(this.name, this.parent, this.line);

  final String name;
  final String? parent;
  final int line;
  ({int line, String text})? item;
}

/// Which reader read a styles file: the XML parser, or the fallback scan for
/// snippets that are not well-formed.
enum StylesParser { expat, regex }

/// Parses as expat does. Snippets may lack a single root, so they are
/// wrapped. Null when the snippet is not well-formed XML.
List<_FoundStyle>? _parseStylesXml(String text) {
  final body = text.replaceAllMapped(_xmlDecl, (m) => blank(m.group(0)!));
  final events = parseXmlEvents('<fma-root>$body</fma-root>');
  if (events == null) return null;
  final found = <_FoundStyle>[];
  final stack = <_FoundStyle>[];
  ({int line, StringBuffer text})? item;
  for (final event in events) {
    switch (event) {
      case XmlStart(:final name, :final attributes, :final line):
        if (name == 'style' && attributes.containsKey('name')) {
          stack.add(_FoundStyle(attributes['name']!, attributes['parent'], line));
        } else if (name == 'item' && stack.isNotEmpty && attributes['name'] == optOutAttr) {
          item = (line: line, text: StringBuffer());
        }
      case XmlText(:final text):
        item?.text.write(text);
      case XmlEnd(:final name):
        if (name == 'item' && item != null) {
          stack.last.item = (line: item.line, text: item.text.toString());
          item = null;
        } else if (name == 'style' && stack.isNotEmpty) {
          found.add(stack.removeLast());
        }
    }
  }
  return found;
}

/// The reader that [readStyles] uses for [text].
StylesParser stylesParserFor(String text) => _parseStylesXml(text) == null ? StylesParser.regex : StylesParser.expat;

Map<String, String> _scanAttrs(String s) => {
      for (final a in _attr.allMatches(s)) a.group(1)!: a.group(2) ?? a.group(3)!,
    };

/// Fallback for snippets that are not well-formed XML.
List<_FoundStyle> _scanStylesRegex(String text) {
  final body = text.replaceAllMapped(_xmlComment, (m) => blank(m.group(0)!));
  final found = <_FoundStyle>[];
  for (final m in _styleTag.allMatches(body)) {
    final attrs = _scanAttrs(m.group(1)!);
    if (!attrs.containsKey('name')) continue;
    final style = _FoundStyle(
      attrs['name']!,
      attrs['parent'],
      countNewlines(body, m.start) + 1,
    );
    if (m.group(2)!.isEmpty) {
      // not self-closing
      final close = _styleEnd.allMatches(body, m.end).firstOrNull;
      final innerEnd = close != null ? close.start : body.length;
      final inner = body.substring(0, innerEnd);
      for (final it in _item.allMatches(inner, m.end)) {
        if (_scanAttrs(it.group(1)!)['name'] == optOutAttr) {
          style.item = (
            line: countNewlines(body, it.start) + 1,
            text: it.group(2)!,
          );
          break;
        }
      }
    }
    found.add(style);
  }
  return found;
}

bool readStyles(String text, String name, String qualifier, AppInputs inputs, {bool onlyWithStyles = false}) {
  final lines = pySplitLines(text);
  final parsed = _parseStylesXml(text) ?? _scanStylesRegex(text);
  if (onlyWithStyles && parsed.isEmpty) return false;
  inputs.stylesProvided = true;
  // A stable sort by line, as Python's `sorted`.
  final order = [for (var i = 0; i < parsed.length; i++) i]..sort((a, b) {
      final byLine = parsed[a].line.compareTo(parsed[b].line);
      return byLine != 0 ? byLine : a.compareTo(b);
    });
  for (final st in [for (final i in order) parsed[i]]) {
    Clue? optClue;
    bool? optValue;
    String? optRaw;
    final item = st.item;
    if (item != null) {
      final raw = pyStrip(item.text);
      optClue = Clue(name, item.line, lines[item.line - 1]);
      optRaw = raw;
      optValue = const {'true': true, 'false': false}[raw];
    }
    inputs.styles.add(
      Style(
        name: st.name,
        qualifier: qualifier,
        optOut: optClue,
        clue: Clue(name, st.line, lines[st.line - 1]),
        optOutValue: optValue,
        optOutRaw: optRaw,
        parent: st.parent,
      ),
    );
  }
  return true;
}

// --- Dart -------------------------------------------------------------------

final _uiMode = pyRegExp(
  'setEnabledSystemUIMode\\($pyWhitespace*SystemUiMode\\.([$pyWordChars]+)',
);
final _overlayColor = pyRegExp(
  '$pyWordStart(statusBarColor|systemNavigationBarColor)$pyWhitespace*:',
);
final _safeArea = pyRegExp('$pyWordStart(Sliver)?SafeArea\\(');
final _appBar = pyRegExp('$pyWordStart(Sliver)?AppBar\\(');
final _scaffold = pyRegExp('${pyWordStart}Scaffold\\(');

void readDart(String text, String name, AppInputs inputs) {
  inputs.dartProvided = true;
  for (final (no, line) in _lines(text)) {
    final clue = Clue(name, no, line);
    final mode = _uiMode.firstMatch(line);
    if (mode != null) inputs.uiModes.add((mode.group(1)!, clue));
    if (_safeArea.hasMatch(line)) inputs.safeAreas.add(clue);
    if (_appBar.hasMatch(line)) inputs.appBars.add(clue);
    if (_scaffold.hasMatch(line)) inputs.scaffolds.add(clue);
    if (_overlayColor.hasMatch(line)) inputs.overlayColors.add(clue);
  }
}

// --- Discovery --------------------------------------------------------------

/// The file at [path] as Python's `Path.read_text(encoding="utf-8")` gives
/// it. Dart's UTF-8 decoder drops a leading BOM and Python keeps it as
/// U+FEFF, which changes what the line patterns match.
String readPyText(String path) {
  final bytes = File(path).readAsBytesSync();
  final text = utf8.decode(bytes);
  final bom = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
  return bom ? '${String.fromCharCode(0xFEFF)}$text' : text;
}

final _uncRoot = RegExp(r'^[\\/]{2}([^\\/]+)[\\/]+([^\\/]+)');
final _driveRoot = RegExp(r'^([A-Za-z]:)[\\/]');

/// The parts of [path] as Python's `Path.parts` gives them: a root is its
/// own part, and empty and `.` parts are dropped. On Windows ([windows]
/// defaults to the host), `\` also separates parts, so the paths that
/// `Directory.listSync` gives there split the same way, and a drive
/// (`C:\`) or UNC share (`\\server\share\`) is the root. A root part always
/// ends with `/`: `/`, `C:/`, `//server/share/`.
List<String> pathParts(String path, {bool? windows}) {
  final onWindows = windows ?? Platform.isWindows;
  var root = '';
  var rest = path;
  final unc = onWindows ? _uncRoot.firstMatch(path) : null;
  final drive = onWindows ? _driveRoot.firstMatch(path) : null;
  if (unc != null) {
    root = '//${unc[1]}/${unc[2]}/';
    rest = path.substring(unc.end);
  } else if (drive != null) {
    root = '${drive[1]}/';
    rest = path.substring(drive.end);
  } else if (path.startsWith('/') || (onWindows && path.startsWith(r'\'))) {
    root = '/';
  }
  return [
    if (root.isNotEmpty) root,
    ...rest.split(onWindows ? RegExp(r'[\\/]') : RegExp('/')).where((p) => p.isNotEmpty && p != '.'),
  ];
}

bool _isRoot(String part) => part.endsWith('/');

String _joinParts(List<String> parts) {
  if (parts.isEmpty) return '.';
  if (_isRoot(parts.first)) return '${parts.first}${parts.skip(1).join('/')}';
  return parts.join('/');
}

/// [path] as Python's `str(Path(path))` writes it, with `/` as separator.
String normalizePath(String path, {bool? windows}) => _joinParts(pathParts(path, windows: windows));

String _baseName(String path) {
  final parts = pathParts(path);
  return parts.isEmpty || _isRoot(parts.last) ? '' : parts.last;
}

String _parentName(String path) {
  final parts = pathParts(path);
  return parts.length < 2 ? '' : _baseName(_joinParts(parts.sublist(0, parts.length - 1)));
}

/// Python's `Path.suffix`.
String _suffix(String path) {
  final name = _baseName(path);
  final i = name.lastIndexOf('.');
  return i > 0 && i < name.length - 1 ? name.substring(i) : '';
}

/// Python's `Path.relative_to`. On Windows ([windows] defaults to the host)
/// the parts of [root] match regardless of case, like `WindowsPath`; the
/// result keeps the case of [path].
String relativeTo(String path, String root, {bool? windows}) {
  final onWindows = windows ?? Platform.isWindows;
  final p = pathParts(path, windows: onWindows);
  final r = pathParts(root, windows: onWindows);
  if (p.length < r.length) {
    throw ArgumentError('$path is not in $root');
  }
  for (var i = 0; i < r.length; i++) {
    final same = onWindows ? p[i].toLowerCase() == r[i].toLowerCase() : p[i] == r[i];
    if (!same) throw ArgumentError('$path is not in $root');
  }
  return _joinParts(p.sublist(r.length));
}

/// Python's order of paths: part by part, each part by code point. On
/// Windows it ignores case, like `WindowsPath`.
int comparePaths(String a, String b, {bool? windows}) {
  final onWindows = windows ?? Platform.isWindows;
  String key(String path) {
    final normal = normalizePath(path, windows: onWindows);
    return onWindows ? normal.toLowerCase() : normal;
  }

  final pa = key(a).split('/');
  final pb = key(b).split('/');
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final c = pyCompare(pa[i], pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// The Gradle source set a file is in (`main`, `debug`, ...): the name in
/// the last `src/<name>/res/...` or `src/<name>/AndroidManifest.xml` of its
/// path. Null if the path has no such shape.
String? sourceSet(String path) {
  final parts = pathParts(path);
  for (var i = parts.length - 3; i >= 0; i--) {
    if (parts[i] != 'src') continue;
    final rest = parts.sublist(i + 2);
    if ((rest.length == 1 && rest.first == 'AndroidManifest.xml') || (rest.first == 'res' && rest.length > 1)) {
      return parts[i + 1];
    }
  }
  return null;
}

/// Whether a styles.xml is in a source set other than main. The path must
/// look like one and have a src/main next to it on disk, as every Android
/// module does; an unrelated `src/<name>/res` directory is judged.
bool _buildTypeStyles(String path, String relative) {
  final name = sourceSet(relative);
  if (name == null || name == 'main') return false;
  final parts = pathParts(path);
  final i = [
    for (var k = 0; k < parts.length - 2; k++)
      if (parts[k] == 'src' && parts[k + 1] == name) k,
  ].reduce((a, b) => a > b ? a : b);
  return Directory(_joinParts([...parts.sublist(0, i + 1), 'main'])).existsSync();
}

/// Reads the known file types among [paths]. [root] only shortens names in
/// the report.
AppInputs readPaths(List<String> paths, {String? root}) {
  final inputs = AppInputs();
  final given = <String, int>{
    for (var i = 0; i < paths.length; i++) normalizePath(paths[i]): i,
  };

  // Look for source sets below the input root, including a src directory
  // supplied as the root itself.
  String sourcePath(String path) {
    if (root == null) return path;
    final relative = relativeTo(path, root);
    return _baseName(root) == 'src' ? 'src/$relative' : relative;
  }

  // src/main's manifest first: build-type manifests (src/debug, src/profile)
  // only add to the base source set; they do not decide the audited theme.
  // Other manifests keep the order they were given.
  (int, int) order(String path) =>
      _baseName(path) == 'AndroidManifest.xml' && sourceSet(sourcePath(path)) != 'main' ? (1, given[path]!) : (0, 0);

  final sorted = [for (final p in paths) normalizePath(p)];
  final keys = {for (final p in sorted) p: order(p)};
  final index = {for (var i = 0; i < sorted.length; i++) i: sorted[i]};
  final positions = [for (var i = 0; i < sorted.length; i++) i]..sort((a, b) {
      final ka = keys[index[a]]!;
      final kb = keys[index[b]]!;
      if (ka.$1 != kb.$1) return ka.$1.compareTo(kb.$1);
      if (ka.$2 != kb.$2) return ka.$2.compareTo(kb.$2);
      final byPath = comparePaths(index[a]!, index[b]!);
      return byPath != 0 ? byPath : a.compareTo(b);
    });

  for (final path in [for (final i in positions) index[i]!]) {
    final name = root != null ? relativeTo(path, root) : path;
    final base = _baseName(path);
    String text() => universalNewlines(readPyText(path));
    if (base == 'build.gradle' || base == 'build.gradle.kts') {
      readGradle(text(), name, inputs);
    } else if (base == 'AndroidManifest.xml') {
      readManifest(text(), name, inputs);
    } else if (base == 'styles.xml' || (_suffix(path) == '.xml' && _isValues(_parentName(path)))) {
      final parent = _parentName(path);
      final qualifier = _isValues(parent) ? parent : 'values';
      final onlyWithStyles = base != 'styles.xml';
      if (!_buildTypeStyles(path, sourcePath(path))) {
        if (!readStyles(text(), name, qualifier, inputs, onlyWithStyles: onlyWithStyles)) continue;
      } else {
        // a build-type source set: recorded, not judged
        final variant = AppInputs();
        if (!readStyles(text(), name, qualifier, variant, onlyWithStyles: onlyWithStyles)) continue;
        inputs.variantStyles.addAll(variant.styles);
      }
    } else if (_suffix(path) == '.dart') {
      readDart(text(), name, inputs);
    } else {
      continue;
    }
    inputs.files.add(name);
  }
  return inputs;
}

bool _isValues(String name) => name == 'values' || name.startsWith('values-');

const _generatedDirectories = {'.dart_tool', '.git', '.gradle', 'build'};
const _nonAppDirectories = {'example', 'integration_test', 'test', 'test_driver'};

/// Finds inputs in a Flutter app or a directory of snippets.
AppInputs discover(String root) {
  final wanted = <String>[];
  // Python's `rglob` finds nothing below a missing path or a plain file.
  if (!FileSystemEntity.isDirectorySync(root)) return readPaths(wanted, root: root);
  final modulePath = Directory('$root/android/app').existsSync()
      ? ['android', 'app']
      : Directory('$root/app').existsSync()
          ? ['app']
          : const <String>[];
  final hasLib = Directory('$root/lib').existsSync();
  final sourceSetRoot = modulePath.isEmpty && _baseName(root) == 'src';
  for (final entity in _walk(Directory(root), skipNonAppDirectories: !sourceSetRoot)) {
    final path = entity.path;
    final isFile = entity is File || (entity is Link && FileSystemEntity.isFileSync(path));
    if (!isFile) continue;
    final rel = pathParts(relativeTo(path, root));
    final dartInput = _suffix(path) == '.dart' &&
        (hasLib ? rel.first == 'lib' : !rel.take(rel.length - 1).any(_nonAppDirectories.contains));
    final androidPath = sourceSetRoot ? ['src', ...rel] : rel;
    if (dartInput || _isAndroidInput(androidPath, modulePath)) {
      wanted.add(normalizePath(path));
    }
  }
  wanted.sort(comparePaths);
  return readPaths(wanted, root: root);
}

bool _isAndroidInput(List<String> path, List<String> modulePath) {
  if (path.length <= modulePath.length) return false;
  for (final (index, component) in modulePath.indexed) {
    if (path[index] != component) return false;
  }
  return switch (path.sublist(modulePath.length)) {
    ['build.gradle' || 'build.gradle.kts' || 'AndroidManifest.xml' || 'styles.xml'] => true,
    ['src', _, 'AndroidManifest.xml'] => true,
    ['src', _, 'res', final values, final file] ||
    ['res', final values, final file] ||
    [final values, final file] =>
      _isValues(values) && _suffix(file) == '.xml',
    _ => false,
  };
}

/// Every entity below [dir], without following links. Like Python's `rglob`,
/// it skips a directory that it cannot list and reads the rest.
Iterable<FileSystemEntity> _walk(Directory dir, {bool skipNonAppDirectories = false}) sync* {
  final List<FileSystemEntity> children;
  try {
    children = dir.listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entity in children) {
    yield entity;
    if (entity is! Directory) continue;
    final name = _baseName(entity.path);
    if (_generatedDirectories.contains(name)) continue;
    if (skipNonAppDirectories && _nonAppDirectories.contains(name)) continue;
    yield* _walk(entity);
  }
}
