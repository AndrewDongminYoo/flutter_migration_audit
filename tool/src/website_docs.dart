/// Reads the flutter/website docs that `data/manifest/docs.jsonl` lists, at
/// the commits it pins, from a bare partial clone of flutter/website. A port
/// of the website part of the removed Python `scripts/fetch_snapshots.py` and
/// `corpus.load_chunks`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_migration_audit/src/edge_to_edge/python_text.dart';

import 'doc_chunks.dart';
import 'partial_clone.dart';

const websiteClonePath = 'data/raw/website.git';
const docsManifestPath = 'data/manifest/docs.jsonl';
const snapshotsManifestPath = 'data/manifest/snapshots.json';

const _websiteRepo = 'https://github.com/flutter/website.git';

/// The content roots of the website. The content moved to `sites/docs/` in
/// 2026; a doc is under exactly one of them at its commit.
const contentRoots = ['sites/docs/src/content/', 'src/content/'];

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
      throw DocsError(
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

/// A bare partial clone of flutter/website. [PartialClone] says how git is
/// called.
class WebsiteClone extends PartialClone {
  WebsiteClone._(super.path);

  /// The clone at [path], or null if nothing is there. Throws [DocsError] if
  /// [path] exists but is not a bare repository.
  static WebsiteClone? open([String path = websiteClonePath]) =>
      PartialClone.exists(path, 'flutter/website') ? WebsiteClone._(path) : null;

  /// The clone at [path]. If there is none, makes a bare partial clone there
  /// without blobs, as `fetch_snapshots.py` did. [read] fetches the commits
  /// and blobs that are not local, so an existing clone that misses some is
  /// repaired, not rejected.
  static Future<WebsiteClone> ensure([String path = websiteClonePath]) async {
    if (open(path) == null) {
      Directory(path).parent.createSync(recursive: true);
      await runOrThrow(
        'git',
        [...PartialClone.noCommitGraph, 'clone', '-q', '--bare', '--filter=blob:none', _websiteRepo, path],
      );
    }
    return WebsiteClone._(path);
  }

  /// The text of every doc in [docs], all of one commit.
  Future<List<WebsiteSource>> read(List<WebsiteDoc> docs) async {
    if (docs.isEmpty) return [];
    final commit = docs.first.commit;
    await _ensureCommit(commit);
    final files = await blobsUnder(commit, contentRoots);
    final located = <(WebsiteDoc, String, String)>[];
    for (final doc in docs) {
      if (doc.commit != commit) throw ArgumentError('${doc.docId} is not at $commit');
      final found = [
        for (final root in contentRoots)
          if (files.containsKey('$root${doc.path}')) '$root${doc.path}',
      ];
      if (found.length != 1) {
        throw DocsError('${doc.path} at $commit: found ${found.isEmpty ? 'no file' : found.join(', ')}');
      }
      located.add((doc, found.single, files[found.single]!));
    }
    final blobs = await readBlobs([for (final (_, _, id) in located) id]);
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
      throw DocsError('$repoPath at ${doc.commit} is not UTF-8: ${e.message}');
    }
    if (pyLength(text) != doc.chars) {
      throw DocsError(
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
      PartialClone.args(path, ['cat-file', '-e', '$commit^{tree}']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    if (check.exitCode == 0) return;
    try {
      await git(['fetch', '-q', 'origin', '--no-tags', '--no-write-fetch-head', commit]);
    } on DocsError catch (e) {
      throw DocsError('$e\nCommit $commit is not in $path and could not be fetched. '
          'Remove the clone to make a new one.');
    }
  }
}
