import 'dart:io';

import '../podfile/podfile_template.dart';
import 'openstep_plist.dart';

/// One build configuration of the Runner target, for example `Debug-staging`.
class RunnerConfiguration {
  const RunnerConfiguration(this.name, this.deploymentTarget);

  final String name;

  /// `IPHONEOS_DEPLOYMENT_TARGET` or `MACOSX_DEPLOYMENT_TARGET` of this
  /// configuration, or of the project-level configuration with the same name
  /// when the target does not set it or sets `$(inherited)`. Null when neither
  /// sets it. It may still be a value the tool cannot compare, such as another
  /// build setting reference; [isNumeric] tells.
  final String? deploymentTarget;

  bool get isNumeric => deploymentTarget != null && RegExp(r'^\d+(\.\d+)*$').hasMatch(deploymentTarget!);
}

/// One shared scheme in `Runner.xcodeproj/xcshareddata/xcschemes/`.
class SchemeFile {
  const SchemeFile({
    required this.name,
    required this.path,
    required this.buildsRunner,
    required this.migrated,
    required this.markerElsewhere,
  });

  final String name;
  final String path;

  /// Whether the scheme builds the Runner target. Flutter's SwiftPM migration
  /// needs the Runner `BuildableReference` in the scheme, so only such a
  /// scheme can be migrated with a Flutter command.
  final bool buildsRunner;

  /// Whether a build pre-action runs `xcode_backend.sh prepare` (iOS) or
  /// `macos_assemble.sh prepare` (macOS), the pre-action Flutter adds.
  final bool migrated;

  /// The script name occurs in the scheme, but not in such a pre-action.
  /// Flutter 3.50.0 counts any occurrence as migrated and then skips the
  /// scheme, so the pre-action will not be added by a Flutter command.
  final bool markerElsewhere;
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
  String? runnerId;
  if (pbxproj.existsSync()) {
    try {
      final source = pbxproj.readAsStringSync();
      configurations = runnerConfigurations(source, platform);
      runnerId = runnerTargetId(source);
    } on FormatException {
      configurations = null;
    }
  }

  final schemeDir = Directory('${projectDir.path}/xcshareddata/xcschemes');
  final schemes = <SchemeFile>[
    if (schemeDir.existsSync())
      for (final f in schemeDir.listSync().whereType<File>().where((f) => f.path.endsWith('.xcscheme')))
        readScheme(
          f.uri.pathSegments.last.replaceFirst(RegExp(r'\.xcscheme$'), ''),
          f.path,
          f.readAsStringSync(),
          platform,
          runnerId: runnerId,
        ),
  ]..sort((a, b) => a.name.compareTo(b.name));

  return XcodeProject(pbxprojPath: pbxproj.path, configurations: configurations, schemes: schemes);
}

/// Reads one scheme. [runnerId] is the Runner target's id in
/// `project.pbxproj`; without it, `BlueprintName = "Runner"` stands in.
SchemeFile readScheme(String name, String path, String content, ApplePlatform platform, {String? runnerId}) {
  final marker = platform == ApplePlatform.ios ? 'xcode_backend.sh' : 'macos_assemble.sh';
  final buildAction = RegExp(r'<BuildAction\b.*?</BuildAction>', dotAll: true).firstMatch(content)?[0] ?? '';
  final preActions = RegExp(r'<PreActions>.*?</PreActions>', dotAll: true).firstMatch(buildAction)?[0] ?? '';
  final scripts = RegExp(r'scriptText\s*=\s*"([^"]*)"').allMatches(preActions).map((m) => m[1]!);
  final migrated = scripts.any((s) => s.contains(marker) && s.contains('prepare'));
  final buildsRunner = runnerId != null
      ? content.contains('BlueprintIdentifier = "$runnerId"')
      : content.contains('BlueprintName = "Runner"');
  return SchemeFile(
    name: name,
    path: path,
    buildsRunner: buildsRunner,
    migrated: migrated,
    markerElsewhere: !migrated && content.contains(marker),
  );
}

/// The id of the native target named `Runner`, or null.
String? runnerTargetId(String pbxprojSource) {
  final root = parseOpenStepPlist(pbxprojSource);
  final objects = root is Map<String, Object> ? root['objects'] : null;
  if (objects is! Map<String, Object>) return null;
  for (final e in objects.entries) {
    final o = e.value;
    if (o is Map<String, Object> && o['isa'] == 'PBXNativeTarget' && o['name'] == 'Runner') return e.key;
  }
  return null;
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
      RunnerConfiguration(
        name,
        targetSettings[name] == null || targetSettings[name] == r'$(inherited)'
            ? projectSettings[name]
            : targetSettings[name],
      ),
  ];
}
