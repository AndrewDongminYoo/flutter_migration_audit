// The expected values are the output of `collect_templates`, `parse`,
// `render` and `member_name` of scripts/fetch_api_docs.py at the git tag
// python-rag-final for the same inputs.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../../tool/src/api_docs.dart';
import '../../tool/src/partial_clone.dart';

const _source = '''
/// {@template demo.greeting}
/// Hello from a template.
/// {@endtemplate}
/// Docs of Widget.
///
/// # Usage
///
/// {@macro demo.greeting}
/// {@macro missing.name}
@immutable
class Widget<T> extends Base {
  /// The constructor.
  const Widget();

  /// The value.
  final Map<String, int> value;

  /// A getter.
  int get size => 1;

  /// Private.
  void _hidden() {}

  // A plain comment.
  void undocumented() {}

  /// Deeper indent is not a member.
    void deeper() {}

  /// Kept across an annotation.
  @override
  String toString() => '';
}

/// Not attached

class Lonely {}

/// An enum.
enum Mode {
  /// First mode.
  first,

  /// Second, with a directive. {@tool snippet} code {@end-tool}
  second,
}

/// Private type.
class _Private {}

typedef Callback = void Function();
  /// Member of nothing.
  void x();

/// An extension type.
extension type Meters(int value) {}

/// Loops: {@macro loop}
abstract base mixin class Looping {}
/// {@template loop}
/// again {@macro loop}
/// {@endtemplate}
''';

const _sourcePath = 'packages/flutter/lib/src/widgets/x.dart';

const _rendered = {
  'Widget': '# Widget (class, widgets library)\n\n'
      'Source: flutter/flutter@3.0.0 packages/flutter/lib/src/widgets/x.dart\n\n'
      'Hello from a template.\n\nDocs of Widget.\n\n### Usage\n\n'
      'Hello from a template.\n{@macro missing.name}\n\n'
      '## Widget.Widget\n\nThe constructor.\n\n'
      '## Widget.value\n\nThe value.\n\n'
      '## Widget.size\n\nA getter.\n\n'
      '## Widget.toString\n\nKept across an annotation.\n',
  'Mode': '# Mode (enum, widgets library)\n\n'
      'Source: flutter/flutter@3.0.0 packages/flutter/lib/src/widgets/x.dart\n\n'
      'An enum.\n\n## Mode.first\n\nFirst mode.\n\n'
      '## Mode.second\n\nSecond, with a directive.  code\n',
  'Meters': '# Meters (extension, widgets library)\n\n'
      'Source: flutter/flutter@3.0.0 packages/flutter/lib/src/widgets/x.dart\n\n'
      'An extension type.\n',
  'Looping': '# Looping (class, widgets library)\n\n'
      'Source: flutter/flutter@3.0.0 packages/flutter/lib/src/widgets/x.dart\n\n'
      'Loops: again again again again again {@macro loop}\n',
};

ApiDoc _record(String name, String kind, int members, List<String> unresolved, String text, {String docKind = 'api'}) =>
    ApiDoc({
      'doc_id': 's:api/widgets/$name.md',
      'snapshot_id': 's',
      'tag': '3.0.0',
      'source_path': _sourcePath,
      'path': 'api/widgets/$name.md',
      'url': 'https://api.flutter.dev/flutter/widgets/$name.html',
      'kind': docKind,
      'title': '$name $kind',
      'members': members,
      'unresolved_macros': unresolved,
      'sha256': '${sha256.convert(utf8.encode(text))}',
      'chars': text.runes.length,
    });

List<ApiDoc> _manifest() => [
      _record('Widget', 'class', 4, ['missing.name'], _rendered['Widget']!),
      _record('Mode', 'enum', 2, [], _rendered['Mode']!),
      _record('Meters', 'extension', 0, [], _rendered['Meters']!),
      _record('Looping', 'class', 0, ['loop'], _rendered['Looping']!),
    ];

