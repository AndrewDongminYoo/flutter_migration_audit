/// Reads the entry of one package in the `pubspec.lock` of an app.
library;

import 'dart:io';

/// The `pubspec.lock` entry of [package] in an app.
class LockedPackage {
  const LockedPackage({
    required this.package,
    required this.lockFound,
    this.lockUnreadable = false,
    this.version,
    this.source,
    this.url,
  });

  /// Reads the entry of [package] in the `pubspec.lock` of [app].
  factory LockedPackage.read(Directory app, String package) {
    final lock = File('${app.path}/pubspec.lock');
    if (!lock.existsSync()) return LockedPackage(package: package, lockFound: false);
    final String text;
    try {
      text = lock.readAsStringSync();
    } on FileSystemException {
      return LockedPackage(package: package, lockFound: true, lockUnreadable: true);
    }
    return LockedPackage(
      package: package,
      lockFound: true,
      version: lockedPackageVersion(text, package),
      source: lockedPackageSource(text, package),
      url: lockedPackageUrl(text, package),
    );
  }

  final String package;
  final bool lockFound;

  /// Whether `pubspec.lock` exists but the tool cannot read it.
  final bool lockUnreadable;

  /// The version of [package], or null.
  final String? version;

  /// Where [package] comes from: `hosted` for a package server, `path` or
  /// `git` for another copy, or null.
  final String? source;

  /// The package server of a hosted [package], or null.
  final String? url;

  /// Whether [package] is a release from pub.dev, the releases that the rules
  /// were checked against.
  bool get fromPubDev => isPubDev(source, url);

  /// Where [package] comes from, for a report: the package server of a hosted
  /// package, else the source.
  String get origin => source == 'hosted' ? url ?? 'an unknown package server' : source ?? 'an unknown source';
}

/// Whether a `pubspec.lock` entry with [source] and [url] is from pub.dev.
bool isPubDev(String? source, String? url) =>
    source == 'hosted' && (url == 'https://pub.dev' || url == 'https://pub.dartlang.org');

/// The version of [package] in the text of a `pubspec.lock`, or null.
String? lockedPackageVersion(String lock, String package) => _lockedField(lock, package, 'version');

/// The source of [package] in the text of a `pubspec.lock`, such as `hosted`,
/// or null.
String? lockedPackageSource(String lock, String package) => _lockedField(lock, package, 'source');

/// The package server of [package] in the text of a `pubspec.lock`, or null.
String? lockedPackageUrl(String lock, String package) => _lockedField(lock, package, 'url', indent: '      ');

String? _lockedField(String lock, String package, String field, {String indent = '    '}) {
  var inPackage = false;
  for (final line in lock.split('\n')) {
    if (RegExp(r'^  \S').hasMatch(line)) inPackage = line.trimRight() == '  $package:';
    if (!inPackage) continue;
    final match = RegExp('^$indent$field: "?([^"\\s]+)"?').firstMatch(line);
    if (match != null) return match[1];
  }
  return null;
}
