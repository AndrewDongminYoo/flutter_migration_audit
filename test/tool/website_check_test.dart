// Tests of the website check and the clone checks that need no
// flutter/website clone, so they run in every test run.
import 'dart:io';

import 'package:flutter_migration_audit/src/data/edge_to_edge_evidence.g.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/doc_evidence.dart';
import 'package:test/test.dart';

import '../../tool/src/evidence_specs.dart';
import '../../tool/src/partial_clone.dart';
import '../../tool/src/website_check.dart';
import '../../tool/src/website_docs.dart';

DocEvidence _copy(
  DocEvidence e, {
  String? url,
  String? pinned,
  String? revision,
}) =>
    DocEvidence(
      specKey: e.specKey,
      quote: e.quote,
      title: e.title,
      heading: e.heading,
      url: url ?? e.url,
      pinned: pinned ?? e.pinned,
      snapshotId: e.snapshotId,
      revision: revision ?? e.revision,
      laterCorrection: e.laterCorrection,
    );

void main() {
  final website = [
    for (final MapEntry(key: target, value: records) in edgeToEdgeEvidence.entries)
      for (final e in records.values)
        if (e.url.startsWith('https://docs.flutter.dev/')) (target, e),
  ];
  final api = [
    for (final records in edgeToEdgeEvidence.values)
      for (final e in records.values)
        if (e.url.startsWith('https://api.flutter.dev/')) e,
  ];

  test('the evidence file has website and API records and no other kind', () {
    expect(website, isNotEmpty);
    expect(api, isNotEmpty);
    final all = [for (final r in edgeToEdgeEvidence.values) ...r.values];
    expect(website.length + api.length, all.length);
  });

  test('each source field alone marks a record as website evidence', () {
    for (final (_, e) in website) {
      expect(isWebsiteEvidence(e), isTrue, reason: e.specKey);
      expect(hasMixedSource(e), isFalse, reason: e.specKey);
    }
    for (final e in api) {
      expect(isWebsiteEvidence(e), isFalse, reason: e.specKey);
      expect(hasMixedSource(e), isFalse, reason: e.specKey);
    }
    final (_, w) = website.first;
    final a = api.first;
    expect(isWebsiteEvidence(_copy(a, url: w.url)), isTrue);
    expect(isWebsiteEvidence(_copy(a, pinned: w.pinned)), isTrue);
    expect(isWebsiteEvidence(_copy(a, revision: w.revision)), isTrue);
  });

  group('a website record with one changed source field', () {
    final specs = EvidenceSpecs.read();
    final (target, w) = website.first;
    final a = api.first;

    for (final (name, changed) in [
      ('revision is a tag', _copy(w, revision: a.revision)),
      ('pinned is in flutter/flutter', _copy(w, pinned: a.pinned)),
      ('url is an API page', _copy(w, url: a.url)),
    ]) {
      test('is still compared and fails when its $name', () {
        final result = checkWebsite(
          specs: specs,
          frozen: {
            target: {w.specKey: changed},
          },
          sources: [],
        );
        expect(result.compared, 1);
        expect(
          result.differences,
          contains(startsWith('($target, ${w.specKey}): pinned, url, and revision do not agree')),
        );
      });
    }
  });

  group('WebsiteClone.open', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('website_clone_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    void git(List<String> args) {
      final result = Process.runSync('git', args);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    test('returns null when nothing is at the path', () {
      expect(WebsiteClone.open('${temp.path}/missing.git'), isNull);
    });

    test('opens a bare repository', () {
      git(['init', '-q', '--bare', '${temp.path}/clone.git']);
      expect(WebsiteClone.open('${temp.path}/clone.git')?.path, '${temp.path}/clone.git');
    });

    test('rejects a directory inside a working tree', () {
      git(['init', '-q', '${temp.path}/project']);
      Directory('${temp.path}/project/tool').createSync();
      expect(() => WebsiteClone.open('${temp.path}/project/tool'), throwsA(isA<DocsError>()));
      expect(() => WebsiteClone.open('${temp.path}/project/.git'), throwsA(isA<DocsError>()));
    });

    test('rejects a directory that is not a repository', () {
      Directory('${temp.path}/plain').createSync();
      expect(() => WebsiteClone.open('${temp.path}/plain'), throwsA(isA<DocsError>()));
    });
  });

  group('WebsiteClone.ensure', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('website_clone_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('does not write the config of a clone that is already there', () async {
      final path = '${temp.path}/clone.git';
      final init = Process.runSync('git', ['init', '-q', '--bare', path]);
      expect(init.exitCode, 0, reason: '${init.stderr}');
      final config = File('$path/config');
      final before = config.readAsStringSync();
      // A read-only config makes any `git config` write fail.
      expect(Process.runSync('chmod', ['a-w', config.path, path]).exitCode, 0);
      addTearDown(() => Process.runSync('chmod', ['u+w', config.path, path]));
      expect((await WebsiteClone.ensure(path)).path, path);
      expect(config.readAsStringSync(), before);
      for (final key in ['core.commitGraph', 'fetch.writeCommitGraph', 'gc.writeCommitGraph']) {
        final result = Process.runSync('git', ['--git-dir=$path', 'config', '--get', key]);
        expect(result.exitCode, 1, reason: '$key is set: ${result.stdout}');
      }
    });
  });
}
