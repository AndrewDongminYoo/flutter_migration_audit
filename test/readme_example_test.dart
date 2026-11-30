import 'dart:io';

import 'package:test/test.dart';

/// The README example is the real output of
/// `flutter_migration_audit edge-to-edge --from 3.24.5 --to 3.27.1 --input samples/player_default`.
/// cli_test.dart checks that golden against the CLI, so this test checks the
/// README blocks against the golden.
const golden = 'test/goldens/edge_to_edge_player_default_3.24.5-3.27.1.txt';

/// The text inside the `text` code block between the fma-example markers of
/// [readme].
String exampleBlock(String readme) {
  const start = '<!-- fma-example:start -->\n\n```text\n';
  const end = '```\n\n<!-- fma-example:end -->';
  final text = File(readme).readAsStringSync();
  final from = text.indexOf(start);
  expect(from, isNot(-1), reason: '$readme has no start marker followed by a text block');
  expect(text.indexOf(start, from + 1), -1, reason: '$readme has more than one start marker');
  final to = text.indexOf(end, from);
  expect(to, isNot(-1), reason: '$readme has no end marker after the text block');
  return text.substring(from + start.length, to);
}

void main() {
  test('the README example is the golden output', () {
    expect(exampleBlock('README.md'), File(golden).readAsStringSync());
  });

  test('README.md and README.ko.md hold the same example', () {
    expect(exampleBlock('README.ko.md'), exampleBlock('README.md'));
  });
}