void main() {
  test('collectTemplates keeps the first template of a name', () {
    expect(collectTemplates([_source]), {'demo.greeting': 'Hello from a template.', 'loop': 'again {@macro loop}'});
    expect(
      collectTemplates(
          ['/// {@template a}\n/// one\n/// {@endtemplate}', '/// {@template a}\n/// two\n/// {@endtemplate}']),
      {'a': 'one'},
    );
  });

  test('parseDecls and renderApiDoc give the Python docs', () {
    final decls = parseDecls(_source, collectTemplates([_source]));
    expect([for (final d in decls) d.name], _rendered.keys);
    for (final d in decls) {
      expect(renderApiDoc(d, 'widgets', '3.0.0', _sourcePath), _rendered[d.name], reason: d.name);
    }
    expect(decls.first.unresolved, {'missing.name'});
    expect(decls.last.unresolved, {'loop'});
  });

  test('memberName skips type arguments and prefers accessors', () {
    expect(memberName('Map<String, dynamic> _toMap()'), '_toMap');
    expect(memberName('static const X light = X(1);'), 'light');
    expect(memberName('int get size => 1;'), 'size');
    expect(memberName('set value(int v) {}'), 'value');
    expect(memberName('first,'), 'first');
    expect(memberName('List<Map<String, int>> items;'), 'items');
  });

  test('libraryOf is the parent directory', () {
    expect(libraryOf('packages/flutter/lib/src/services/system_chrome.dart'), 'services');
  });

  group('rebuildApiDocs', () {
    const commit = '0123456789012345678901234567890123456789';
    final files = {_sourcePath: _source};

    test('rebuilds the docs of the manifest, with the pinned URL and chunks', () {
      final sources = rebuildApiDocs(_manifest(), commit, files);
      expect([for (final s in sources) s.text], _rendered.values);
      expect(sources.first.pinned, 'https://github.com/flutter/flutter/blob/$commit/$_sourcePath');
      final chunks = sources.first.chunks();
      expect([
        for (final c in chunks) c.heading
      ], [
        'Widget (class, widgets library)',
        'Usage',
        'Widget.Widget',
        'Widget.value',
        'Widget.size',
        'Widget.toString',
      ]);
      expect(chunks.first.chunkId, 's:api/widgets/Widget.md#0');
      expect(chunks.first.revision, '3.0.0');
      expect(chunks.first.kind, 'api');
      expect(chunks.first.title, 'Widget class');
    });

    test('fails when the text differs from the manifest', () {
      final docs = _manifest();
      docs[1] = _record('Mode', 'enum', 2, [], '${_rendered['Mode']!}x');
      expect(
        () => rebuildApiDocs(docs, commit, files),
        throwsA(isA<DocsError>().having((e) => e.message, 'message', contains('s:api/widgets/Mode.md'))),
      );
    });

    test('fails when the manifest records another kind', () {
      final docs = _manifest();
      docs[1] = _record('Mode', 'enum', 2, [], _rendered['Mode']!, docKind: 'website');
      expect(
        () => rebuildApiDocs(docs, commit, files),
        throwsA(isA<DocsError>().having((e) => e.message, 'message', contains('has kind api'))),
      );
    });

    test('fails when the manifest lists another number of docs', () {
      expect(() => rebuildApiDocs(_manifest().sublist(1), commit, files), throwsA(isA<DocsError>()));
    });

    test('fails when a source file is missing', () {
      expect(() => rebuildApiDocs(_manifest(), commit, {}), throwsA(isA<DocsError>()));
    });
  });

  group('FlutterClone', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('flutter_clone_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('open returns null when nothing is at the path and rejects a plain directory', () {
      expect(FlutterClone.open('${temp.path}/missing.git'), isNull);
      Directory('${temp.path}/plain').createSync();
      expect(() => FlutterClone.open('${temp.path}/plain'), throwsA(isA<DocsError>()));
    });

    test('ensure does not write the config of a clone that is already there', () async {
      final path = '${temp.path}/clone.git';
      final init = Process.runSync('git', ['init', '-q', '--bare', path]);
      expect(init.exitCode, 0, reason: '${init.stderr}');
      final config = File('$path/config');
      final before = config.readAsStringSync();
      // A read-only config makes any `git config` write fail.
      expect(Process.runSync('chmod', ['a-w', config.path, path]).exitCode, 0);
      addTearDown(() => Process.runSync('chmod', ['u+w', config.path, path]));
      expect((await FlutterClone.ensure(path)).path, path);
      expect(config.readAsStringSync(), before);
    });
  });
}
