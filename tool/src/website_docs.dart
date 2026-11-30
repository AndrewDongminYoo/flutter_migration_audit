/// Reads the flutter/website docs that `data/manifest/docs.jsonl` lists, at
/// the commits it pins, from a bare partial clone of flutter/website. A port
/// of the website part of the removed Python `scripts/fetch_snapshots.py` and
/// `corpus.load_chunks`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_migration_audit/src/edge_to_edge/python_text.dart';

import 'doc_chunks.dart';

const websiteClonePath = 'data/raw/website.git';
const docsManifestPath = 'data/manifest/docs.jsonl';
const snapshotsManifestPath = 'data/manifest/snapshots.json';

const _websiteRepo = 'https://github.com/flutter/website.git';

/// The content roots of the website. The content moved to `sites/docs/` in
/// 2026; a doc is under exactly one of them at its commit.
const contentRoots = ['sites/docs/src/content/', 'src/content/'];

class WebsiteDocsError implements Exception {
  WebsiteDocsError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One record of `data/manifest/docs.jsonl`.
class WebsiteDoc {
  WebsiteDoc(Map<String, Object?> json)
      : docId = json['doc_id']! as String,
        snapshotId = json['snapshot_id']! as String,
        commit = json['commit']! as String,
        path = json['path']! as String,
        url = json['url']! as String,
        kind = json['kind']! as String,
        // `doc.get("title") or doc["path"]`: an empty title falls back too.
        title = (json['title'] as String?)?.isNotEmpty ?? false ? json['title']! as String : json['path']! as String,
        chars = json['chars']! as int;

  final String docId;
  final String snapshotId;
  final String commit;

  /// The path under the content root.
  final String path;
  final String url;
  final String kind;
  final String title;

  /// The number of code points of the text.
  final int chars;
}

/// The website docs of the manifest, by snapshot id. Checks that every doc
/// uses the commit that `snapshots.json` pins for its snapshot.
Map<String, List<WebsiteDoc>> readWebsiteManifest({
  String docsPath = docsManifestPath,
  String snapshotsPath = snapshotsManifestPath,
}) {
  final commits = {
    for (final s in (jsonDecode(File(snapshotsPath).readAsStringSync()) as List<Object?>).cast<Map<String, Object?>>())
      s['snapshot_id']! as String: s['commit']! as String,
  };
  final docs = <String, List<WebsiteDoc>>{};
  for (final line in const LineSplitter().convert(File(docsPath).readAsStringSync())) {
    if (line.trim().isEmpty) continue;
    final json = jsonDecode(line) as Map<String, Object?>;
    if (json['source'] != 'flutter/website') continue;
    final doc = WebsiteDoc(json);
    if (commits[doc.snapshotId] != doc.commit) {
      throw WebsiteDocsError(
        '${doc.docId}: commit ${doc.commit} is not the commit of ${doc.snapshotId} in $snapshotsPath',
      );
    }
    docs.putIfAbsent(doc.snapshotId, () => []).add(doc);
  }
  return docs;
}

/// A doc's text and its path in the repository.
class WebsiteSource {
  WebsiteSource(this.doc, this.repoPath, this.text);

  final WebsiteDoc doc;
  final String repoPath;
  final String text;

  /// The file at the pinned commit on GitHub.
  String get pinned => 'https://github.com/flutter/website/blob/${doc.commit}/$repoPath';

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
          revision: doc.commit,
        ),
    ];
  }
}

/// A bare partial clone of flutter/website.
///
/// Every git call names the clone with `--git-dir`, not `-C`, so git never
/// falls back to a repository that contains [path].
///
/// Fetching blobs by id into a partial clone can leave the commit-graph
/// pointing at objects that are not local, which then fails later reads. So
/// every git call turns the commit-graph off with `-c`, which applies to that
/// call and the git processes it starts. The clone's config is never written,
/// so a read-only or shared clone works and keeps its settings.
class WebsiteClone {
  WebsiteClone._(this.path);

