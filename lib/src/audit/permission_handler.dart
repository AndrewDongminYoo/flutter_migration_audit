/// The rule for the `PERMISSION_*` macros that permission_handler asks for in
/// the iOS `Podfile`. Under Swift Package Manager, the `Package.swift` of
/// permission_handler_apple sets these macros itself, from the usage
/// description keys in the app's `Info.plist` files. This file follows that
/// manifest as of permission_handler_apple 9.6.5 (sources
/// `permission-handler-*` in tool/sources.yaml).
library;

import 'dart:io';

import 'finding.dart';
import 'geolocator.dart' show isGeolocatorMacro;
import 'podfile_rules.dart' show compareVersions;
import 'pubspec_lock.dart';

/// One macro of the manifest: the `Info.plist` keys that turn it on, and its
/// value when none of them is present.
class PermissionMacro {
  const PermissionMacro(this.keys, {this.onByDefault = false});

  final List<String> keys;
  final bool onByDefault;
}

/// `permissionDefines` of permission_handler_apple's `Package.swift` at 9.6.5.
const permissionMacros = <String, PermissionMacro>{
  'PERMISSION_EVENTS': PermissionMacro(['NSCalendarsUsageDescription']),
  'PERMISSION_EVENTS_FULL_ACCESS':
      PermissionMacro(['NSCalendarsFullAccessUsageDescription', 'NSCalendarsWriteOnlyAccessUsageDescription']),
  'PERMISSION_REMINDERS': PermissionMacro(['NSRemindersUsageDescription']),
  'PERMISSION_CONTACTS': PermissionMacro(['NSContactsUsageDescription']),
  'PERMISSION_CAMERA': PermissionMacro(['NSCameraUsageDescription']),
  'PERMISSION_MICROPHONE': PermissionMacro(['NSMicrophoneUsageDescription']),
  'PERMISSION_SPEECH_RECOGNIZER': PermissionMacro(['NSSpeechRecognitionUsageDescription']),
  'PERMISSION_PHOTOS': PermissionMacro(['NSPhotoLibraryUsageDescription', 'NSPhotoLibraryAddUsageDescription']),
  'PERMISSION_PHOTOS_ADD_ONLY': PermissionMacro(['NSPhotoLibraryAddUsageDescription']),
  'PERMISSION_LOCATION': PermissionMacro(['NSLocationAlwaysAndWhenInUseUsageDescription']),
  'PERMISSION_LOCATION_WHENINUSE': PermissionMacro(['NSLocationWhenInUseUsageDescription']),
  'PERMISSION_LOCATION_ALWAYS': PermissionMacro(['NSLocationAlwaysAndWhenInUseUsageDescription']),
  'PERMISSION_NOTIFICATIONS': PermissionMacro([], onByDefault: true),
  'PERMISSION_MEDIA_LIBRARY': PermissionMacro(['NSAppleMusicUsageDescription']),
  'PERMISSION_SENSORS': PermissionMacro(['NSMotionUsageDescription']),
  'PERMISSION_BLUETOOTH':
      PermissionMacro(['NSBluetoothAlwaysUsageDescription', 'NSBluetoothPeripheralUsageDescription']),
  'PERMISSION_APP_TRACKING_TRANSPARENCY': PermissionMacro(['NSUserTrackingUsageDescription']),
  'PERMISSION_CRITICAL_ALERTS': PermissionMacro([]),
  'PERMISSION_ASSISTANT': PermissionMacro(['NSSiriUsageDescription']),
};

/// The permission_handler_apple versions whose manifest reads `Info.plist` as
/// 9.6.5 does: 9.6.2 has the last change of the macro table.
const _firstVerified = '9.6.2';
const _lastVerified = '9.6.5';

/// The first permission_handler_apple version with a `Package.swift`: 9.4.7
/// on pub.dev has none, 9.4.8 has one.
const _firstWithPackage = '9.4.8';

