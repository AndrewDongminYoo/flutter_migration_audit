/// The verdict of one finding.
enum Verdict {
  /// The developer must act: before or during CocoaPods removal, or for the
  /// Flutter upgrade.
  affected('affected'),

  /// Nothing to do: the line goes away with CocoaPods, or the app already
  /// meets the condition.
  notAffected('not affected'),

  /// The tool cannot tell what to do; it says what to find out.
  needsCheck('needs check');

  const Verdict(this.label);

  final String label;
}

/// One result of the audit, tied to a file and, for a Podfile, to its lines.
class Finding {
  const Finding({
    required this.rule,
    required this.file,
    required this.verdict,
    required this.title,
    required this.detail,
    this.lines = const [],
    this.action,
    this.verification,
    this.sources = const [],
  });

  /// A stable id of the rule that produced this finding.
  final String rule;

  /// The file, relative to the app directory.
  final String file;

  /// 1-based line numbers in [file], in order; empty for a file-level finding.
  final List<int> lines;

  final Verdict verdict;
  final String title;
  final String detail;

  /// What to do. Null when there is nothing to do, or when the tool has no
  /// source for an action (then the verdict is [Verdict.needsCheck]).
  final String? action;

  /// How to check that [action] worked, or what to look at.
  final String? verification;

  /// Ids of entries in `sources`.
  final List<String> sources;
}
