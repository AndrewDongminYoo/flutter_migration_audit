/// The English text and JSON reports of the edge-to-edge audit. The layout
/// follows the removed Python `report.py`; the style follows the SwiftPM report in
/// `lib/src/report/report.dart`.
library;

import 'dart:convert';

import '../audit/finding.dart';
import '../report/ansi.dart';
import '../version.dart';
import 'doc_evidence.dart';
import 'rules.dart';

const _order = [Verdict.affected, Verdict.needsCheck, Verdict.notAffected];

List<EdgeToEdgeFinding> _sorted(List<EdgeToEdgeFinding> findings) => [
      for (final v in _order) ...findings.where((f) => f.verdict == v),
    ];

Map<Verdict, int> _counts(EdgeToEdgeReport report) => {
      for (final v in Verdict.values) v: report.findings.where((f) => f.verdict == v).length,
    };

final _snapshot = RegExp(r'^flutter-(\d+\.\d+)$');
final _commit = RegExp(r'^[0-9a-f]{40}$');

/// Which docs revision a quote comes from, such as
/// `Flutter 3.27 docs (flutter/website d69db60f99)`.
String sourceLabel(DocEvidence e) {
  final m = _snapshot.firstMatch(e.snapshotId);
  final version = m != null ? 'Flutter ${m.group(1)} docs' : 'current docs';
  final repo = _commit.hasMatch(e.revision) ? 'flutter/website' : 'flutter/flutter';
  final rev = e.revision.length > 10 ? e.revision.substring(0, 10) : e.revision;
  final label = '$version ($repo $rev)';
  return e.laterCorrection ? '$label · corrected after the target release' : label;
}

String _where(DocEvidence e) => e.heading.isEmpty ? e.title : '${e.title} › ${e.heading}';

/// The English text report.
String toText(EdgeToEdgeReport report, {required String appDir, bool color = false}) {
  final style = color ? AnsiStyle.colored : AnsiStyle.plain;
  final c = _counts(report);
  final out = StringBuffer()
    ..writeln(style.bold('flutter_migration_audit $packageVersion: Android system bars and edge-to-edge'))
    ..writeln('Flutter ${report.current} → ${report.target}')
    ..writeln('App: $appDir')
    ..writeln('Inputs: ${report.files.isEmpty ? '(none)' : report.files.join(', ')}')
    ..writeln()
    ..writeln(style.summaryLine(c));
  for (final f in _sorted(report.findings)) {
    out
      ..writeln()
      ..writeln('${style.verdictBadge(f.verdict)} ${style.bold(f.title)}')
      ..writeln('  ${f.reason}');
    if (f.clues.isNotEmpty) {
      out.writeln('  ${style.bold('App clues:')}');
      for (final clue in f.clues) {
        out.writeln('    ${style.cyan(clue.render())}');
      }
    }
    if (f.evidence.isNotEmpty) {
      out.writeln('  ${style.bold('Doc evidence:')}');
      for (final e in f.evidence) {
        out
          ..writeln('    "${e.quote}"')
          ..writeln(style.dim('      ${_where(e)} · ${sourceLabel(e)}'))
          ..writeln(style.dim('      Live: ${e.url}'))
          ..writeln(style.dim('      Pinned: ${e.pinned}'));
      }
    }
    if (f.missingEvidence.isNotEmpty) {
      out.writeln('  ${style.bold('Missing evidence:')} ${f.missingEvidence.join(', ')}');
    }
    if (f.check != null) out.writeln('  ${style.bold('Check:')} ${f.check}');
    if (f.tests.isNotEmpty) {
      out.writeln('  ${style.bold('Device tests:')}');
      for (final t in f.tests) {
        out.writeln('    - $t');
      }
    }
  }
  if (report.notes.isNotEmpty) {
    out.writeln();
    for (final note in report.notes) {
      out.writeln('${style.yellowBold('Note:')} $note');
    }
  }
  return out.toString();
}

/// The JSON report, with the same information as the text report.
String toJson(EdgeToEdgeReport report, {required String appDir}) {
  final c = _counts(report);
  final data = {
    'tool': 'flutter_migration_audit',
    'version': packageVersion,
    'audit': 'edge-to-edge',
    'from': report.current,
    'to': report.target,
    'app': appDir,
    'inputs': report.files,
    'findings': [
      for (final f in _sorted(report.findings))
        {
          'key': f.key,
          'verdict': f.verdict.label,
          'title': f.title,
          'reason': f.reason,
          'clues': [for (final clue in f.clues) clue.toJson()],
          'evidence': [
            for (final e in f.evidence)
              {
                'spec': e.specKey,
                'quote': e.quote,
                'title': e.title,
                'heading': e.heading,
                'source': sourceLabel(e),
                'snapshot': e.snapshotId,
                'revision': e.revision,
                'laterCorrection': e.laterCorrection,
                'live': e.url,
                'pinned': e.pinned,
              },
          ],
          'missingEvidence': f.missingEvidence,
          'check': f.check,
          'tests': f.tests,
        },
    ],
    'notes': report.notes,
    'summary': {for (final v in Verdict.values) v.label: c[v]},
  };
  return '${const JsonEncoder.withIndent('  ').convert(data)}\n';
}
