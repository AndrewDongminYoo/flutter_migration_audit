// Finds Flutter releases that the audits do not cover yet, and a pana release
// newer than the one CI pins. Run weekly by
// .github/workflows/watch-releases.yml, which opens or updates one issue with
// the report.
//
// Usage: dart run tool/check_releases.dart [--output <file>] [--as-of <tag>]
//
// It prints a summary. With --output it writes the report, in Korean as the
// issues of this repository are, to <file> when something is new, and
// deletes <file> otherwise. --as-of treats a release tag as the newest one
// that both audits cover, to try the report locally. It exits 1 when a
// source cannot be read.
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';

import 'extract_templates.dart' show newestTag;
import 'src/release_tags.dart';
import 'src/release_watch.dart';

const _flutterRepo = 'https://github.com/flutter/flutter.git';
const _ciWorkflow = '.github/workflows/ci.yml';
const _flutterExtension = 'packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt';
const _procedure = 'https://github.com/AndrewDongminYoo/flutter_migration_audit/blob/main/docs/flutter-releases.md';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('output', help: 'Write the report here when something is new; delete the file otherwise.')
    ..addOption('as-of', help: 'Treat this release tag as the newest that both audits cover.');
  final ArgResults options;
  try {
    options = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }

  try {
    final asOf = options.option('as-of');
    final asOfTag = asOf == null ? null : ReleaseTag.tryParse(asOf);
    if (asOf != null && asOfTag == null) throw FormatException('--as-of $asOf is not a release tag.');
    final newestTarget = asOfTag == null ? targetReleases().last.minor : (asOfTag.major, asOfTag.minor);
    final panaPinned = pinnedPana(File(_ciWorkflow).readAsStringSync());

    final updates = findUpdates(
      tags: await _releaseTags(),
      newestTag: asOfTag?.name ?? newestTag,
      newestTarget: newestTarget,
      panaPinned: panaPinned,
      panaLatest: await _latestPana(),
    );
    final targetSdks = {for (final t in updates.edgeToEdgeMinors) t.name: await _defaultTargetSdk(t.name)};

    final summary = updates.isEmpty
        ? 'Nothing new: Flutter releases up to ${asOfTag?.name ?? newestTag}, edge-to-edge targets up to '
            '${newestTarget.$1}.${newestTarget.$2}.x, pana $panaPinned.'
        : 'New: ${updates.spmTags.length} Flutter release tags for spm, '
            '${updates.edgeToEdgeMinors.length} minor releases for edge-to-edge, '
            'pana ${updates.panaUpdate ?? 'unchanged'}.';
    stdout.writeln(summary);

    final output = options.option('output');
    if (output == null) return;
    final file = File(output);
    if (updates.isEmpty) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    file.writeAsStringSync(_report(updates, targetSdks, asOfTag?.name ?? newestTag, newestTarget, panaPinned));
  } on Object catch (e) {
    stderr.writeln('check_releases: $e');
    exit(1);
  }
}

String _report(
  UpdateReport updates,
  Map<String, int?> targetSdks,
  String newest,
  (int, int) newestTarget,
  String panaPinned,
) {
  final out = StringBuffer()
    ..writeln('`tool/check_releases.dart`가 감사와 CI가 아직 다루지 않는 릴리스를 찾았습니다.')
    ..writeln('추가하는 절차는 [docs/flutter-releases.md]($_procedure)에 있습니다.')
    ..writeln();
  if (updates.spmTags.isNotEmpty) {
    out
      ..writeln('## `spm`: `newestTag`($newest)보다 새로운 Flutter 릴리스')
      ..writeln()
      ..writeln('- ${updates.spmTags.map((t) => '`${t.name}`').join(', ')}')
      ..writeln();
  }
  if (updates.edgeToEdgeMinors.isNotEmpty) {
    out
      ..writeln('## `edge-to-edge`: ${newestTarget.$1}.${newestTarget.$2}.x보다 새로운 minor 릴리스')
      ..writeln();
    for (final t in updates.edgeToEdgeMinors) {
      final sdk = targetSdks[t.name];
      out.writeln('- `${t.name}`: 기본 `targetSdk` ${sdk ?? '확인 불가(`$_flutterExtension`에서 찾지 못함)'}');
    }
    out.writeln();
  }
  if (updates.panaUpdate != null) {
    out
      ..writeln('## `pana`')
      ..writeln()
      ..writeln('- pub.dev의 최신 버전 `${updates.panaUpdate}`, CI가 고정한 버전 `$panaPinned`')
      ..writeln();
  }
  out.writeln('<!-- release-watch -->');
  return out.toString();
}

Future<List<ReleaseTag>> _releaseTags() async {
  final result = await Process.run('git', ['ls-remote', '--tags', '--refs', _flutterRepo]);
  if (result.exitCode != 0) throw ProcessException('git', ['ls-remote'], '${result.stderr}', result.exitCode);
  return [
    for (final line in const LineSplitter().convert(result.stdout as String))
      if (ReleaseTag.tryParse(line.split('refs/tags/').last) case final tag?) tag,
  ];
}

Future<String> _latestPana() async {
  final json = jsonDecode(await _get(Uri.parse('https://pub.dev/api/packages/pana'))) as Map<String, Object?>;
  return (json['latest']! as Map<String, Object?>)['version']! as String;
}

/// The default targetSdk at [tag], or null when the file is not at that tag
/// (HTTP 404) or does not declare it. Any other HTTP error is thrown.
Future<int?> _defaultTargetSdk(String tag) async {
  final uri = Uri.parse('https://raw.githubusercontent.com/flutter/flutter/$tag/$_flutterExtension');
  try {
    return defaultTargetSdk(await _get(uri));
  } on _HttpStatus catch (e) {
    if (e.status == 404) return null;
    rethrow;
  }
}

class _HttpStatus implements Exception {
  _HttpStatus(this.status, this.uri);

  final int status;
  final Uri uri;

  @override
  String toString() => 'HTTP $status from $uri';
}

Future<String> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(uri)).close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) throw _HttpStatus(response.statusCode, uri);
    return body;
  } finally {
    client.close();
  }
}
