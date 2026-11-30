/// Rebuilds the API docs that `data/manifest/api_docs.jsonl` lists from the
/// `///` dartdoc comments in flutter/flutter at the release tags it pins. A
/// port of the removed Python `scripts/fetch_api_docs.py` and of the API part
/// of `corpus.load_chunks`.
///
/// Each public top-level declaration (class, enum, mixin, extension) of a
/// listed source file is one Markdown doc, with its documented members as
/// sections. `{@macro name}` is replaced with the `{@template name}` block of
/// the same name, collected from every Dart file under `packages/flutter/lib`
/// at the same tag. A macro without a template stays in the text.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/python_text.dart';

import 'doc_chunks.dart';
import 'partial_clone.dart';

const flutterClonePath = 'data/raw/flutter.git';
const apiDocsManifestPath = 'data/manifest/api_docs.jsonl';

const _flutterRepo = 'https://github.com/flutter/flutter.git';

/// The directory whose Dart files hold the `{@template}` blocks.
const templateRoot = 'packages/flutter/lib';

/// One record of `data/manifest/api_docs.jsonl`.
class ApiDoc {
  ApiDoc(Map<String, Object?> json)
      : docId = json['doc_id']! as String,
        snapshotId = json['snapshot_id']! as String,
        tag = json['tag']! as String,
        sourcePath = json['source_path']! as String,
        path = json['path']! as String,
        url = json['url']! as String,
        kind = json['kind']! as String,
        // `doc.get("title") or doc["path"]`: an empty title falls back too.
        title = (json['title'] as String?)?.isNotEmpty ?? false ? json['title']! as String : json['path']! as String,
        members = json['members']! as int,
        unresolvedMacros = [for (final m in json['unresolved_macros']! as List<Object?>) m! as String],
        sha256 = json['sha256']! as String,
        chars = json['chars']! as int;

  final String docId;
  final String snapshotId;

  /// The flutter/flutter release tag.
  final String tag;

  /// The Dart file in flutter/flutter.
  final String sourcePath;

  /// The path of the doc in the snapshot, `api/<library>/<Name>.md`.
  final String path;
  final String url;
  final String kind;
  final String title;
  final int members;
  final List<String> unresolvedMacros;
  final String sha256;

  /// The number of code points of the text.
  final int chars;
}

/// The API docs of the manifest, by snapshot id, in manifest order. Checks
/// that all docs of a snapshot use one tag.
Map<String, List<ApiDoc>> readApiManifest([String path = apiDocsManifestPath]) {
  final docs = <String, List<ApiDoc>>{};
  for (final line in const LineSplitter().convert(File(path).readAsStringSync())) {
    if (line.trim().isEmpty) continue;
    final json = jsonDecode(line) as Map<String, Object?>;
    if (json['source'] != 'flutter/flutter') {
      throw DocsError('${json['doc_id']}: $path lists a doc whose source is ${json['source']}');
    }
    final doc = ApiDoc(json);
    final same = docs.putIfAbsent(doc.snapshotId, () => []);
    if (same.isNotEmpty && same.first.tag != doc.tag) {
      throw DocsError('${doc.docId}: tag ${doc.tag} differs from tag ${same.first.tag} of ${doc.snapshotId}');
    }
    same.add(doc);
  }
  return docs;
}

// The Python patterns, with Python's `\s` and `\w`.
const _s = pyWhitespace;
const _w = '[$pyWordChars]';

final _topDecl = pyRegExp(
  '^(?:(?:abstract|base|final|sealed|interface|mixin)$_s+)*'
  '(class|enum|mixin|extension(?:$_s+type)?)$_s+($_w+)',
);
final _memberAccessor = pyRegExp('$pyWordStart[gs]et$_s+($_w+)');

// The declared name is the earliest identifier followed by `(` (method,
// constructor) or by `;`, `=`, `,` (field, enum value). Taking the earliest
// match handles `static const X light = X(...)`.
final _memberName = pyRegExp('($_w+)$_s*(?:\\(|[;=,]|\$)');

// Dartdoc directives that carry no prose of their own.
final _directive = RegExp(r'\{@(?:tool|end-tool|youtube|animation|dartpad|template|endtemplate)[^}]*\}');
final _template = pyRegExp(
  '\\{@template$_s+([$pyWordChars.\\-]+)\\}[ \\t]*\\n?(.*?)\\{@endtemplate\\}',
  dotAll: true,
);
final _macro = pyRegExp('\\{@macro$_s+([$pyWordChars.\\-]+)\\}');
const maxMacroDepth = 5;

