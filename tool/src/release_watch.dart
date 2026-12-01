import 'release_tags.dart';

/// What is newer than the releases that the audits and CI cover.
class UpdateReport {
  UpdateReport(this.spmTags, this.edgeToEdgeMinors, this.panaUpdate);

  /// Release tags after `newestTag` of tool/extract_templates.dart, oldest
  /// first. The spm rules are not verified against them.
  final List<ReleaseTag> spmTags;

  /// The first release tag of each minor release after the newest
  /// edge-to-edge target, oldest first. The audit does not accept them as a
  /// target.
  final List<ReleaseTag> edgeToEdgeMinors;

  /// The latest pana version, when it is newer than the one CI pins.
  final String? panaUpdate;

  bool get isEmpty => spmTags.isEmpty && edgeToEdgeMinors.isEmpty && panaUpdate == null;
}

/// Compares [tags] (any order) with [newestTag], the newest edge-to-edge
/// target minor [newestTarget], and the pana version that CI pins.
UpdateReport findUpdates({
  required List<ReleaseTag> tags,
  required String newestTag,
  required (int, int) newestTarget,
  required String panaPinned,
  required String panaLatest,
}) {
  final newest = ReleaseTag.tryParse(newestTag)!;
  final releases = tags.where((t) => t.isFeature || t.isBugfix).toList()..sort();
  final spmTags = [
    for (final t in releases)
      if (t.compareTo(newest) > 0) t
  ];
  final (targetMajor, targetMinor) = newestTarget;
  final edgeToEdgeMinors = <ReleaseTag>[];
  for (final t in releases) {
    if (t.compareVersion(targetMajor, targetMinor + 1, 0) < 0) continue;
    if (edgeToEdgeMinors.isEmpty || edgeToEdgeMinors.last.minorKey != t.minorKey) edgeToEdgeMinors.add(t);
  }
  final panaUpdate = _compareVersions(panaLatest, panaPinned) > 0 ? panaLatest : null;
  return UpdateReport(spmTags, edgeToEdgeMinors, panaUpdate);
}

final _panaPin = RegExp(r'dart pub global activate pana (\d+\.\d+\.\d+)');

/// The pana version that the CI workflow [workflow] installs.
String pinnedPana(String workflow) {
  final match = _panaPin.firstMatch(workflow);
  if (match == null) throw const FormatException('The CI workflow does not pin a pana version.');
  return match[1]!;
}

final _targetSdk = RegExp(r'val targetSdkVersion: Int = (\d+)');

/// The default targetSdk in the text of flutter_tools' FlutterExtension.kt,
/// or null when the file does not declare it as the releases up to 3.50 do.
int? defaultTargetSdk(String flutterExtension) {
  final match = _targetSdk.firstMatch(flutterExtension);
  return match == null ? null : int.parse(match[1]!);
}

/// Compares two `X.Y.Z` versions; a pre-release or build suffix is ignored.
int _compareVersions(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.split(RegExp(r'[-+]')).first.split('.')) int.parse(p),
      ];
  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final c = pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return 0;
}
