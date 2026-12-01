/// The rule for the `BYPASS_PERMISSION_LOCATION_ALWAYS` macro that geolocator
/// asks for in the iOS `Podfile`. Under Swift Package Manager, the
/// `Package.swift` of geolocator_apple sets this macro from an environment
/// variable of the build instead. This file follows that manifest as of
/// geolocator_apple 2.4.4 (sources `geolocator-*` in tool/sources.yaml).
library;

import 'finding.dart';
import 'podfile_rules.dart' show compareVersions;
import 'pubspec_lock.dart';

const _macro = 'BYPASS_PERMISSION_LOCATION_ALWAYS';

/// The geolocator_apple versions whose `Package.swift` reads the environment
/// variable as 2.4.4 does. 2.3.15 to 2.4.4 have the same manifest.
const _verified = {'2.3.15', '2.4.0', '2.4.1', '2.4.2', '2.4.3', '2.4.4'};

/// The first geolocator_apple version with a `Package.swift`: 2.3.12 on
/// pub.dev has none, 2.3.13 has one that does not read the variable.
const _firstWithPackage = '2.3.13';

/// Whether geolocator reads [macro], a `NAME=VALUE` string.
bool isGeolocatorMacro(String macro) => macro.startsWith('$_macro=');

/// The finding for a `GCC_PREPROCESSOR_DEFINITIONS` group of the iOS `Podfile`
/// at [lines] of [file] with [macros] (`NAME=VALUE`), one of which is the
/// geolocator macro. [podfileMacros] are the macros of every such group of the
/// `Podfile`, [macros] by default.
Finding geolocatorFinding({
  required String file,
  required List<int> lines,
  required List<String> macros,
  required LockedPackage lock,
  List<String>? podfileMacros,
}) {
  final ours = macros.where(isGeolocatorMacro).toSet().toList();
  final others = macros.where((m) => !isGeolocatorMacro(m)).toSet().toList();
  final title = 'post_install sets the geolocator macro: ${ours.join(', ')}';
  const base = ['geolocator-spm-environment'];
  final othersSentence = others.isEmpty
      ? null
      : 'The other macros (${others.join(', ')}) are not geolocator macros; find the plugin that reads them and '
          'how it takes them under Swift Package Manager.';

  Finding result(
    Verdict verdict,
    String detail, {
    String? action,
    String? verification,
    List<String> sources = const [],
  }) {
    final withOthers = othersSentence != null;
    return Finding(
      rule: 'podfile-geolocator',
      file: file,
      lines: lines,
      verdict: withOthers && verdict == Verdict.notAffected ? Verdict.needsCheck : verdict,
      title: title,
      detail: withOthers ? '$detail $othersSentence' : detail,
      action: action,
      verification: verification,
      sources: [...base, ...sources, if (withOthers) 'manual-podfile-edits'],
    );
  }

  const versionCheck = 'Find the geolocator_apple version in pubspec.lock. From 2.3.15 to 2.4.4, its Package.swift '
      'sets the macro to 1 only when the environment variable $_macro is 1 during the build.';
  final version = lock.version;
  if (version == null) {
    return result(
      Verdict.needsCheck,
      lock.lockUnreadable
          ? 'The tool cannot read pubspec.lock, so it cannot tell which geolocator_apple version reads this macro.'
          : lock.lockFound
              ? 'pubspec.lock lists no geolocator_apple, so the tool cannot tell which version reads this macro.'
              : 'There is no pubspec.lock, so the tool cannot tell which geolocator_apple version reads this macro.',
      verification: versionCheck,
    );
  }
  if (!lock.fromPubDev) {
    return result(
      Verdict.needsCheck,
      'pubspec.lock takes geolocator_apple $version from ${lock.origin}, not from pub.dev, '
      'so its Package.swift may differ from the release that the rule follows.',
      verification: 'Read the Package.swift of that copy of geolocator_apple, and check how it sets $_macro.',
    );
  }
  if (compareVersions(version, _firstWithPackage) < 0) {
    return result(
      Verdict.needsCheck,
      'geolocator_apple $version has no Package.swift, so Flutter keeps building it with CocoaPods and this macro '
      'keeps working. From 2.3.15 on, its Package.swift sets the macro from an environment variable instead.',
      verification: 'Keep this macro while geolocator_apple is built with CocoaPods. After an upgrade to 2.3.15 or '
          'later, run this audit again.',
      sources: const ['cocoapods-fallback'],
    );
  }
  if (!_verified.contains(version)) {
    return result(
      Verdict.needsCheck,
      'Under Swift Package Manager, the Package.swift of geolocator_apple $version sets this macro, not the Podfile. '
      'The rule follows the Package.swift of 2.3.15 to 2.4.4, which reads the environment variable $_macro; that of '
      '$version may not.',
      verification: versionCheck,
    );
  }

  // The tool reads only the values 0 and 1; Ruby can compute others.
  bool resolved(String m) => m == '$_macro=0' || m == '$_macro=1';
  final all = [...?podfileMacros, ...macros].where(isGeolocatorMacro).toSet();
  final verification = 'Confirm that every build command, in scripts and CI too, sets $_macro=1.';
  if (ours.length > 1 || !ours.every(resolved) || all.length > 1) {
    final unreadable = all.where((m) => !resolved(m)).toList();
    return result(
      Verdict.needsCheck,
      unreadable.isNotEmpty
          ? 'The Podfile sets $_macro to a value that the tool cannot read (${unreadable.join(', ')}), as it reads '
              'only 0 and 1. Package.swift gives the macro one value for every build configuration, from the '
              'environment variable of the build.'
          : 'The Podfile sets $_macro to both 1 and 0, for example per build configuration. Package.swift gives the '
              'macro one value for every build configuration, from the environment variable of the build.',
      verification: 'Decide which value every build needs, and check it as described for that value.',
      sources: const ['geolocator-manifest-environment'],
    );
  }
  if (ours.single == '$_macro=0') {
    return result(
      Verdict.notAffected,
      'Under Swift Package Manager, the Package.swift of geolocator_apple $version sets this macro from the '
      'environment variable $_macro, and leaves it 0 when the variable is not 1. The Podfile sets it to 0, the same '
      'value.',
      sources: const ['geolocator-manifest-environment', 'geolocator-spm-default'],
    );
  }
  return result(
    Verdict.affected,
    'Under Swift Package Manager, the Podfile no longer reaches geolocator_apple. Its Package.swift ($version) sets '
    'this macro to 1 only when the environment variable $_macro is exactly 1 during the build, and to 0 otherwise. '
    'With 0, the code that requests location access "Always" is compiled in again, and the app needs '
    'NSLocationAlwaysAndWhenInUseUsageDescription in Info.plist, which the macro set to 1 makes unnecessary.',
    action: 'Set $_macro to 1 for every build, for example `$_macro=1 flutter build ios`.',
    verification: verification,
    sources: const ['geolocator-manifest-environment', 'geolocator-spm-default', 'geolocator-bypass-effect'],
  );
}