/// Whether permission_handler reads [macro], a `NAME=VALUE` string.
bool isPermissionHandlerMacro(String macro) => macro.startsWith('PERMISSION_');

/// What the tool reads from the app for the rule.
class PermissionHandlerSetup {
  const PermissionHandlerSetup({
    required this.lockFound,
    this.lockUnreadable = false,
    required this.lockedVersion,
    this.lockedSource = 'hosted',
    required this.flavorConfig,
    required this.infoPlists,
    required this.unreadable,
    required this.keys,
  });

  /// Reads [app], the Flutter app directory.
  factory PermissionHandlerSetup.read(Directory app) {
    final lock = File('${app.path}/pubspec.lock');
    String? lockText;
    var lockUnreadable = false;
    try {
      lockText = lock.existsSync() ? lock.readAsStringSync() : null;
    } on FileSystemException {
      lockUnreadable = true;
    }
    final plists = discoverInfoPlists(app);
    final unreadable = <String>[];
    final keys = <String>{};
    for (final p in plists) {
      String? text;
      try {
        text = File(p.startsWith('/') ? p : '${app.path}/$p').readAsStringSync();
      } on FileSystemException {
        text = null;
      }
      final found = text == null ? null : infoPlistKeys(text);
      if (found == null) {
        unreadable.add(p);
      } else {
        keys.addAll(found);
      }
    }
    return PermissionHandlerSetup(
      lockFound: lock.existsSync(),
      lockUnreadable: lockUnreadable,
      lockedVersion: lockText == null ? null : lockedPackageVersion(lockText, 'permission_handler_apple'),
      lockedSource: lockText == null ? null : _origin(lockText),
      flavorConfig: File('${app.path}/permission_handler.yaml').existsSync(),
      infoPlists: plists,
      unreadable: unreadable,
      keys: keys,
    );
  }

  final bool lockFound;

  /// Whether `pubspec.lock` exists but the tool cannot read it.
  final bool lockUnreadable;

  /// The permission_handler_apple version in `pubspec.lock`, or null.
  final String? lockedVersion;

  /// Where `pubspec.lock` says permission_handler_apple comes from: `hosted`
  /// for a release from pub.dev, the server of another package server, or
  /// `path` or `git` for another copy.
  final String? lockedSource;

  /// Whether `permission_handler.yaml` is next to `pubspec.yaml`.
  final bool flavorConfig;

  /// The `Info.plist` files that the manifest reads, relative to the app, or
  /// absolute when outside it.
  final List<String> infoPlists;

  /// Those of [infoPlists] that the tool cannot read as an XML plist.
  final List<String> unreadable;

  /// The keys of every readable plist of [infoPlists].
  final Set<String> keys;
}

/// The keys of the top-level dictionary of an XML property list, the only
/// keys that the manifest looks up. Null when [source] is not an XML plist (a
/// binary plist, for example) or its root is not a dictionary.
Set<String>? infoPlistKeys(String source) {
  if (!source.contains('<plist')) return null;
  final text = source.replaceAll(RegExp('<!--.*?-->', dotAll: true), '');
  final tags = RegExp(r'<(/?)(dict|array|key)(\s*/)?>(?:\s*([^<]*?)\s*</key>)?').allMatches(text).toList();
  if (tags.isEmpty || tags.first[2] != 'dict' || tags.first[1]!.isNotEmpty || tags.first[3] != null) return null;
  final keys = <String>{};
  var depth = 0;
  for (final t in tags) {
    if (t[3] != null) continue;
    final closing = t[1]!.isNotEmpty;
    switch (t[2]) {
      case 'key' when !closing:
        // A key without its end tag, or in CDATA, is beyond this reader.
        if (t[4] == null) return null;
        if (depth == 1) keys.add(t[4]!);
      case 'dict' || 'array':
        depth += closing ? -1 : 1;
    }
  }
  return keys;
}

