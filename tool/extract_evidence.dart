// Writes lib/src/data/edge_to_edge_evidence.g.dart: the evidence of every
// spec in tool/edge_to_edge_specs.yaml for every target release, from the
// docs that data/manifest/ pins. Run `dart format` on the file afterwards.
//
// Usage: dart run tool/extract_evidence.dart [--clone <dir>] [--flutter-clone <dir>] [--specs <file>]
//        dart run tool/extract_evidence.dart --check-website [--clone <dir>] [--specs <file>]
//
// It reads the flutter/website docs at the pinned commits from
// data/raw/website.git or --clone, and rebuilds the API docs from the
// flutter/flutter sources at the pinned release tags in data/raw/flutter.git
// or --flutter-clone. Both are bare partial clones; a missing clone is made,
// and missing commits, tags, and blobs are fetched. A spec must match exactly
// one section, and an `expected_absent` pair none. On any failure it writes
// nothing and exits 1. It also exits 1 before reading any doc when the spec
// file does not give, for each target release, exactly the spec keys that
// the rules can request (`allSpecs`).
//
// --check-website runs tool/check_website_evidence.dart with --clone and
// --specs, and exits with its exit code. That script writes nothing. It
// compares every record of the current evidence file that comes from a
// website doc with the docs, and exits 1 on any difference. This script does
// not import the evidence file, so it still compiles and regenerates the file
// when the file is missing or broken.
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/spec_keys.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/versions.dart';

import 'src/api_docs.dart';
import 'src/evidence_generator.dart';
import 'src/evidence_specs.dart';
import 'src/partial_clone.dart';
import 'src/website_docs.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addFlag('check-website', negatable: false, help: 'Compare the website evidence with the evidence file.')
    ..addOption('clone', defaultsTo: websiteClonePath, help: 'The bare partial clone of flutter/website.')
    ..addOption('flutter-clone', defaultsTo: flutterClonePath, help: 'The bare partial clone of flutter/flutter.')
    ..addOption('specs', defaultsTo: evidenceSpecsFile, help: 'The spec file.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults options;
  try {
    options = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (options['help'] as bool || options.rest.isNotEmpty) {
    stdout.writeln('Usage: dart run tool/extract_evidence.dart [--check-website]\n\n${parser.usage}');
    exit(options['help'] as bool ? 0 : 64);
  }

  if (options['check-website'] as bool) {
    final check = await Process.start(
      Platform.resolvedExecutable,
      [
        'run',
        'tool/check_website_evidence.dart',
        '--clone',
        options['clone'] as String,
        '--specs',
        options['specs'] as String,
      ],
      mode: ProcessStartMode.inheritStdio,
    );
    exit(await check.exitCode);
  }

  try {
    final specs = EvidenceSpecs.read(options['specs'] as String);
    checkCoverage(specs, {for (final r in targetReleases()) r.snapshotId: allSpecs(r)});
    final website = await WebsiteClone.ensure(options['clone'] as String);
    final flutter = await FlutterClone.ensure(options['flutter-clone'] as String);
    final targets = [for (final r in targetReleases()) r.snapshotId];
    final docs = await readEvidenceDocs(website, flutter, snapshotsFor(specs, targets));
    final evidence = extractEvidence(specs, targets, docs);
    File(evidenceOutputPath).writeAsStringSync(renderEvidence(evidence));
    final records = evidence.records.values.fold(0, (n, r) => n + r.length);
    final absent = evidence.absent.values.fold(0, (n, a) => n + a.length);
    stdout.writeln('Wrote $records evidence records and $absent absent specs to $evidenceOutputPath.');
  } on DocsError catch (e) {
    stderr.writeln('extract_evidence: $e');
    exit(1);
  } on ExtractionError catch (e) {
    stderr.writeln('extract_evidence: $e');
    exit(1);
  } on FormatException catch (e) {
    stderr.writeln('extract_evidence: ${e.message}');
    exit(1);
  }
}