// Headings inside a doc comment are pushed below the member headings.
final _docHeading = RegExp(r'(?:^|(?<=\n))(#{1,4}) ');
final _genericArgs = RegExp(r'<[^<>]*>');
final _leadingSpace = pyRegExp('^$_s*');
final _trailingSpace = pyRegExp('$_s*\$');
final _spaceRun = pyRegExp('$_s+');

/// Python's `str.lstrip()`.
String _lstrip(String s) => s.substring(_leadingSpace.matchAsPrefix(s)!.end);

/// Python's `str.rstrip()`.
String _rstrip(String s) => s.substring(0, _trailingSpace.firstMatch(s)!.start);

String _removeSpacePrefix(String s) => s.startsWith(' ') ? s.substring(1) : s;

/// The text of each run of consecutive `///` lines (`doc_blocks`).
Iterable<String> docBlocks(String source) sync* {
  final block = <String>[];
  for (final raw in [...pySplitLines(source), '']) {
    final stripped = pyStrip(raw);
    if (stripped.startsWith('///')) {
      block.add(_removeSpacePrefix(stripped.substring(3)));
    } else if (block.isNotEmpty) {
      yield block.join('\n');
      block.clear();
    }
  }
}

/// The `{@template}` blocks of [sources], by name. The first block of a name
/// wins, in the order of [sources].
Map<String, String> collectTemplates(Iterable<String> sources) {
  final templates = <String, String>{};
  for (final source in sources) {
    for (final block in docBlocks(source)) {
      for (final m in _template.allMatches(block)) {
        templates.putIfAbsent(m[1]!, () => pyStrip(m[2]!));
      }
    }
  }
  return templates;
}

/// [text] with each `{@macro}` replaced by its template, to
/// [maxMacroDepth] levels. Adds the names it leaves in place to
/// [unresolved].
String expandMacros(String text, Map<String, String> templates, Set<String> unresolved, [int depth = 0]) =>
    text.replaceAllMapped(_macro, (m) {
      final name = m[1]!;
      final template = templates[name];
      if (template == null || depth >= maxMacroDepth) {
        unresolved.add(name);
        return m[0]!;
      }
      return expandMacros(template, templates, unresolved, depth + 1);
    });

/// The name that the member declaration [decl] declares, or null.
String? memberName(String decl) {
  // Drop type arguments first so `Map<String, dynamic> _toMap()` does not
  // match `String,` as a field name.
  String? prev;
  while (prev != decl) {
    prev = decl;
    decl = decl.replaceAll(_genericArgs, '');
  }
  final m = _memberAccessor.firstMatch(decl) ?? _memberName.firstMatch(decl);
  return m?[1];
}

/// The doc text of the `///` [lines] (`clean`).
String cleanDoc(List<String> lines, Map<String, String> templates, Set<String> unresolved) {
  var text = lines.map((line) => _removeSpacePrefix(line.substring(3))).join('\n');
  text = expandMacros(text, templates, unresolved);
  text = text.replaceAllMapped(_docHeading, (m) => '##${m[1]} ');
  return pyStrip(text.replaceAll(_directive, ''));
}

/// A public top-level declaration and its documented members.
class ApiDecl {
  ApiDecl(this.name, this.kind);

  final String name;

  /// `class`, `enum`, `mixin`, or `extension`.
  final String kind;
  String doc = '';
  final members = <(String, String)>[];
  final unresolved = <String>{};
}