  final String path;

  static const _noCommitGraph = [
    '-c',
    'core.commitGraph=false',
    '-c',
    'fetch.writeCommitGraph=false',
    '-c',
    'gc.writeCommitGraph=false',
  ];

  /// The arguments for a git call on the clone at [path].
  static List<String> _args(String path, List<String> args) => [..._noCommitGraph, '--git-dir=$path', ...args];

  /// The clone at [path], or null if nothing is there. Throws
  /// [WebsiteDocsError] if [path] exists but is not a bare repository.
  static WebsiteClone? open([String path = websiteClonePath]) {
    if (!Directory(path).existsSync()) return null;
    final result = Process.runSync('git', _args(path, ['rev-parse', '--is-bare-repository']));
    if (result.exitCode != 0 || (result.stdout as String).trim() != 'true') {
      throw WebsiteDocsError('$path is not a bare git repository. Give the path of a bare clone of flutter/website, '
          'or a path that does not exist to make one there.');
    }
    return WebsiteClone._(path);
  }

  /// The clone at [path]. If there is none, makes a bare partial clone there
  /// without blobs, as `fetch_snapshots.py` did. [read] fetches the commits
  /// and blobs that are not local, so an existing clone that misses some is
  /// repaired, not rejected.
  static Future<WebsiteClone> ensure([String path = websiteClonePath]) async {
    if (open(path) == null) {
      Directory(path).parent.createSync(recursive: true);
      await _run('git', [..._noCommitGraph, 'clone', '-q', '--bare', '--filter=blob:none', _websiteRepo, path]);
    }
    return WebsiteClone._(path);
  }

  /// The text of every doc in [docs], all of one commit.
  Future<List<WebsiteSource>> read(List<WebsiteDoc> docs) async {
    if (docs.isEmpty) return [];
    final commit = docs.first.commit;
    await _ensureCommit(commit);
    final files = <String, String>{}; // repository path -> blob id
    final tree = await _git(['ls-tree', '-r', '-z', commit, '--', ...contentRoots]);
    for (final entry in utf8.decode(tree).split('\x00')) {
      // <mode> <type> <id>\t<path>
      final tab = entry.indexOf('\t');
      if (tab < 0) continue;
      final meta = entry.substring(0, tab).split(' ');
      if (meta.length == 3 && meta[1] == 'blob') files[entry.substring(tab + 1)] = meta[2];
    }
    final located = <(WebsiteDoc, String, String)>[];
    for (final doc in docs) {
      if (doc.commit != commit) throw ArgumentError('${doc.docId} is not at $commit');
      final found = [
        for (final root in contentRoots)
          if (files.containsKey('$root${doc.path}')) '$root${doc.path}',
      ];
      if (found.length != 1) {
        throw WebsiteDocsError('${doc.path} at $commit: found ${found.isEmpty ? 'no file' : found.join(', ')}');
      }
      located.add((doc, found.single, files[found.single]!));
    }
    final ids = [for (final (_, _, id) in located) id];
    await _prefetch(await _missing(ids));
    final blobs = await _catBlobs(ids);
    return [
      for (final (doc, repoPath, id) in located) _source(doc, repoPath, blobs[id]!),
    ];
  }

