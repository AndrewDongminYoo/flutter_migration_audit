// The expected values are the output of `split_sections`, `quote_for` and
// `normalize` of the Python tool at the git tag python-rag-final for the same
// inputs.
import 'package:test/test.dart' hide matches;
import 'package:yaml/yaml.dart';

import '../../tool/src/doc_chunks.dart';
import '../../tool/src/evidence_specs.dart';

const _doc = '---\ntitle: A page\n---\n'
    'Intro text.\n\n'
    '# Top\n\nBody one.\n\n'
    '## Second  \n\n```sh\n# not a heading? it is\necho hi\n```\n\n'
    '#### Deep heading stays in the section\n\n'
    '### \n\n'
    '### Empty-looking\n\n   \n'
    '##NoSpace stays text\n';

const _listText = '## Heading\n\n'
    'First paragraph with a [ref link][ref] and an [inline link](https://x.y/z).\n'
    'It wraps   onto a second line.\n'
    '\n  \n'
    '* first item about cats\n'
    '* second item about [dogs][]\n'
    '  continued\n'
    '- third item\n\n'
    '1. numbered one about birds\n'
    '2. numbered two\n\n'
    'Line with separator and FISH.\n';

Chunk _chunk(String text, {String heading = 'Heading', String kind = 'guide', String snapshot = 's'}) => Chunk(
      chunkId: 'c#0',
      docId: 'c',
      snapshotId: snapshot,
      kind: kind,
      title: 'T',
      heading: heading,
      text: text,
      url: 'u',
      revision: 'r',
    );

EvidenceSpec _spec(String yaml) => EvidenceSpec('k', loadYaml(yaml) as YamlMap);

void main() {
  group('splitSections', () {
    test('drops the front matter and counts a # line in a code fence as a heading', () {
      expect(splitSections(_doc), [
        ('', 'Intro text.\n\n'),
        ('Top', '# Top\n\nBody one.\n\n'),
        ('Second', '## Second  \n\n```sh\n'),
        (
          'not a heading? it is',
          '# not a heading? it is\necho hi\n```\n\n#### Deep heading stays in the section\n\n### \n\n',
        ),
        ('Empty-looking', '### Empty-looking\n\n   \n##NoSpace stays text\n'),
      ]);
    });

    test('gives one untitled section without headings', () {
      expect(splitSections('Just text\nwith lines\n'), [('', 'Just text\nwith lines\n')]);
    });

    test('drops the empty text between the front matter and the first heading', () {
      expect(splitSections('---\ntitle: x\n---\n## H\nbody\n'), [('H', '## H\nbody\n')]);
    });

    test('breaks lines only at \\n', () {
      expect(splitSections('a ## not a heading\n'), [('', 'a ## not a heading\n')]);
    });
  });

  test('normalize collapses Python whitespace', () {
    expect(normalize('  a\t b c\n　 '), 'a b c');
  });

  group('quoteFor', () {
    final chunk = _chunk(_listText);
    const expected = {
      'second line': 'First paragraph with a ref link and an inline link. It wraps onto a second line.',
      'Inline Link': 'First paragraph with a ref link and an inline link. It wraps onto a second line.',
      'cats': 'first item about cats',
      'dogs continued': 'dogs continued',
      'about dogs': 'about dogs',
      'third': 'third item',
      'birds': '1. numbered one about birds 2. numbered two',
      'numbered two': '1. numbered one about birds 2. numbered two',
      'fish': 'Line with separator and FISH.',
      'absent   text': 'absent text',
    };
    for (final MapEntry(key: needle, value: quote) in expected.entries) {
      test('quotes "$needle" as Python does', () {
        expect(quoteFor(chunk, needle), quote);
      });
    }
  });

  group('accept and matches', () {
    test('compare collapsed text without regard to case', () {
      final spec = _spec("{must_contain: 'IT WRAPS onto', targets: [s]}");
      expect(accept(_chunk(_listText), spec, 's'), isTrue);
    });

    test('require the heading when the spec sets one', () {
      final spec = _spec("{must_contain: 'cats', heading: 'Other', targets: [s]}");
      expect(accept(_chunk(_listText), spec, 's'), isFalse);
      expect(accept(_chunk(_listText, heading: 'Other'), spec, 's'), isTrue);
    });

    test('keep only chunks of the required snapshot and kinds', () {
      final target = _spec("{must_contain: 'cats', kinds: [guide], targets: [s]}");
      final later = _spec("{must_contain: 'cats', later_correction: [s], targets: [s]}");
      final chunks = [
        _chunk(_listText),
        _chunk(_listText, kind: 'api'),
        _chunk(_listText, snapshot: 'other'),
        _chunk(_listText, snapshot: latestSnapshot, kind: 'api'),
      ];
      expect(matches(chunks, target, 's'), [chunks[0]]);
      expect(matches(chunks, later, 's'), [chunks[3]]);
    });
  });
}