/// The public declarations of [source] that have a doc or a documented
/// member (`parse`).
List<ApiDecl> parseDecls(String source, Map<String, String> templates) {
  final decls = <ApiDecl>[];
  ApiDecl? current;
  var pending = <String>[];
  for (final raw in pySplitLines(source)) {
    final stripped = pyStrip(raw);
    if (stripped.startsWith('///')) {
      pending.add(stripped);
      continue;
    }
    if (stripped.isEmpty) {
      pending = []; // a doc block must sit directly above its declaration
      continue;
    }
    if (stripped.startsWith('@') || stripped.startsWith('//')) {
      continue; // annotations and plain comments between doc and declaration
    }
    final indent = raw.length - _lstrip(raw).length;
    if (indent == 0) {
      final m = _topDecl.matchAsPrefix(stripped);
      if (m != null && !m[2]!.startsWith('_')) {
        final decl = ApiDecl(m[2]!, m[1]!.split(_spaceRun).first);
        decl.doc = cleanDoc(pending, templates, decl.unresolved);
        decls.add(decl);
        current = decl;
      } else if (m != null ||
          stripped.startsWith('typedef') ||
          stripped.startsWith('const') ||
          stripped.startsWith('final') ||
          stripped.contains('(')) {
        current = null;
      }
      pending = [];
      continue;
    }
    if (current != null && pending.isNotEmpty && indent == 2) {
      final name = memberName(stripped);
      if (name != null && !name.startsWith('_')) {
        current.members.add((name, cleanDoc(pending, templates, current.unresolved)));
      }
    }
    pending = [];
  }
  return [
    for (final d in decls)
      if (d.doc.isNotEmpty || d.members.isNotEmpty) d,
  ];
}

/// The library of a source file: its parent directory, such as `services`.
String libraryOf(String sourcePath) {
  final parts = sourcePath.split('/');
  return parts[parts.length - 2];
}

/// The Markdown doc of [decl] (`render` in `fetch_api_docs.py`).
String renderApiDoc(ApiDecl decl, String library, String tag, String sourcePath) {
  final out = [
    '# ${decl.name} (${decl.kind}, $library library)',
    '',
    'Source: flutter/flutter@$tag $sourcePath',
    '',
    decl.doc,
    '',
    for (final (name, doc) in decl.members) ...['## ${decl.name}.$name', '', doc, ''],
  ];
  return '${_rstrip(out.join('\n'))}\n';
}

/// A rebuilt API doc.
class ApiSource {
  ApiSource(this.doc, this.commit, this.text);

  final ApiDoc doc;

  /// The commit of the release tag.
  final String commit;
  final String text;

  /// The source file at the commit of the release tag on GitHub. A tag can
  /// move; a commit cannot.
  String get pinned => 'https://github.com/flutter/flutter/blob/$commit/${doc.sourcePath}';

  /// The sections of the doc (`load_chunks` in `corpus.py`).
  List<Chunk> chunks() {
    final sections = splitSections(text);
    return [
      for (var i = 0; i < sections.length; i++)
        Chunk(
          chunkId: '${doc.docId}#$i',
          docId: doc.docId,
          snapshotId: doc.snapshotId,
          kind: doc.kind,
          title: doc.title,
          heading: sections[i].$1,
          text: sections[i].$2,
          url: doc.url,
          revision: doc.tag,
        ),
    ];
  }
}

/// Rebuilds the API docs of one snapshot from the Dart files of its tag:
/// [files] maps every Dart file under [templateRoot] to its text, in the
/// order of `git ls-tree -r`. Throws [DocsError] unless the rebuilt docs are
/// exactly the [docs] of the manifest, in order, with the same text.
List<ApiSource> rebuildApiDocs(List<ApiDoc> docs, String commit, Map<String, String> files) {
  if (docs.isEmpty) return [];
  final tag = docs.first.tag;
  final snapshot = docs.first.snapshotId;
  final templates = collectTemplates(files.values);
  final built = <(String, ApiDecl, String)>[]; // (source path, declaration, text)
  for (final sourcePath in {for (final d in docs) d.sourcePath}) {
    final source = files[sourcePath];
    if (source == null) throw DocsError('$sourcePath is not a Dart file under $templateRoot at $tag');
    final library = libraryOf(sourcePath);
    for (final decl in parseDecls(source, templates)) {
      built.add((sourcePath, decl, renderApiDoc(decl, library, tag, sourcePath)));
    }
  }
  if (built.length != docs.length) {
    throw DocsError('$snapshot: $templateRoot at $tag gives ${built.length} API docs; '
        '$apiDocsManifestPath lists ${docs.length}');
  }
  final sources = <ApiSource>[];
  for (var i = 0; i < docs.length; i++) {
    final doc = docs[i];
    final (sourcePath, decl, text) = built[i];
    final library = libraryOf(sourcePath);
    final unresolved = decl.unresolved.toList()..sort(pyCompare);
    final want = {
      'doc_id': doc.docId,
      'source_path': doc.sourcePath,
      'path': doc.path,
      'url': doc.url,
      'kind': doc.kind,
      'title': doc.title,
      'members': '${doc.members}',
      'unresolved_macros': doc.unresolvedMacros.join(', '),
      'chars': '${doc.chars}',
      'sha256': doc.sha256,
    };
    final got = {
      'doc_id': '$snapshot:api/$library/${decl.name}.md',
      'source_path': sourcePath,
      'path': 'api/$library/${decl.name}.md',
      'url': 'https://api.flutter.dev/flutter/$library/${decl.name}.html',
      'kind': 'api',
      'title': '${decl.name} ${decl.kind}',
      'members': '${decl.members.length}',
      'unresolved_macros': unresolved.join(', '),
      'chars': '${pyLength(text)}',
      'sha256': '${sha256.convert(utf8.encode(text))}',
    };
    for (final MapEntry(key: field, value: value) in want.entries) {
      if (got[field] != value) {
        throw DocsError('${doc.docId}: the rebuilt doc at $tag has $field ${got[field]}; '
            '$apiDocsManifestPath records $value');
      }
    }
    sources.add(ApiSource(doc, commit, text));
  }
  return sources;
}