  WebsiteSource _source(WebsiteDoc doc, String repoPath, List<int> bytes) {
    // Python read the text through `subprocess.run(text=True)` and
    // `Path.read_text()`: strict UTF-8 and universal newlines.
    final String text;
    try {
      text = universalNewlines(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw WebsiteDocsError('$repoPath at ${doc.commit} is not UTF-8: ${e.message}');
    }
    if (pyLength(text) != doc.chars) {
      throw WebsiteDocsError(
        '$repoPath at ${doc.commit} has ${pyLength(text)} characters; $docsManifestPath records ${doc.chars}',
      );
    }
    return WebsiteSource(doc, repoPath, text);
  }

  /// Fetches [commit] and its trees if the clone does not have them, for
  /// example when the clone is older than the commit.
  Future<void> _ensureCommit(String commit) async {
    final check = await Process.run(
      'git',
      _args(path, ['cat-file', '-e', '$commit^{tree}']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    if (check.exitCode == 0) return;
    try {
      await _git(['fetch', '-q', 'origin', '--no-tags', '--no-write-fetch-head', commit]);
    } on WebsiteDocsError catch (e) {
      throw WebsiteDocsError('$e\nCommit $commit is not in $path and could not be fetched. '
          'Remove the clone to make a new one.');
    }
  }

  /// The ids in [ids] whose blob is not local.
  Future<List<String>> _missing(List<String> ids) async {
    final unique = ids.toSet().toList();
    final process = await Process.start(
      'git',
      _args(path, ['cat-file', '--batch-check']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(unique.map((id) => '$id\n').join());
    await process.stdin.close();
    final lines = const LineSplitter().convert(await out);
    if (await process.exitCode != 0 || lines.length != unique.length) {
      throw WebsiteDocsError('git cat-file --batch-check in $path failed: ${await err}');
    }
    // A local object prints `<id> <type> <size>`, a missing one `<id> missing`.
    return [
      for (var i = 0; i < unique.length; i++)
        if (lines[i] == '${unique[i]} missing') unique[i],
    ];
  }

  /// Fetches blobs in batches. Lazy per-file fetches in a partial clone are
  /// slow and fail intermittently.
  Future<void> _prefetch(List<String> ids) async {
    for (var i = 0; i < ids.length; i += 200) {
      await _git([
        '-c',
        'fetch.negotiationAlgorithm=noop',
        'fetch',
        '-q',
        'origin',
        '--no-tags',
        '--no-write-fetch-head',
        ...ids.sublist(i, i + 200 > ids.length ? ids.length : i + 200),
      ]);
    }
  }

  /// The content of each blob, read in one `git cat-file --batch`. A blob
  /// that is not local is an error; it is not fetched.
  Future<Map<String, List<int>>> _catBlobs(List<String> ids) async {
    final unique = ids.toSet().toList();
    final process = await Process.start(
      'git',
      _args(path, ['cat-file', '--batch']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    final out = BytesBuilder(copy: false);
    final err = BytesBuilder(copy: false);
    final done = Future.wait([
      process.stdout.forEach(out.add),
      process.stderr.forEach(err.add),
    ]);
    process.stdin.write(unique.map((id) => '$id\n').join());
    await process.stdin.close();
    await done;
    final code = await process.exitCode;
    if (code != 0) {
      throw WebsiteDocsError(
          'git cat-file --batch in $path failed: ${utf8.decode(err.takeBytes(), allowMalformed: true)}');
    }
    final bytes = out.takeBytes();
    final blobs = <String, List<int>>{};
    var pos = 0;
    for (final id in unique) {
      final end = bytes.indexOf(0x0a, pos);
      final header = utf8.decode(bytes.sublist(pos, end)).split(' ');
      if (header.length != 3 || header[0] != id || header[1] != 'blob') {
        throw WebsiteDocsError(
          'Blob $id is not in $path (${header.join(' ')}). Fetch it into the clone, or remove the clone to make a new one.',
        );
      }
      final size = int.parse(header[2]);
      blobs[id] = bytes.sublist(end + 1, end + 1 + size);
      pos = end + 1 + size + 1;
    }
    return blobs;
  }

  Future<List<int>> _git(List<String> args) async {
    final result = await Process.run(
      'git',
      _args(path, args),
      stdoutEncoding: null,
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    if (result.exitCode != 0) {
      throw WebsiteDocsError('git ${args.join(' ')} in $path failed: ${result.stderr}');
    }
    return result.stdout as List<int>;
  }
}

Future<void> _run(String executable, List<String> args) async {
  final result = await Process.run(executable, args);
  if (result.exitCode != 0) {
    throw WebsiteDocsError('$executable ${args.join(' ')} failed: ${result.stderr}');
  }
}
