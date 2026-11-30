/// Flutter versions the edge-to-edge audit supports, and what each one
/// implies. A port of the removed Python `versions.py`, with English messages.
library;

import 'python_text.dart';

/// A Flutter version: major, minor, and an optional patch, with an optional
/// pre-release or build suffix. Known difference: Python's `\d` also takes
/// digits beyond ASCII.
final _version = RegExp(r'^([0-9]+)\.([0-9]+)(?:\.([0-9]+))?(?:[-+][^\n]*)?$');

/// Android enforces edge-to-edge for apps that target this API level or
/// later.
const edgeToEdgeApi = 35;
const androidVersions = {34: 'Android 14', 35: 'Android 15', 36: 'Android 16'};

class UnsupportedVersion implements Exception {
  UnsupportedVersion(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A Flutter minor release, such as `(3, 27)`.
typedef Minor = (int, int);

class Release {
  const Release(this.minor, this.snapshotId, this.defaultTargetSdk);

  final Minor minor;
  final String snapshotId;

  /// The value of `flutter.targetSdkVersion` in this release. Sources: the
  /// "Context" section of the 3.27 edge-to-edge breaking change doc ("Prior
  /// to Flutter 3.27, Flutter apps target Android 14 by default"), and
  /// `targetSdkVersion` in flutter_tools at each release tag (flutter.groovy
  /// up to 3.29, FlutterExtension.kt from 3.32: 35 in 3.32.0, 36 in 3.35.0
  /// and in 3.50.0).
  final int defaultTargetSdk;

  String get label => 'Flutter ${minor.$1}.${minor.$2}';
}

const releases = {
  (3, 24): Release((3, 24), 'flutter-3.24', 34),
  (3, 27): Release((3, 27), 'flutter-3.27', 35),
  (3, 32): Release((3, 32), 'flutter-3.32', 35),
  (3, 35): Release((3, 35), 'flutter-3.35', 36),
  (3, 50): Release((3, 50), 'flutter-3.50', 36),
};

/// Upgrades the audit supports, as (current minor, target minor). Each range
/// changes the default targetSdk; its evidence comes from the docs snapshot
/// of the target release.
const supportedRanges = [
  ((3, 24), (3, 27)),
  ((3, 32), (3, 35)),
  ((3, 32), (3, 50)),
];

String androidName(int api) => androidVersions[api] ?? 'API $api';

/// The releases that some supported upgrade targets.
List<Release> targetReleases() => [for (final (_, target) in supportedRanges) releases[target]!];

String rangeText((Minor, Minor) range) {
  final ((a, b), (c, d)) = range;
  return '$a.$b.x → $c.$d.x';
}

/// Parses [version] into (major, minor, patch).
(int, int, int) parseVersion(String version) {
  final m = _version.firstMatch(pyStrip(version));
  if (m == null) {
    throw UnsupportedVersion('Cannot read the Flutter version "$version".');
  }
  final parts = [
    int.tryParse(m.group(1)!),
    int.tryParse(m.group(2)!),
    int.tryParse(m.group(3) ?? '0'),
  ];
  // Python reads any number of digits. A part beyond Dart's int range is no
  // release either, so it gets the error that releaseFor gives in Python.
  if (parts.contains(null)) throw _noSnapshot(version);
  return (parts[0]!, parts[1]!, parts[2]!);
}

UnsupportedVersion _noSnapshot(String version) {
  final supported = [for (final (a, b) in releases.keys) '$a.$b.x'];
  return UnsupportedVersion(
    'No docs snapshot for Flutter $version. Supported versions: '
    '${supported.join(', ')}.',
  );
}

Release releaseFor(String version) {
  final (major, minor, _) = parseVersion(version);
  final release = releases[(major, minor)];
  if (release == null) throw _noSnapshot(version);
  return release;
}

/// The releases of [current] and [target], if the upgrade between them is a
/// supported range.
(Release, Release) checkRange(String current, String target) {
  final cur = releaseFor(current);
  final tgt = releaseFor(target);
  if (!supportedRanges.contains((cur.minor, tgt.minor))) {
    throw UnsupportedVersion(
      'The audit covers only Flutter '
      '${supportedRanges.map(rangeText).join(', ')}. '
      'Input: $current → $target.',
    );
  }
  return (cur, tgt);
}