/// A bare partial clone of flutter/flutter that holds the release tags at
/// depth 1. [PartialClone] says how git is called.
class FlutterClone extends PartialClone {
  FlutterClone._(super.path);

  /// The clone at [path], or null if nothing is there. Throws [DocsError] if
  /// [path] exists but is not a bare repository.
  static FlutterClone? open([String path = flutterClonePath]) =>
      PartialClone.exists(path, 'flutter/flutter') ? FlutterClone._(path) : null;

  /// The clone at [path]. If there is none, makes an empty bare repository
  /// there whose remote is a blob-less partial clone source, as
  /// `fetch_api_docs.py` did. [read] fetches the tags and blobs that are not
  /// local.
  static Future<FlutterClone> ensure([String path = flutterClonePath]) async {
    final existing = open(path);
    if (existing != null) return existing;
    Directory(path).parent.createSync(recursive: true);
    await runOrThrow('git', [...PartialClone.noCommitGraph, 'init', '-q', '--bare', path]);
    final clone = FlutterClone._(path);
    await clone.git(['remote', 'add', 'origin', _flutterRepo]);
    await clone.git(['config', 'remote.origin.promisor', 'true']);
    await clone.git(['config', 'remote.origin.partialclonefilter', 'blob:none']);
    return clone;
  }

  /// The commit of [tag]. Fetches the tag at depth 1 without blobs if the
  /// clone does not have it.
  Future<String> tagCommit(String tag) async {
    final check = await Process.run(
      'git',
      PartialClone.args(path, ['rev-parse', '-q', '--verify', 'refs/tags/$tag']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    if (check.exitCode != 0) {
      await git(['fetch', '-q', '--depth', '1', '--filter=blob:none', 'origin', 'refs/tags/$tag:refs/tags/$tag']);
    }
    return utf8.decode(await git(['rev-parse', 'refs/tags/$tag^{commit}'])).trim();
  }

  /// Every Dart file under [templateRoot] at [commit], as path to text, in
  /// the order of `git ls-tree -r`. Python read them through
  /// `subprocess.run(text=True)`: strict UTF-8 and universal newlines.
  Future<Map<String, String>> dartFiles(String commit) async {
    final files = {
      for (final MapEntry(key: p, value: id) in (await blobsUnder(commit, [templateRoot])).entries)
        if (p.endsWith('.dart')) p: id,
    };
    final blobs = await readBlobs(files.values.toList());
    return {
      for (final MapEntry(key: p, value: id) in files.entries) p: _decode(p, commit, blobs[id]!),
    };
  }

  String _decode(String file, String commit, List<int> bytes) {
    try {
      return universalNewlines(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw DocsError('$file at $commit is not UTF-8: ${e.message}');
    }
  }

  /// The rebuilt API docs of [docs], all of one snapshot.
  Future<List<ApiSource>> read(List<ApiDoc> docs) async {
    if (docs.isEmpty) return [];
    final commit = await tagCommit(docs.first.tag);
    return rebuildApiDocs(docs, commit, await dartFiles(commit));
  }
}
