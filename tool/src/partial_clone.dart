/// Reads blobs from a bare partial clone: the flutter/website clone of
/// `website_docs.dart` and the flutter/flutter clone of `api_docs.dart`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class DocsError implements Exception {
  DocsError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A bare partial clone at [path].
///
/// Every git call names the clone with `--git-dir`, not `-C`, so git never
/// falls back to a repository that contains [path].
///
/// Fetching blobs by id into a partial clone can leave the commit-graph
/// pointing at objects that are not local, which then fails later reads. So
/// every git call turns the commit-graph off with `-c`, which applies to that
/// call and the git processes it starts. The config of a clone that is
/// already there is never written, so a read-only or shared clone works and
/// keeps its settings.
class PartialClone {
  PartialClone(this.path);

  final String path;

  static const noCommitGraph = [
    '-c',
    'core.commitGraph=false',
    '-c',
    'fetch.writeCommitGraph=false',
    '-c',
    'gc.writeCommitGraph=false',
  ];

  /// The arguments for a git call on the clone at [path].
  static List<String> args(String path, List<String> args) => [...noCommitGraph, '--git-dir=$path', ...args];

  /// Whether a bare repository is at [path]. False if nothing is there.
  /// Throws [DocsError] if [path] exists but is not a bare repository;
  /// [what] names the expected clone in the message.
  static bool exists(String path, String what) {
    if (!Directory(path).existsSync()) return false;
    final result = Process.runSync('git', args(path, ['rev-parse', '--is-bare-repository']));
    if (result.exitCode != 0 || (result.stdout as String).trim() != 'true') {
      throw DocsError('$path is not a bare git repository. Give the path of a bare clone of $what, '
          'or a path that does not exist to make one there.');
    }
    return true;
  }

  /// The blob of every file under [roots] at [rev], as repository path to
  /// blob id, in the order of `git ls-tree -r`.
  Future<Map<String, String>> blobsUnder(String rev, List<String> roots) async {
    final files = <String, String>{};
    final tree = await git(['ls-tree', '-r', '-z', rev, '--', ...roots]);
    for (final entry in utf8.decode(tree).split('\x00')) {
      // <mode> <type> <id>\t<path>
      final tab = entry.indexOf('\t');
      if (tab < 0) continue;
      final meta = entry.substring(0, tab).split(' ');
      if (meta.length == 3 && meta[1] == 'blob') files[entry.substring(tab + 1)] = meta[2];
    }
    return files;
  }

  /// The content of each blob of [ids]. Fetches the ones that are not local
  /// first.
  Future<Map<String, List<int>>> readBlobs(List<String> ids) async {
    await _prefetch(await _missing(ids));
    return _catBlobs(ids);
  }

  /// The ids in [ids] whose blob is not local.
  Future<List<String>> _missing(List<String> ids) async {
    final unique = ids.toSet().toList();
    final process = await Process.start(
      'git',
      args(path, ['cat-file', '--batch-check']),
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(unique.map((id) => '$id\n').join());
    await process.stdin.close();
    final lines = const LineSplitter().convert(await out);
    if (await process.exitCode != 0 || lines.length != unique.length) {
      throw DocsError('git cat-file --batch-check in $path failed: ${await err}');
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
      await git([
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
      args(path, ['cat-file', '--batch']),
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
      throw DocsError('git cat-file --batch in $path failed: ${utf8.decode(err.takeBytes(), allowMalformed: true)}');
    }
    final bytes = out.takeBytes();
    final blobs = <String, List<int>>{};
    var pos = 0;
    for (final id in unique) {
      final end = bytes.indexOf(0x0a, pos);
      final header = utf8.decode(bytes.sublist(pos, end)).split(' ');
      if (header.length != 3 || header[0] != id || header[1] != 'blob') {
        throw DocsError(
          'Blob $id is not in $path (${header.join(' ')}). Fetch it into the clone, or remove the clone to make a new one.',
        );
      }
      final size = int.parse(header[2]);
      blobs[id] = bytes.sublist(end + 1, end + 1 + size);
      pos = end + 1 + size + 1;
    }
    return blobs;
  }

  /// Runs git on the clone and returns its stdout. Throws [DocsError] when
  /// git fails.
  Future<List<int>> git(List<String> gitArgs) async {
    final result = await Process.run(
      'git',
      args(path, gitArgs),
      stdoutEncoding: null,
      environment: {'GIT_NO_LAZY_FETCH': '1'},
    );
    if (result.exitCode != 0) {
      throw DocsError('git ${gitArgs.join(' ')} in $path failed: ${result.stderr}');
    }
    return result.stdout as List<int>;
  }
}

/// Runs [executable] and throws [DocsError] when it fails.
Future<void> runOrThrow(String executable, List<String> args) async {
  final result = await Process.run(executable, args);
  if (result.exitCode != 0) {
    throw DocsError('$executable ${args.join(' ')} failed: ${result.stderr}');
  }
}
