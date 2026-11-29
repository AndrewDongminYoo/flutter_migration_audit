import 'release_tags.dart';

/// One `Podfile*` file in `packages/flutter_tools/templates/cocoapods/` at one
/// tag, identified by its git blob id.
class TemplateFile {
  const TemplateFile({required this.tag, required this.fileName, required this.blob});

  final ReleaseTag tag;
  final String fileName;
  final String blob;

  bool get isMacos => fileName.contains('macos');
}

/// The blobs to ship, and the bugfix files that added a blob.
class Selection {
  Selection(this.files, this.bugfixAdditions);

  /// Every file whose blob is shipped: all feature-release files, plus the
  /// bugfix files whose blob no feature release of the same minor has.
  final List<TemplateFile> files;

  /// The bugfix files among [files].
  final List<TemplateFile> bugfixAdditions;
}

/// Feature releases are always shipped. A bugfix release is skipped unless one
/// of its templates differs from every template of its `X.Y.0`; then that
/// template is shipped too, so no distinct template is lost.
Selection selectTemplates(List<TemplateFile> all) {
  final featureBlobs = <String, Set<String>>{};
  final files = <TemplateFile>[];
  for (final file in all.where((f) => f.tag.isFeature)) {
    featureBlobs.putIfAbsent(file.tag.minorKey, () => {}).add(file.blob);
    files.add(file);
  }
  final additions = <TemplateFile>[];
  for (final file in all.where((f) => f.tag.isBugfix)) {
    final base = featureBlobs[file.tag.minorKey] ?? const <String>{};
    if (!base.contains(file.blob)) {
      files.add(file);
      additions.add(file);
    }
  }
  int byTag(TemplateFile a, TemplateFile b) {
    final c = a.tag.compareTo(b.tag);
    return c != 0 ? c : a.fileName.compareTo(b.fileName);
  }

  files.sort(byTag);
  additions.sort(byTag);
  return Selection(files, additions);
}
