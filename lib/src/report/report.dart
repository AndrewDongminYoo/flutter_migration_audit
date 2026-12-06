import 'dart:convert';

import '../audit/audit.dart';
import '../audit/finding.dart';
import '../data/sources.g.dart';
import '../podfile/podfile_template.dart';
import '../version.dart';
import 'ansi.dart';

const _order = [Verdict.affected, Verdict.needsCheck, Verdict.notAffected];

List<Finding> _sorted(List<Finding> findings) => [for (final v in _order) ...findings.where((f) => f.verdict == v)];

String _platformName(ApplePlatform p) => p == ApplePlatform.ios ? 'iOS' : 'macOS';

/// `ios/Podfile:10-18,21` for a finding with lines, else the file alone.
String location(Finding f) {
  if (f.lines.isEmpty) return f.file;
  final parts = <String>[];
  var start = f.lines.first;
  var end = start;
  for (final n in f.lines.skip(1)) {
    if (n == end + 1) {
      end = n;
    } else {
      parts.add(start == end ? '$start' : '$start-$end');
      start = end = n;
    }
  }
  parts.add(start == end ? '$start' : '$start-$end');
  return '${f.file}:${parts.join(',')}';
}

Map<Verdict, int> _counts(AuditReport report) {
  final counts = {for (final v in Verdict.values) v: 0};
  for (final p in report.platforms) {
    for (final f in p.findings) {
      counts[f.verdict] = counts[f.verdict]! + 1;
    }
  }
  return counts;
}

/// The English text report. Each finding names its sources by number; the
/// quotes and links follow once, at the end.
String toText(AuditReport report, {bool color = false}) {
  final style = color ? AnsiStyle.colored : AnsiStyle.plain;
  final numbers = <String, int>{};
  int number(String id) => numbers.putIfAbsent(id, () => numbers.length + 1);
  final out = StringBuffer()
    ..writeln(style.bold('flutter_migration_audit $packageVersion: CocoaPods to Swift Package Manager'))
    ..writeln('App: ${report.appDir}')
    ..writeln('Rules verified against $rulesVerifiedAgainst');
  for (final p in report.platforms) {
    out
      ..writeln()
      ..writeln(style.bold('${_platformName(p.platform)}: ${p.stage.label}'));
    final template = p.template;
    if (template != null) {
      out.writeln(
          style.dim('  Closest Flutter Podfile template: ${template.origins.first} to ${template.origins.last}'));
    }
    for (final f in _sorted(p.findings)) {
      out
        ..writeln()
        ..writeln('  ${style.verdictBadge(f.verdict)} ${style.cyan(location(f))}')
        ..writeln('    ${style.bold(f.title)}')
        ..writeln('    ${f.detail}');
      if (f.action != null) out.writeln('    ${style.bold('Action:')} ${f.action}');
      if (f.verification != null) out.writeln('    ${style.bold('Check:')} ${f.verification}');
      if (f.sources.isNotEmpty) {
        out.writeln('    ${style.bold('Sources:')} ${f.sources.map((id) => '[${number(id)}]').join(' ')}');
      }
    }
  }
  final c = _counts(report);
  out
    ..writeln()
    ..writeln(style.summaryLine(c));
  if (numbers.isNotEmpty) {
    out
      ..writeln()
      ..writeln(style.bold('Sources'));
    for (final e in numbers.entries) {
      final s = sources[e.key]!;
      out
        ..writeln()
        ..writeln('[${e.value}] "${s.quote}"')
        ..writeln('    ${s.document.title}');
      if (s.document.pinned != null) out.writeln(style.dim('    Pinned: ${s.document.pinned}'));
      out.writeln(style.dim('    Live: ${s.document.live}'));
    }
  }
  return out.toString();
}

/// The JSON report, with the same fields as the text report.
String toJson(AuditReport report) {
  final c = _counts(report);
  final data = {
    'tool': 'flutter_migration_audit',
    'version': packageVersion,
    'rulesVerifiedAgainst': rulesVerifiedAgainst,
    'app': report.appDir,
    'platforms': [
      for (final p in report.platforms)
        {
          'platform': p.platform.name,
          'stage': p.stage.name,
          'stageLabel': p.stage.label,
          'closestTemplate': p.template?.origins,
          'findings': [
            for (final f in _sorted(p.findings))
              {
                'rule': f.rule,
                'verdict': f.verdict.label,
                'file': f.file,
                'lines': f.lines,
                'title': f.title,
                'detail': f.detail,
                'action': f.action,
                'verification': f.verification,
                'sources': [
                  for (final id in f.sources)
                    {
                      'id': id,
                      'quote': sources[id]!.quote,
                      'document': sources[id]!.document.title,
                      'pinned': sources[id]!.document.pinned,
                      'live': sources[id]!.document.live,
                    },
                ],
              },
          ],
        },
    ],
    'summary': {for (final v in Verdict.values) v.label: c[v]},
  };
  return '${const JsonEncoder.withIndent('  ').convert(data)}\n';
}
