import '../data/podfile_templates.g.dart';
import 'podfile_reader.dart';
import 'podfile_template.dart';

/// Where a line of the app's `Podfile` comes from.
enum LineOrigin {
  /// The line is in the closest Flutter template.
  template,

  /// The line is not in the closest template but is in another shipped
  /// template of the same platform. It may be an old template line, or a hand
  /// edit that happens to equal one (`use_modular_headers!` was in early
  /// templates), so rules still check it.
  drift,

  /// No shipped template has the line: someone wrote it.
  handEdit,

  /// An empty line.
  blank,
}

class MatchedLine {
  const MatchedLine(this.line, this.origin);

  final PodfileLine line;
  final LineOrigin origin;
}

class TemplateMatch {
  const TemplateMatch({required this.template, required this.lines, required this.missingTemplateLines});

  /// The shipped template with the fewest differing lines.
  final PodfileTemplate template;

  final List<MatchedLine> lines;

  /// Non-blank lines of [template] that the app's `Podfile` does not have.
  final List<String> missingTemplateLines;

  Iterable<MatchedLine> get handEdits => lines.where((l) => l.origin == LineOrigin.handEdit);

  /// Every line that the closest template does not have: the lines rules check.
  Iterable<MatchedLine> get changed =>
      lines.where((l) => l.origin == LineOrigin.handEdit || l.origin == LineOrigin.drift);
}

/// Compares lines after trimming and collapsing runs of spaces, so that
/// indentation changes are not hand edits.
String normalizeLine(String line) => line.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Matches [podfile] against every shipped template of [platform] and labels
/// each line. [appTarget] is the name of the app target: the templates'
/// `target 'Runner' do` and `target 'RunnerTests' do` lines are compared as
/// if they named [appTarget] and `<appTarget>Tests`. A podfile line
/// `target 'RunnerTests' do` also matches the test target line, because
/// renaming the app target in Xcode leaves the test target's name as it was.
TemplateMatch matchTemplate(
  List<PodfileLine> podfile,
  ApplePlatform platform, {
  List<PodfileTemplate> templates = podfileTemplates,
  String appTarget = 'Runner',
}) {
  final candidates = templates.where((t) => t.platform == platform).toList();
  if (candidates.isEmpty) throw ArgumentError('No template for $platform.');

  final appLines = [
    for (final l in podfile)
      if (!l.isBlank) l
  ];
  const runnerTests = "target 'RunnerTests' do";
  // Normalized like the podfile lines, so that a name with a run of spaces
  // still matches.
  final testsTarget = normalizeLine("target '${appTarget}Tests' do");
  final renamed = {"target 'Runner' do": normalizeLine("target '$appTarget' do"), runnerTests: testsTarget};
  String templateKey(String line) {
    final key = normalizeLine(line);
    return renamed[key] ?? key;
  }

  String appKey(String line) {
    final key = normalizeLine(line);
    return key == runnerTests ? testsTarget : key;
  }

  final appKeys = [for (final l in appLines) appKey(l.text)];

  PodfileTemplate? best;
  Set<int>? bestMatched;
  List<String>? bestMissing;
  var bestCost = -1;
  for (final template in candidates) {
    final templateKeys = [
      for (final l in template.text.split('\n'))
        if (l.trim().isNotEmpty) templateKey(l),
    ];
    final pairs = _lcs(appKeys, templateKeys);
    final cost = (appKeys.length - pairs.length) + (templateKeys.length - pairs.length);
    // Ties go to the later template: shipped templates are ordered oldest first.
    if (best == null || cost <= bestCost) {
      best = template;
      bestCost = cost;
      bestMatched = {for (final p in pairs) p.$1};
      final matchedTemplate = {for (final p in pairs) p.$2};
      bestMissing = [
        for (var i = 0; i < templateKeys.length; i++)
          if (!matchedTemplate.contains(i)) templateKeys[i],
      ];
    }
  }

  final otherKeys = <String>{
    for (final t in candidates)
      if (!identical(t, best))
        for (final l in t.text.split('\n'))
          if (l.trim().isNotEmpty) templateKey(l),
  };

  final indexOf = {for (var i = 0; i < appLines.length; i++) appLines[i].number: i};
  final labelled = <MatchedLine>[
    for (final line in podfile)
      MatchedLine(
        line,
        line.isBlank
            ? LineOrigin.blank
            : bestMatched!.contains(indexOf[line.number])
                ? LineOrigin.template
                : otherKeys.contains(appKey(line.text))
                    ? LineOrigin.drift
                    : LineOrigin.handEdit,
      ),
  ];
  return TemplateMatch(template: best!, lines: labelled, missingTemplateLines: bestMissing!);
}

/// Longest common subsequence of [a] and [b], as index pairs in order.
List<(int, int)> _lcs(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  final table = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      table[i][j] = a[i] == b[j]
          ? table[i + 1][j + 1] + 1
          : (table[i + 1][j] >= table[i][j + 1] ? table[i + 1][j] : table[i][j + 1]);
    }
  }
  final pairs = <(int, int)>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      pairs.add((i, j));
      i++;
      j++;
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return pairs;
}
