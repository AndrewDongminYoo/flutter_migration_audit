// The Dart evidence generator for the edge-to-edge rules, in progress. It
// will write lib/src/data/edge_to_edge_evidence.g.dart from the docs that
// data/manifest/ pins. It reads flutter/website docs now; the API docs come
// next. Until then it does not write the file.
//
// Usage: dart run tool/extract_evidence.dart --check-website [--clone <dir>] [--specs <file>]
//
// --check-website reads the flutter/website docs at the pinned commits from
// data/raw/website.git or --clone (a bare partial clone, made if missing), finds the
// evidence of every spec in tool/edge_to_edge_specs.yaml that the current
// evidence file answers from a website doc, and compares each record with
// that file. It exits 1 on any difference.
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';

import 'src/evidence_specs.dart';
import 'src/website_check.dart';
import 'src/website_docs.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addFlag('check-website', negatable: false, help: 'Compare the website evidence with the evidence file.')
    ..addOption('clone', defaultsTo: websiteClonePath, help: 'The bare partial clone of flutter/website.')
    ..addOption('specs', defaultsTo: evidenceSpecsFile, help: 'The spec file.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults options;
  try {
    options = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (options['help'] as bool || !(options['check-website'] as bool)) {
    stdout.writeln('Usage: dart run tool/extract_evidence.dart --check-website\n\n${parser.usage}');
    exit(options['help'] as bool ? 0 : 64);
  }

  try {
    final specs = EvidenceSpecs.read(options['specs'] as String);
    final clone = await WebsiteClone.ensure(options['clone'] as String);
    final snapshots = neededSnapshots(specs, edgeToEdgeEvidence);
    final result = checkWebsite(
      specs: specs,
      frozen: edgeToEdgeEvidence,
      sources: await readWebsiteSources(clone, snapshots),
    );
    result.differences.forEach(stderr.writeln);
    stdout.writeln(
      'Compared ${result.compared} website records with lib/src/data/edge_to_edge_evidence.g.dart: '
      '${result.differences.length} differences.',
    );
    exit(result.differences.isEmpty ? 0 : 1);
  } on WebsiteDocsError catch (e) {
    stderr.writeln('extract_evidence: $e');
    exit(1);
  } on FormatException catch (e) {
    stderr.writeln('extract_evidence: ${e.message}');
    exit(1);
  }
}
