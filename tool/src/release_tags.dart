/// A flutter/flutter tag that names a release: `X.Y.Z`, with an optional `v`
/// prefix used by old releases. Pre-release (`3.24.0-0.1.pre`), dev
/// (`1.17.0-dev.0.0`) and hotfix (`v1.12.13+hotfix.1`) tags are not releases.
class ReleaseTag implements Comparable<ReleaseTag> {
  ReleaseTag._(this.name, this.major, this.minor, this.patch);

  static final _pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$');

  /// Returns null when [name] is not a release tag.
  static ReleaseTag? tryParse(String name) {
    final match = _pattern.firstMatch(name);
    if (match == null) return null;
    return ReleaseTag._(name, int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3]!));
  }

  final String name;
  final int major;
  final int minor;
  final int patch;

  /// `X.Y.0`: a feature release.
  bool get isFeature => patch == 0;

  /// Releases from 1.17.0 use `X.Y.Z` where `Z > 0` is a bugfix of `X.Y.0`.
  /// Earlier `v`-prefixed numbers counted dev builds, so a higher `Z` there is
  /// not a bugfix release.
  bool get isBugfix => patch > 0 && compareVersion(1, 17, 0) >= 0;

  /// The minor this tag belongs to, for example `3.16`.
  String get minorKey => '$major.$minor';

  int compareVersion(int otherMajor, int otherMinor, int otherPatch) {
    if (major != otherMajor) return major.compareTo(otherMajor);
    if (minor != otherMinor) return minor.compareTo(otherMinor);
    return patch.compareTo(otherPatch);
  }

  @override
  int compareTo(ReleaseTag other) => compareVersion(other.major, other.minor, other.patch);

  @override
  String toString() => name;
}