/// `hosted` for a permission_handler_apple from pub.dev, else where it comes
/// from.
String? _origin(String lock) {
  const package = 'permission_handler_apple';
  final source = lockedPackageSource(lock, package);
  final url = lockedPackageUrl(lock, package);
  if (isPubDev(source, url)) return 'hosted';
  return source == 'hosted' ? url ?? 'an unknown package server' : source;
}

const _skippedDirectories = {'Pods', 'build', 'DerivedData', 'ephemeral', '.dart_tool', '.symlinks', '.git'};
const _ignoredPlists = {'AppFrameworkInfo.plist', 'GoogleService-Info.plist'};
final _infoPlistSetting = RegExp(r'''(?<![A-Z_])INFOPLIST_FILE\s*=\s*"?([^";\n]+)"?''');

/// The files under `ios/` of [app] whose name satisfies [matches], with the
/// directories that the manifest skips left out.
List<File> _iosFiles(Directory app, bool Function(String name) matches) {
  final result = <File>[];
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      // The manifest enumerator does not descend into a symbolic link, but
      // matches it by name like a file.
      if (e is Directory) {
        if (!_skippedDirectories.contains(name) && !name.endsWith('.xcworkspace')) walk(e);
      } else if (matches(name)) {
        result.add(File(e.path));
      }
    }
  }

  final ios = Directory('${app.path}/ios');
  if (ios.existsSync()) walk(ios);
  return result;
}

/// The `Info.plist` files that the manifest reads for a build started from
/// [app]: every `INFOPLIST_FILE` in a `project.pbxproj` or `.xcconfig` under
/// `ios/` that names an existing file, or else every plist under `ios/` with
/// `Info` and without `Test` in its name. Paths are relative to [app], or
/// absolute when outside it, and sorted.
List<String> discoverInfoPlists(Directory app) {
  final root = app.absolute.path;
  final ios = '$root/ios';
  final candidates = <String>{};
  for (final file in _iosFiles(app, (n) => n == 'project.pbxproj' || n.endsWith('.xcconfig'))) {
    final String text;
    try {
      text = file.readAsStringSync();
    } on FileSystemException {
      continue;
    }
    final segments = file.absolute.path.split('/');
    final project = segments.lastIndexWhere((s) => s.endsWith('.xcodeproj'));
    final projectDir = project > 0 ? segments.sublist(0, project).join('/') : ios;
    for (final m in _infoPlistSetting.allMatches(text)) {
      // The manifest trims only these characters, so a carriage return of a
      // CRLF file stays in the path.
      final value = m[1]!.replaceAll(RegExp(r'''^[ \t"']+|[ \t"']+$'''), '');
      if (value.isNotEmpty) candidates.addAll(_resolveSetting(value, projectDir));
    }
  }
  var found = [
    for (final c in candidates)
      if (File(c).existsSync()) c
  ];
  if (found.isEmpty) {
    found = [
      for (final f in _iosFiles(
          app, (n) => n.endsWith('.plist') && n.contains('Info') && !n.contains('Test') && !_ignoredPlists.contains(n)))
        f.absolute.path,
    ];
  }
  return [for (final p in found) p.startsWith('$root/') ? p.substring(root.length + 1) : p]..sort();
}

/// `resolveInfoPlistSetting` of the manifest: the paths that one
/// `INFOPLIST_FILE` value names.
List<String> _resolveSetting(String value, String projectDir) {
  var expanded = value;
  for (final name in ['SRCROOT', 'SOURCE_ROOT', 'PROJECT_DIR']) {
    expanded = expanded.replaceAll('\$($name)', projectDir).replaceAll('\${$name}', projectDir);
  }
  final path = expanded.startsWith('/') ? expanded : '$projectDir/$expanded';
  bool hasVariable(String s) => s.contains(r'$(') || s.contains(r'${');
  if (!hasVariable(path)) return [path];
  final slash = path.lastIndexOf('/');
  final directory = path.substring(0, slash);
  final name = path.substring(slash + 1);
  if (hasVariable(directory)) return const [];
  final start = [name.indexOf(r'$('), name.indexOf(r'${')].where((i) => i >= 0).reduce((a, b) => a < b ? a : b);
  final prefix = name.substring(0, start);
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(directory).listSync();
  } on FileSystemException {
    // The manifest skips a directory that it cannot list, too.
    return const [];
  }
  return [
    for (final e in entries)
      if (e.uri.pathSegments.last case final n
          when n.startsWith(prefix) && n.endsWith('.plist') && !_ignoredPlists.contains(n))
        '$directory/$n',
  ]..sort();
}

