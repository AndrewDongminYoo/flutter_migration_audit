// Compares the website records of lib/src/data/edge_to_edge_evidence.g.dart
// with the flutter/website docs at the pinned commits. It writes nothing.
//
// Usage: dart run tool/check_website_evidence.dart [--clone <dir>] [--specs <file>]
//        dart run tool/extract_evidence.dart --check-website [--clone <dir>] [--specs <file>]
//
// It reads the docs from data/raw/website.git or --clone (a bare partial
// clone, made if missing), finds the evidence of every spec in
// tool/edge_to_edge_specs.yaml that the current evidence file answers from a
// website doc, and compares each record with that file. It exits 1 on any
// difference.
//
// This script imports the evidence file. tool/extract_evidence.dart does not,
// so the generator still compiles when that file is missing or broken.
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';

import 'src/evidence_generator.dart';
import 'src/evidence_specs.dart';
import 'src/partial_clone.dart';
import 'src/website_check.dart';
import 'src/website_docs.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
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
  if (options['help'] as bool || options.rest.isNotEmpty) {
    stdout.writeln('Usage: dart run tool/check_website_evidence.dart\n\n${parser.usage}');
    exit(options['help'] as bool ? 0 : 64);
  }

  try {
    final specs = EvidenceSpecs.read(options['specs'] as String);
    final website = await WebsiteClone.ensure(options['clone'] as String);
    final result = checkWebsite(
      specs: specs,
      frozen: edgeToEdgeEvidence,
      sources: await readWebsiteSources(website, neededSnapshots(specs, edgeToEdgeEvidence)),
    );
    result.differences.forEach(stderr.writeln);
    stdout.writeln(
      'Compared ${result.compared} website records with $evidenceOutputPath: '
      '${result.differences.length} differences.',
    );
    exit(result.differences.isEmpty ? 0 : 1);
  } on DocsError catch (e) {
    stderr.writeln('check_website_evidence: $e');
    exit(1);
  } on FormatException catch (e) {
    stderr.writeln('check_website_evidence: ${e.message}');
    exit(1);
  }
}
