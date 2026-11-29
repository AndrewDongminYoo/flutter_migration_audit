import 'dart:io';

import '../podfile/podfile_template.dart';
import 'openstep_plist.dart';

/// One build configuration of the Runner target, for example `Debug-staging`.
class RunnerConfiguration {
  const RunnerConfiguration(this.name, this.deploymentTarget);

  final String name;

  /// `IPHONEOS_DEPLOYMENT_TARGET` or `MACOSX_DEPLOYMENT_TARGET` of this
  /// configuration, or of the project-level configuration with the same name
  /// when the target does not set it. Null when neither sets it.
  final String? deploymentTarget;
}

/// One shared scheme in `Runner.xcodeproj/xcshareddata/xcschemes/`.
class SchemeFile {
  const SchemeFile({required this.name, required this.path, required this.migrated});

  final String name;
  final String path;

  /// Whether the scheme has the pre-action that Flutter's SwiftPM migration
  /// adds. Flutter 3.50.0 tests this by looking for `xcode_backend.sh` (iOS)
  /// or `macos_assemble.sh` (macOS) in the scheme.
  final bool migrated;
}

/// What the tool reads from `<platform>/Runner.xcodeproj`.
class XcodeProject {
  const XcodeProject({required this.pbxprojPath, required this.configurations, required this.schemes});

  final String pbxprojPath;

  /// Null when `project.pbxproj` is missing or cannot be read.
  final List<RunnerConfiguration>? configurations;

  final List<SchemeFile> schemes;
}

String deploymentTargetSetting(ApplePlatform platform) =>
    platform == ApplePlatform.ios ? 'IPHONEOS_DEPLOYMENT_TARGET' : 'MACOSX_DEPLOYMENT_TARGET';

/// Reads `Runner.xcodeproj` under [platformDir] (`ios` or `macos`).
XcodeProject readXcodeProject(Directory platformDir, ApplePlatform platform) {
  final projectDir = Directory('${platformDir.path}/Runner.xcodeproj');
  final pbxproj = File('${projectDir.path}/project.pbxproj');
  List<RunnerConfiguration>? configurations;
  if (pbxproj.existsSync()) {
    try {
      configurations = runnerConfigurations(pbxproj.readAsStringSync(), platform);
    } on FormatException {
      configurations = null;
    }
  }

  final schemeDir = Directory('${projectDir.path}/xcshareddata/xcschemes');
  final marker = platform == ApplePlatform.ios ? 'xcode_backend.sh' : 'macos_assemble.sh';
  final schemes = <SchemeFile>[
    if (schemeDir.existsSync())
      for (final f in schemeDir.listSync().whereType<File>().where((f) => f.path.endsWith('.xcscheme')))
        SchemeFile(
          name: f.uri.pathSegments.last.replaceFirst(RegExp(r'\.xcscheme$'), ''),
          path: f.path,
          migrated: f.readAsStringSync().contains(marker),
        ),
  ]..sort((a, b) => a.name.compareTo(b.name));

  return XcodeProject(pbxprojPath: pbxproj.path, configurations: configurations, schemes: schemes);
}

/// The build configurations of the native target named `Runner`, with their
/// deployment targets. Returns null when the project has no such target.
List<RunnerConfiguration>? runnerConfigurations(String pbxprojSource, ApplePlatform platform) {
  final root = parseOpenStepPlist(pbxprojSource);
  if (root is! Map<String, Object>) throw const FormatException('project.pbxproj is not a dictionary');
  final objects = root['objects'];
  if (objects is! Map<String, Object>) throw const FormatException('project.pbxproj has no objects');

  Map<String, Object>? object(Object? id) {
    final o = id is String ? objects[id] : null;
    return o is Map<String, Object> ? o : null;
  }

  Map<String, String> settingsByName(Object? listId, String key) {
    final list = object(listId);
    final ids = list?['buildConfigurations'];
    final result = <String, String>{};
    if (ids is! List<Object>) return result;
    for (final id in ids) {
      final config = object(id);
      final name = config?['name'];
      final settings = config?['buildSettings'];
      if (name is String && settings is Map<String, Object>) {
        final value = settings[key];
        if (value is String) result[name] = value;
      }
    }
    return result;
  }

  List<String> namesOf(Object? listId) {
    final ids = object(listId)?['buildConfigurations'];
    if (ids is! List<Object>) return const [];
    return [
      for (final id in ids)
        if (object(id)?['name'] case final String name) name,
    ];
  }

  final key = deploymentTargetSetting(platform);
  Map<String, Object>? runner;
  Map<String, Object>? project;
  for (final o in objects.values) {
    if (o is! Map<String, Object>) continue;
    if (o['isa'] == 'PBXNativeTarget' && o['name'] == 'Runner') runner = o;
    if (o['isa'] == 'PBXProject') project = o;
  }
  if (runner == null) return null;

  final targetSettings = settingsByName(runner['buildConfigurationList'], key);
  final projectSettings = settingsByName(project?['buildConfigurationList'], key);
  return [
    for (final name in namesOf(runner['buildConfigurationList']))
      RunnerConfiguration(name, targetSettings[name] ?? projectSettings[name]),
  ];
}