enum _Outcome { on, off }

/// The finding for a `GCC_PREPROCESSOR_DEFINITIONS` group of the iOS `Podfile`
/// at [lines] of [file] with [macros] (`NAME=VALUE`), some of which are
/// permission_handler macros. [podfileMacros] are the macros of every such
/// group of the `Podfile`, [macros] by default: a macro that a `Podfile` sets
/// to different values, for example per build configuration, needs a check.
Finding permissionHandlerFinding({
  required String file,
  required List<int> lines,
  required List<String> macros,
  required PermissionHandlerSetup setup,
  List<String>? podfileMacros,
}) {
  final ours = macros.where(isPermissionHandlerMacro).toSet().toList();
  final others = macros.where((m) => !isPermissionHandlerMacro(m)).toSet().toList();
  final title = 'post_install sets permission_handler macros: ${ours.join(', ')}';
  const base = ['permission-handler-spm-macros'];
  // The geolocator macro has a rule of its own (geolocator.dart), which reads
  // a group without permission_handler macros only.
  final geolocator = others.where(isGeolocatorMacro).toList();
  final unknown = others.where((m) => !isGeolocatorMacro(m)).toList();
  final othersSentence = others.isEmpty
      ? null
      : [
          if (geolocator.isNotEmpty)
            '${geolocator.join(', ')} is the macro of geolocator. The tool judges it only in a list without '
                'permission_handler macros, so put it in the `if target.name == "geolocator_apple"` block that the '
                'geolocator README gives, or find how geolocator_apple takes it under Swift Package Manager.',
          if (unknown.isNotEmpty)
            'The other macros (${unknown.join(', ')}) are not permission_handler macros; find the plugin that reads '
                'them and how it takes them under Swift Package Manager.',
        ].join(' ');
  final othersSources = [
    if (others.isNotEmpty) 'manual-podfile-edits',
  ];

  Finding needsCheck(String detail, String verification, List<String> sources) => Finding(
        rule: 'podfile-permission-handler',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: title,
        detail: othersSentence == null ? detail : '$detail $othersSentence',
        verification: verification,
        sources: [...base, ...sources, ...othersSources],
      );

  const versionCheck = 'Find the permission_handler_apple version in pubspec.lock. From $_firstVerified to '
      '$_lastVerified, its Package.swift turns each permission on when an Info.plist of the app has the usage '
      'description key of that permission.';
  final version = setup.lockedVersion;
  if (version == null) {
    return needsCheck(
      setup.lockUnreadable
          ? 'The tool cannot read pubspec.lock, so it cannot tell which permission_handler_apple version reads '
              'these macros.'
          : setup.lockFound
              ? 'pubspec.lock lists no permission_handler_apple, so the tool cannot tell which version reads these macros.'
              : 'There is no pubspec.lock, so the tool cannot tell which permission_handler_apple version reads these '
                  'macros.',
      versionCheck,
      const [],
    );
  }
  final source = setup.lockedSource;
  if (source != 'hosted') {
    return needsCheck(
      'pubspec.lock takes permission_handler_apple $version from ${source ?? 'an unknown source'}, not from pub.dev, '
          'so its Package.swift may differ from the release that the rule follows.',
      'Read the Package.swift of that copy of permission_handler_apple, and check that it sets each of these macros '
          'from the Info.plist keys of the app as $_firstVerified to $_lastVerified do.',
      const [],
    );
  }
  if (compareVersions(version, _firstWithPackage) < 0) {
    return needsCheck(
      'permission_handler_apple $version has no Package.swift, so Flutter keeps building it with CocoaPods and '
          'these macros keep working. From $_firstVerified on, its Package.swift sets them from the Info.plist keys '
          'of the app instead.',
      'Keep these macros while permission_handler_apple is built with CocoaPods. After an upgrade to '
          '$_firstVerified or later, run this audit again.',
      const ['cocoapods-fallback'],
    );
  }
  if (compareVersions(version, _firstVerified) < 0 || compareVersions(version, _lastVerified) > 0) {
    return needsCheck(
      'Under Swift Package Manager, the Package.swift of permission_handler_apple $version sets these macros, not '
      'the Podfile. The rule follows the Package.swift of $_firstVerified to $_lastVerified, and that of $version '
      'may turn permissions on differently.',
      versionCheck,
      const [],
    );
  }
  if (setup.flavorConfig) {
    return needsCheck(
      'permission_handler.yaml gives each flavor its own Info.plist, and the tool does not check flavors yet.',
      'For each flavor, check that its Info.plist has the usage description key of every permission that the '
          'macros turned on, and none of the others.',
      const ['permission-handler-flavors'],
    );
  }
  if (setup.unreadable.isNotEmpty) {
    return needsCheck(
      'The tool cannot read ${setup.unreadable.join(', ')} as an XML property list, so it cannot tell which '
          'permissions Package.swift turns on.',
      'Check that an Info.plist of the app has the usage description key of every permission that a macro sets to '
          '1, and none of those that a macro sets to 0.',
      const ['permission-handler-macro-table'],
    );
  }

  final plists = setup.infoPlists;
  final where = plists.isEmpty ? 'no Info.plist' : plists.join(', ');
  final sentences = <String>[];
  final actions = <String>[];
  final sources = <String>{
    'permission-handler-macro-table',
    if (plists.length > 1) 'permission-handler-plists-merged',
  };
  var worst = Verdict.notAffected;
  void raise(Verdict v) {
    if (v == Verdict.affected || (v == Verdict.needsCheck && worst == Verdict.notAffected)) worst = v;
  }

  String nameOf(String macro) => macro.split('=').first;
  bool isOn(String macro) => !macro.endsWith('=0');
  // The tool reads only the values 0 and 1. Ruby can compute others, for
  // example with `#{...}`, and other spellings are left to a check.
  bool resolved(String macro) => RegExp(r'=[01]$').hasMatch(macro);
  final known = [
    for (final m in podfileMacros ?? macros)
      if (isPermissionHandlerMacro(m) && resolved(m)) m,
  ];
  final computed = {
    for (final m in podfileMacros ?? macros)
      if (isPermissionHandlerMacro(m) && !resolved(m)) nameOf(m),
  };
  final conflicting = {
    for (final m in known)
      if (known.any((o) => nameOf(o) == nameOf(m) && isOn(o) != isOn(m))) nameOf(m),
  };
  var needsEnv = false;

  for (final macro in ours) {
    final name = nameOf(macro);
    final m = permissionMacros[name];
    if (m == null) {
      raise(Verdict.needsCheck);
      sentences.add('$name is not a macro of permission_handler_apple $version.');
      continue;
    }
    final present = [
      for (final k in m.keys)
        if (setup.keys.contains(k)) k
    ];
    final outcome = present.isNotEmpty || (m.keys.isEmpty && m.onByDefault) ? _Outcome.on : _Outcome.off;
    final why = present.isNotEmpty
        ? '${present.first} is in $where'
        : m.keys.isEmpty
            ? 'it is ${m.onByDefault ? 'on' : 'off'} by default'
            : 'no Info.plist has ${m.keys.join(' or ')}';
    if (name == 'PERMISSION_NOTIFICATIONS') sources.add('permission-handler-notification-default');
    if (name == 'PERMISSION_CRITICAL_ALERTS') sources.add('permission-handler-critical-alerts-default');
    if (!resolved(macro)) {
      raise(Verdict.needsCheck);
      sentences.add('$macro: the tool cannot tell this value, as it reads only 0 and 1, so it cannot compare it with '
          'Package.swift, which ${outcome == _Outcome.on ? 'turns it on' : 'leaves it off'}, because $why.');
      continue;
    }
    if (computed.contains(name)) {
      // A value elsewhere that the tool cannot read may differ per build
      // configuration, so no single change fits every configuration.
      raise(Verdict.needsCheck);
      sentences.add(
          '$macro: the Podfile also sets $name to a value that the tool cannot read, so its value may differ per build '
          'configuration. Package.swift gives it one value for every configuration: '
          '${outcome == _Outcome.on ? 'on' : 'off'}, because $why.');
      sources.add('permission-handler-plists-merged');
      continue;
    }
    if (conflicting.contains(name)) {
      // One sentence for the name, however many values the group has.
      if (sentences.any((s) => s.startsWith('$name is set to'))) continue;
      raise(Verdict.needsCheck);
      sources.add('permission-handler-plists-merged');
      sentences.add('$name is set to both 1 and 0 in the Podfile, for example per build configuration. Package.swift '
          'gives it one value for every configuration: ${outcome == _Outcome.on ? 'on' : 'off'}, because $why.');
      continue;
    }
    final wantOn = isOn(macro);
    if (wantOn == (outcome == _Outcome.on)) {
      sentences.add('$macro: Package.swift keeps it ${wantOn ? 'on' : 'off'}, because $why.');
      continue;
    }
    raise(Verdict.affected);
    sentences.add('$macro: Package.swift turns it ${wantOn ? 'off' : 'on'}, because $why.');
    if (wantOn && m.keys.isNotEmpty) {
      actions.add('If the app requests this permission, add ${m.keys.first} to its Info.plist.');
    } else {
      final v = wantOn ? '1' : '0';
      needsEnv = true;
      actions.add('Set $name=$v before every build: run `export $name=$v` before `flutter build ios` and '
          '`flutter run`, and `launchctl setenv $name $v` for builds in Xcode.');
    }
  }
  if (actions.isNotEmpty) {
    sources.add('permission-handler-reevaluate');
    actions.add('After ${needsEnv ? 'a change of these variables or Info.plist keys' : 'a change of Info.plist keys'}'
        ', use Xcode Settings > Locations to find DerivedData. '
        "Clear only this project's DerivedData folder, then rebuild so that Package.swift is evaluated again.");
  }
  if (othersSentence != null) {
    raise(Verdict.needsCheck);
    sources.addAll(othersSources);
    sentences.add(othersSentence);
  }
  sentences.add('This holds for builds started from the app directory, such as `flutter build ios` and `flutter run`. '
      'A build started from Xcode.app finds no Info.plist, so Package.swift turns off every permission except '
      'notifications, which are on by default, unless PERMISSION_HANDLER_INFO_PLIST names the Info.plist or an '
      'environment variable such as PERMISSION_CAMERA=1 sets the permission.');
  sources.addAll(['permission-handler-xcode-app', 'permission-handler-notification-default']);

  return Finding(
    rule: 'podfile-permission-handler',
    file: file,
    lines: lines,
    verdict: worst,
    title: title,
    detail: 'Under Swift Package Manager, the Package.swift of permission_handler_apple $version sets these macros '
        'from the usage description keys in $where. ${sentences.join(' ')}',
    action: actions.isEmpty ? null : actions.join(' '),
    verification: 'On a device, request each permission that the app uses: a permission that is compiled in shows '
        'the system dialog, and one that is compiled out reports `denied`.',
    sources: [...base, ...sources],
  );
}
