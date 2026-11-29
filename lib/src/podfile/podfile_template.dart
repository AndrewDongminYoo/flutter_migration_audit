/// The Apple platform a `Podfile` belongs to.
enum ApplePlatform { ios, macos }

/// One distinct Flutter `Podfile` template text, with the release tags that
/// shipped it.
class PodfileTemplate {
  const PodfileTemplate({required this.platform, required this.origins, required this.text});

  final ApplePlatform platform;

  /// `<tag>/<file name>` for each release tag and template file that had
  /// exactly this text, oldest first.
  final List<String> origins;

  final String text;
}
