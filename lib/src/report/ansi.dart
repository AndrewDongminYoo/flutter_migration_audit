import '../audit/finding.dart';

/// Resolves whether ANSI color output should be enabled.
///
/// An explicit `--color` or `--no-color` flag wins. Otherwise, a non-empty
/// `NO_COLOR` environment variable (https://no-color.org/) disables color, and
/// color is enabled only when the output stream supports ANSI escapes.
bool resolveColor({
  required bool? colorFlag,
  required bool supportsAnsi,
  required Map<String, String> environment,
}) {
  if (colorFlag != null) return colorFlag;
  final noColor = environment['NO_COLOR'];
  if (noColor != null && noColor.isNotEmpty) return false;
  return supportsAnsi;
}

/// Minimal ANSI escape formatter for terminal text reports.
///
/// When [enabled] is false, every method returns the input unchanged so plain
/// output and golden files stay byte-for-byte identical.
class AnsiStyle {
  const AnsiStyle({required this.enabled});

  static const plain = AnsiStyle(enabled: false);
  static const colored = AnsiStyle(enabled: true);

  final bool enabled;

  String _wrap(String code, String text) => enabled ? '\x1B[${code}m$text\x1B[0m' : text;

  String bold(String text) => _wrap('1', text);
  String dim(String text) => _wrap('2', text);
  String cyan(String text) => _wrap('36', text);
  String redBold(String text) => _wrap('1;31', text);
  String yellowBold(String text) => _wrap('1;33', text);
  String greenBold(String text) => _wrap('1;32', text);

  String verdictBadge(Verdict verdict) => verdictText(verdict, '[${verdict.label}]');

  String verdictText(Verdict verdict, String text) => switch (verdict) {
        Verdict.affected => redBold(text),
        Verdict.needsCheck => yellowBold(text),
        Verdict.notAffected => greenBold(text),
      };

  /// Formats the summary counts line, highlighting non-zero counts in their
  /// verdict color.
  String summaryLine(Map<Verdict, int> counts) {
    String part(Verdict v) {
      final n = counts[v] ?? 0;
      final label = '$n ${v.label}';
      return n > 0 ? verdictText(v, label) : label;
    }

    return '${bold('Summary:')} ${part(Verdict.affected)}, ${part(Verdict.needsCheck)}, ${part(Verdict.notAffected)}';
  }
}
