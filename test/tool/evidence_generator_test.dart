// Tests of the evidence generator that need no clone, so they run in every
// test run.
import 'dart:io';

import 'package:flutter_migration_audit/src/edge_to_edge/doc_evidence.dart';
import 'package:test/test.dart';

import '../../tool/src/doc_chunks.dart';
import '../../tool/src/evidence_generator.dart';
import '../../tool/src/evidence_specs.dart';

const _specs = '''
specs:
  found:
    must_contain: the needle
    targets: [t1, t2]
  later:
    must_contain: the fix
    later_correction: [t1]
    targets: [t1]
  probe:
    must_contain: absent text
    kinds: [api]
    targets: [t1, t2]
expected_absent:
  t1: [probe]
  t2: [probe]
''';

Chunk _chunk(String id, String snapshot, String text, {String kind = 'guide'}) => Chunk(
      chunkId: '$id#0',
      docId: id,
      snapshotId: snapshot,
      kind: kind,
      title: 'Title $id',
      heading: 'Heading',
      text: text,
      url: 'https://docs.flutter.dev/$id',
      revision: 'rev-$snapshot',
    );

void main() {
  late Directory temp;
  late EvidenceSpecs specs;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('evidence_generator_test');
    final file = File('${temp.path}/specs.yaml')..writeAsStringSync(_specs);
    specs = EvidenceSpecs.read(file.path);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  EvidenceDocs docs(List<Chunk> chunks) =>
      EvidenceDocs(chunks, {for (final c in chunks) c.docId: 'https://github.com/x/${c.docId}'});

  final good = [
    _chunk('a', 't1', 'Has the needle here.'),
    _chunk('b', 't2', 'Also the  needle.'),
    _chunk('c', 'latest', "It's the fix for \$x."),
    _chunk('d', 't1', 'absent text', kind: 'guide'),
  ];

  test('checkCoverage passes when the spec file gives the requested keys in order', () {
    checkCoverage(specs, {
      't1': ['found', 'later', 'probe'],
      't2': ['found', 'probe'],
    });
  });

  test('checkCoverage fails on a missing, an extra, or a reordered key', () {
    expect(
      () => checkCoverage(specs, {
        't1': ['found', 'later', 'probe', 'gone'],
        't2': ['probe', 'found'],
      }),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t1): the spec file misses [gone] and adds []',
        '(t2): the spec file lists the requested spec keys in another order',
      ])),
    );
    expect(
      () => checkCoverage(specs, {
        't2': ['found'],
      }),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t2): the spec file misses [] and adds [probe]',
      ])),
    );
  });

  test('snapshotsFor reads the target and the latest snapshots', () {
    expect(snapshotsFor(specs, ['t1', 't2']), {'t1', 'latest', 't2'});
  });

  test('checkPinned passes when both manifests pin every snapshot', () {
    checkPinned({'t1', 'latest'}, {'t1', 'latest', 't2'}, {'t1', 'latest'});
  });

  test('checkPinned fails on a snapshot that a manifest does not pin', () {
    expect(
      () => checkPinned({'t1', 't2', 'latest'}, {'t1', 'latest'}, {'t1'}),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t2): the website docs manifest pins no docs',
        '(t2): the API docs manifest pins no docs',
        '(latest): the API docs manifest pins no docs',
      ])),
    );
  });

  test('extractEvidence gives one record per spec and the absent pairs in spec order', () {
    final evidence = extractEvidence(specs, ['t1', 't2'], docs(good));
    expect(evidence.records.keys, ['t1', 't2']);
    expect(evidence.records['t1']!.keys, ['found', 'later']);
    expect(evidence.records['t2']!.keys, ['found']);
    expect(evidence.absent, {
      't1': ['probe'],
      't2': ['probe'],
    });
    final later = evidence.records['t1']!['later']!;
    expect(later.laterCorrection, isTrue);
    expect(later.snapshotId, 'latest');
    expect(later.pinned, 'https://github.com/x/c');
    expect(later.quote, "It's the fix for \$x.");
  });

  test('later_correction and must_contain_at apply only to the targets they name', () {
    final file = File('${temp.path}/per_target.yaml')..writeAsStringSync('''
specs:
  fix:
    must_contain: the fix
    later_correction: [t1]
    targets: [t1, t2]
  reworded:
    must_contain: old words
    must_contain_at: {t2: new words}
    targets: [t1, t2]
expected_absent: {}
''');
    final perTarget = EvidenceSpecs.read(file.path);
    final fix = perTarget.specs['fix']!;
    expect(fix.requiredSnapshot('t1'), latestSnapshot);
    expect(fix.requiredSnapshot('t2'), 't2');
    expect(perTarget.specs['reworded']!.mustContainAt('t1'), 'old words');
    expect(perTarget.specs['reworded']!.mustContainAt('t2'), 'new words');

    final evidence = extractEvidence(
      perTarget,
      ['t1', 't2'],
      docs([
        _chunk('l', 'latest', 'Latest has the fix.'),
        _chunk('f', 't2', 'T2 has the fix too.'),
        _chunk('o', 't1', 'Some old words here.'),
        _chunk('n', 't2', 'Some new words here.'),
        _chunk('x', 't2', 'Old words stay in t2 as well.'),
      ]),
    );
    expect(evidence.records['t1']!['fix']!.laterCorrection, isTrue);
    expect(evidence.records['t1']!['fix']!.snapshotId, latestSnapshot);
    expect(evidence.records['t2']!['fix']!.laterCorrection, isFalse);
    expect(evidence.records['t2']!['fix']!.quote, 'T2 has the fix too.');
    expect(evidence.records['t1']!['reworded']!.quote, 'Some old words here.');
    expect(evidence.records['t2']!['reworded']!.quote, 'Some new words here.');
  });

  test('a spec cannot name a target outside its targets, or use the old snapshot key', () {
    for (final (name, spec) in [
      ('later', '{must_contain: a, later_correction: [t9], targets: [t1]}'),
      ('reworded', '{must_contain: a, must_contain_at: {t9: b}, targets: [t1]}'),
      ('old', '{must_contain: a, snapshot: later_correction, targets: [t1]}'),
    ]) {
      final file = File('${temp.path}/$name.yaml')..writeAsStringSync('specs:\n  $name: $spec\nexpected_absent: {}\n');
      expect(() => EvidenceSpecs.read(file.path), throwsFormatException, reason: name);
    }
  });

  test('a spec file with an unknown key or a value of the wrong shape names the spec and the key', () {
    const ok = 'must_contain: a, targets: [t1]';
    for (final (name, yaml, words) in [
      (
        'unknown spec key',
        'specs:\n  s: {$ok, later_corrections: [t1]}\nexpected_absent: {}\n',
        ['s', 'later_corrections']
      ),
      (
        'later_correction not a list',
        'specs:\n  s: {$ok, later_correction: t1}\nexpected_absent: {}\n',
        ['s', 'later_correction']
      ),
      (
        'must_contain_at a list',
        'specs:\n  s: {$ok, must_contain_at: [t1]}\nexpected_absent: {}\n',
        ['s', 'must_contain_at']
      ),
      (
        'must_contain_at without text',
        'specs:\n  s: {$ok, must_contain_at: {t1: }}\nexpected_absent: {}\n',
        ['s', 'must_contain_at']
      ),
      ('kinds not a list', 'specs:\n  s: {$ok, kinds: api}\nexpected_absent: {}\n', ['s', 'kinds']),
      ('heading not text', 'specs:\n  s: {$ok, heading: [a]}\nexpected_absent: {}\n', ['s', 'heading']),
      ('no must_contain', 'specs:\n  s: {targets: [t1]}\nexpected_absent: {}\n', ['s', 'must_contain']),
      ('no targets', 'specs:\n  s: {must_contain: a}\nexpected_absent: {}\n', ['s', 'targets']),
      ('spec not a map', 'specs:\n  s: a\nexpected_absent: {}\n', ['s']),
      (
        'unknown top-level key',
        'specs:\n  s: {$ok}\nexpected_absent: {}\nexpected_absence: {}\n',
        ['expected_absence']
      ),
      ('no expected_absent', 'specs:\n  s: {$ok}\n', ['expected_absent']),
      ('expected_absent value not a list', 'specs:\n  s: {$ok}\nexpected_absent: {t1: s}\n', ['expected_absent', 't1']),
    ]) {
      final file = File('${temp.path}/shape.yaml')..writeAsStringSync(yaml);
      expect(
        () => EvidenceSpecs.read(file.path),
        throwsA(
            isA<FormatException>().having((e) => e.message, 'message', allOf([for (final w in words) contains(w)]))),
        reason: name,
      );
    }
  });

  test('extractEvidence fails when a spec matches no chunk or two', () {
    final twice = [...good, _chunk('e', 't2', 'the needle again')];
    expect(
      () => extractEvidence(specs, ['t1', 't2'], docs(twice)),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t2, found): expected one chunk with "the needle", found b#0, e#0',
      ])),
    );
    expect(
      () => extractEvidence(specs, ['t1', 't2'], docs(good.sublist(1))),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t1, found): expected one chunk with "the needle", found none',
      ])),
    );
  });

  test('extractEvidence fails when an expected absent pair matches', () {
    final api = [...good, _chunk('f', 't2', 'Some absent text.', kind: 'api')];
    expect(
      () => extractEvidence(specs, ['t1', 't2'], docs(api)),
      throwsA(isA<ExtractionError>().having((e) => e.errors, 'errors', [
        '(t2, probe): expected no evidence, found f#0',
      ])),
    );
  });

  test('dartString escapes backslash, quote, dollar, and newline', () {
    expect(dartString("a\\b'c\$d\ne"), r"'a\\b\'c\$d\ne'");
  });

  test('renderEvidence writes the header and the Python layout', () {
    final text = renderEvidence(extractEvidence(specs, ['t1', 't2'], docs(good)));
    expect(text, startsWith('$evidenceHeader\nimport '));
    expect(
      text,
      contains("  't2': {\n"
          "    'found': DocEvidence(\n"
          "      specKey: 'found',\n"
          "      quote: 'Also the needle.',\n"
          "      title: 'Title b',\n"
          "      heading: 'Heading',\n"
          "      url: 'https://docs.flutter.dev/b',\n"
          "      pinned: 'https://github.com/x/b',\n"
          "      snapshotId: 't2',\n"
          "      revision: 'rev-t2',\n"
          '      laterCorrection: false,\n'
          '    ),\n'
          '  },\n'
          '};\n'),
    );
    expect(
      text,
      endsWith('const edgeToEdgeNoEvidence = <String, List<String>>{\n'
          "  't1': ['probe'],\n"
          "  't2': ['probe'],\n"
          '};\n'),
    );
  });

  test('the evidence file starts with the generated header', () {
    expect(File(evidenceOutputPath).readAsStringSync(), startsWith('$evidenceHeader\n'));
  });

  test('compareEvidence names a changed field, a missing key, and an absent key', () {
    final evidence = extractEvidence(specs, ['t1', 't2'], docs(good));
    expect(compareEvidence(evidence, evidence.records, evidence.absent), isEmpty);
    final found = evidence.records['t2']!['found']!;
    final changed = DocEvidence(
      specKey: found.specKey,
      quote: 'other',
      title: found.title,
      heading: found.heading,
      url: found.url,
      pinned: found.pinned,
      snapshotId: found.snapshotId,
      revision: found.revision,
      laterCorrection: found.laterCorrection,
    );
    expect(
      compareEvidence(
        evidence,
        {
          't1': {'found': evidence.records['t1']!['found']!},
          't2': {'found': changed},
        },
        {
          't1': ['probe'],
          't2': [],
        },
      ),
      [
        'spec keys of t1 differ\n  file: found\n  docs: found, later',
        '(t2, found): quote differs\n  file: other\n  docs: Also the needle.',
        'absent spec keys of t2 differ\n  file: \n  docs: probe',
      ],
    );
  });

  test('the generator does not import the evidence file it writes', () {
    // If it did, a missing or broken evidence file would stop the generator
    // from compiling, so it could not write the file again.
    final imports = _importClosure(File('tool/extract_evidence.dart'));
    expect(imports, contains(endsWith('tool/src/evidence_generator.dart')));
    expect(imports, contains(endsWith('lib/src/edge_to_edge/spec_keys.dart')));
    expect(imports.where((p) => p.endsWith('edge_to_edge_evidence.g.dart')), isEmpty);
  });
}

final _directive = RegExp(r'''^(?:import|export)\s+'([^']+)'.*;''', multiLine: true);

/// The paths of the package and relative Dart files that [entry] imports or
/// exports, directly or through other such files.
Set<String> _importClosure(File entry) {
  final seen = <String>{};
  final pending = [entry.absolute.path];
  while (pending.isNotEmpty) {
    final path = pending.removeLast();
    if (!seen.add(path)) continue;
    for (final match in _directive.allMatches(File(path).readAsStringSync())) {
      final uri = match.group(1)!;
      if (uri.startsWith('package:flutter_migration_audit/')) {
        pending.add(File('lib/${uri.substring('package:flutter_migration_audit/'.length)}').absolute.path);
      } else if (!uri.contains(':')) {
        pending.add(File(path).parent.uri.resolve(uri).toFilePath());
      }
    }
  }
  return seen;
}
