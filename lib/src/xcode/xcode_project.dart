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

/// One shared scheme in `<name>.xcodeproj/xcshareddata/xcschemes/`.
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

/// What the tool reads from `<platform>/<name>.xcodeproj`.
class XcodeProject {
  const XcodeProject({
    required this.pbxprojPath,
    required this.configurations,
    required this.schemes,
    this.name = 'Runner',
    this.hasRunnerTarget,
    this.appTargetName = 'Runner',
  });

  /// The project name, the `.xcodeproj` basename: `Runner` unless renamed.
  final String name;

  /// The name of the app target that [configurations] come from: `Runner`
  /// unless the target with the template id has another name.
  final String appTargetName;

  final String pbxprojPath;

  /// Null when `project.pbxproj` is missing or cannot be read.
  final List<RunnerConfiguration>? configurations;

  final List<SchemeFile> schemes;

  /// Whether `project.pbxproj` has a native target with the template id that
  /// Flutter's SwiftPM migration looks for; null when it cannot be read.
  final bool? hasRunnerTarget;
}

String deploymentTargetSetting(ApplePlatform platform) =>
    platform == ApplePlatform.ios ? 'IPHONEOS_DEPLOYMENT_TARGET' : 'MACOSX_DEPLOYMENT_TARGET';

/// The id of the app target in Flutter's project template. Flutter's SwiftPM
/// migration finds the app target, and its `BuildableReference` in a scheme,
/// by this id, not by name.
String flutterRunnerTargetId(ApplePlatform platform) =>
    platform == ApplePlatform.ios ? '97C146ED1CF9000F007C117D' : '33CC10EC2044A3C60003C045';

/// The names of the entries in [platformDir] that Flutter can take as the
/// app's project: every entry, file or directory, whose name ends in
/// `.xcodeproj` and does not start with `.`, sorted. Flutter takes the first
/// one it lists, so with more than one the project it uses is not known.
List<String> xcodeProjectNames(Directory platformDir) {
  if (!platformDir.existsSync()) return const [];
  return [
    for (final e in platformDir.listSync())
      if (e.uri.pathSegments.where((s) => s.isNotEmpty).last case final base
          when base.endsWith('.xcodeproj') && !base.startsWith('.'))
        base.substring(0, base.length - '.xcodeproj'.length),
  ]..sort();
}

/// Reads `<name>.xcodeproj` under [platformDir] (`ios` or `macos`).
XcodeProject readXcodeProject(Directory platformDir, ApplePlatform platform, {String name = 'Runner'}) {
  final projectDir = Directory('${platformDir.path}/$name.xcodeproj');
  final pbxproj = File('${projectDir.path}/project.pbxproj');
  List<RunnerConfiguration>? configurations;
  bool? hasRunnerTarget;
  var appTargetName = 'Runner';
  if (pbxproj.existsSync()) {
    try {
      final source = pbxproj.readAsStringSync();
      configurations = runnerConfigurations(source, platform, projectRoot: platformDir.path);
      hasRunnerTarget = hasFlutterRunnerTarget(source, platform);
      appTargetName = flutterAppTargetName(source, platform);
    } on FormatException {
      configurations = null;
    }
  }
  // Flutter matches a scheme's BuildableReference with the template id only.
  final runnerId = flutterRunnerTargetId(platform);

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

  return XcodeProject(
    name: name,
    pbxprojPath: pbxproj.path,
    configurations: configurations,
    schemes: schemes,
    hasRunnerTarget: hasRunnerTarget,
    appTargetName: appTargetName,
  );
}

/// Reads one scheme. [runnerId] is the Runner target's id in
/// `project.pbxproj`; without it, `BlueprintName = "Runner"` stands in.
SchemeFile readScheme(String name, String path, String content, ApplePlatform platform, {String? runnerId}) {
  final marker = platform == ApplePlatform.ios ? 'xcode_backend.sh' : 'macos_assemble.sh';
  // An XML parser, as Flutter uses, does not see commented-out elements.
  final elements = content.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
  final buildAction = RegExp(r'<BuildAction\b.*?</BuildAction>', dotAll: true).firstMatch(elements)?[0] ?? '';
  final preActions = RegExp(r'<PreActions>.*?</PreActions>', dotAll: true).firstMatch(buildAction)?[0] ?? '';
  final scripts = _startTags(preActions, 'ActionContent').map((a) => a['scriptText']).whereType<String>();
  final migrated = scripts.any((s) => s.split('\n').any((line) => _isPrepareCall(line, marker)));
  // Flutter's migration looks for a BuildableReference with the Runner id
  // anywhere in the scheme, so this does too.
  final references = _startTags(elements, 'BuildableReference');
  final buildsRunner =
      references.any((a) => runnerId != null ? a['BlueprintIdentifier'] == runnerId : a['BlueprintName'] == 'Runner');
  return SchemeFile(
    name: name,
    path: path,
    buildsRunner: buildsRunner,
    migrated: migrated,
    markerElsewhere: !migrated && content.contains(marker),
  );
}

/// The attributes of each `<name ...>` start tag in [xml], with values
/// decoded. Attributes are read one after another, so text inside a value is
/// never read as another attribute. XML allows a value in double or single
/// quotes.
List<Map<String, String>> _startTags(String xml, String name) {
  final attribute = RegExp('\\s*([A-Za-z_][\\w:.-]*)\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')');
  final tags = <Map<String, String>>[];
  for (final start in RegExp('<${RegExp.escape(name)}(?=[\\s/>])').allMatches(xml)) {
    final attributes = <String, String>{};
    var i = start.end;
    while (true) {
      final m = attribute.matchAsPrefix(xml, i);
      if (m == null) break;
      attributes[m[1]!] = _decodeXml(m[2] ?? m[3]!);
      i = m.end;
    }
    tags.add(attributes);
  }
  return tags;
}

/// Whether a command on one line of a shell script runs [marker] with
/// `prepare`, in the forms that Flutter writes:
/// `"$FLUTTER_ROOT/.../xcode_backend.sh" prepare`,
/// `"$FLUTTER_ROOT"/.../macos_assemble.sh prepare`, or either after
/// `/bin/sh` and after variable assignments such as `ONLY_ACTIVE_ARCH=NO`.
/// Any other command, such as `echo ... prepare`, or a comment does not count.
bool _isPrepareCall(String line, String marker) {
  for (final command in _shellCommands(line)) {
    final rest = command.skipWhile((w) => w.assignment).toList();
    // An assignment this reader cannot follow hides where the command starts,
    // and where later commands on the line start, so the line is not read.
    if (rest.isNotEmpty && rest.first.unreadable) return false;
    final words = rest.map((w) => w.text).toList();
    if (words.isNotEmpty && const {'sh', 'bash', 'zsh', '/bin/sh', '/bin/bash', '/bin/zsh'}.contains(words.first)) {
      words.removeAt(0);
    }
    if (words.length >= 2 && (words[0] == marker || words[0].endsWith('/$marker')) && words[1] == 'prepare') {
      return true;
    }
  }
  return false;
}

/// A word that starts like a shell variable assignment: a name and `=`
/// outside quotes. `"FOO=1"` is a command name.
final _assignmentStart = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=');

/// The assignments this reader skips, by the shape of the whole word as
/// written: a plain value (`ONLY_ACTIVE_ARCH=NO`) or one double-quoted value
/// with no quote, backtick, backslash or separator inside
/// (`ARCHS="${ARCHS_STANDARD:-$ARCHS}"`). Any other assignment is unreadable,
/// because the reader does not model where its value ends, so a scheme with
/// one needs a check instead of counting as migrated.
final _simpleAssignment = RegExp('^[A-Za-z_][A-Za-z0-9_]*=([A-Za-z0-9_./:@%+,-]*|"[^"\'`\\\\;&|]*")\$');

/// The commands on a shell line, split at unquoted `;`, `&` and `|` and ended
/// by an unquoted `#` at the start of a word. Each command is its words, with
/// quotes removed. Variables are not expanded.
List<List<({String text, bool assignment, bool unreadable})>> _shellCommands(String line) {
  final commands = <List<({String text, bool assignment, bool unreadable})>>[[]];
  final word = StringBuffer();
  var inWord = false;
  // Where the word starts in [line], to read its shape as written.
  var start = 0;
  String? quote;
  void endWord(int end) {
    if (inWord) {
      final raw = line.substring(start, end);
      final simple = _simpleAssignment.hasMatch(raw);
      commands.last.add((
        text: word.toString(),
        assignment: simple,
        unreadable: !simple && _assignmentStart.hasMatch(raw),
      ));
    }
    word.clear();
    inWord = false;
  }

  void beginWord(int i) {
    if (!inWord) start = i;
    inWord = true;
  }

  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        word.write(ch);
      }
    } else if (ch == r'\' && i + 1 < line.length) {
      // Outside quotes a backslash makes the next character literal, so an
      // escaped space or `;` neither ends a word nor a command.
      beginWord(i);
      word.write(line[++i]);
    } else if (ch == '"' || ch == "'") {
      beginWord(i);
      quote = ch;
    } else if (ch == ' ' || ch == '\t') {
      endWord(i);
    } else if (ch == '#' && !inWord) {
      break;
    } else if (ch == ';' || ch == '&' || ch == '|') {
      endWord(i);
      commands.add([]);
    } else {
      beginWord(i);
      word.write(ch);
    }
  }
  endWord(line.length);
  return commands;
}

String _decodeXml(String text) => text
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#10;', '\n')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

/// Whether the project has a native target with [flutterRunnerTargetId].
bool hasFlutterRunnerTarget(String pbxprojSource, ApplePlatform platform) {
  final root = parseOpenStepPlist(pbxprojSource);
  final objects = root is Map<String, Object> ? root['objects'] : null;
  final target = objects is Map<String, Object> ? objects[flutterRunnerTargetId(platform)] : null;
  return target is Map<String, Object> && target['isa'] == 'PBXNativeTarget';
}

/// The name of the app target, chosen as [runnerConfigurations] chooses it:
/// the name of the native target with [flutterRunnerTargetId], or `Runner`
/// when there is none or it has no name.
String flutterAppTargetName(String pbxprojSource, ApplePlatform platform) {
  final root = parseOpenStepPlist(pbxprojSource);
  final objects = root is Map<String, Object> ? root['objects'] : null;
  final target = objects is Map<String, Object> ? objects[flutterRunnerTargetId(platform)] : null;
  final name = target is Map<String, Object> && target['isa'] == 'PBXNativeTarget' ? target['name'] : null;
  return name is String && name.isNotEmpty ? name : 'Runner';
}

/// The build configurations of the app target, with their deployment targets.
/// The app target is the native target with [flutterRunnerTargetId], whatever
/// its name; without one, the native target named `Runner`. Returns null when
/// the project has neither.
///
/// A value is looked up as Xcode resolves it: the target's build settings,
/// then the target's base `.xcconfig` (with its `#include` files), then the
/// project's build settings, then the project's base `.xcconfig`. A level that
/// says `$(inherited)` passes to the next. The `.xcconfig` levels are read only
/// when [projectRoot] (the `ios` or `macos` directory) is given; a missing
/// `.xcconfig` file makes the value unknown rather than skipping the level.
List<RunnerConfiguration>? runnerConfigurations(String pbxprojSource, ApplePlatform platform, {String? projectRoot}) {
  final root = parseOpenStepPlist(pbxprojSource);
  if (root is! Map<String, Object>) throw const FormatException('project.pbxproj is not a dictionary');
  final objects = root['objects'];
  if (objects is! Map<String, Object>) throw const FormatException('project.pbxproj has no objects');

  Map<String, Object>? object(Object? id) {
    final o = id is String ? objects[id] : null;
    return o is Map<String, Object> ? o : null;
  }

  // Parent group of every object, to build a file reference's path.
  final parent = <String, String>{};
  for (final e in objects.entries) {
    final o = e.value;
    if (o is Map<String, Object> && o['isa'] == 'PBXGroup' && o['children'] is List<Object>) {
      for (final child in o['children']! as List<Object>) {
        if (child is String) parent[child] = e.key;
      }
    }
  }

  /// The path of a file reference relative to [projectRoot], or null when
  /// the tool cannot place it.
  String? filePath(Object? id) {
    final ref = object(id);
    if (ref == null || id is! String) return null;
    final parts = <String>[];
    String? current = id;
    while (current != null) {
      final o = object(current);
      if (o == null) return null;
      final path = o['path'];
      final tree = o['sourceTree'];
      if (path is String) parts.insert(0, path);
      if (tree == 'SOURCE_ROOT' || (path is String && path.startsWith('/'))) break;
      if (tree != '<group>') return null;
      current = parent[current];
    }
    return parts.join('/');
  }

  final key = deploymentTargetSetting(platform);
  const unknown = Object();

  /// The value of [key] in an `.xcconfig` and its includes: a String, null
  /// when no line sets it, or [unknown] when a file cannot be read.
  /// [path] is relative to [projectRoot] or absolute.
  Object? fromXcconfig(String path, int depth) {
    if (projectRoot == null) return null;
    if (depth > 8) return unknown;
    File fileAt(String p) => File(p.startsWith('/') ? p : '$projectRoot/$p');
    final file = fileAt(path);
    if (!file.existsSync()) return unknown;
    // The directory of [path] with its trailing `/`: `Flutter/` or `/` for a
    // file at the root.
    final dir = path.substring(0, path.lastIndexOf('/') + 1);
    final List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } on FileSystemException {
      return unknown;
    }
    Object? value;
    for (final raw in lines) {
      final line = raw.split('//').first.trim();
      final include = RegExp(r'^#include(\?)?\s+"([^"]+)"').firstMatch(line);
      if (include != null) {
        final target = include[2]!;
        // An include path is relative to the including file, unless absolute.
        final included = target.startsWith('/') ? target : '$dir$target';
        final optional = include[1] != null;
        if (optional && !fileAt(included).existsSync()) continue;
        final fromInclude = fromXcconfig(included, depth + 1);
        // Once unknown, the value stays unknown: a later plain assignment
        // does not undo a conditional one, which still applies to some builds.
        if (fromInclude != null && !identical(value, unknown)) value = fromInclude;
        continue;
      }
      final assignment = RegExp('^${RegExp.escape(key)}((?:\\[[^\\]]*\\])+)?\\s*=\\s*(.*)\$').firstMatch(line);
      if (assignment != null && !identical(value, unknown)) {
        // A conditional setting (`KEY[sdk=...]`) applies to some builds only.
        value = assignment[1] != null ? unknown : assignment[2]!.trim();
      }
    }
    return value;
  }

  /// The levels of one configuration list, by configuration name: build
  /// settings first, then the base `.xcconfig`.
  Map<String, List<Object?>> levelsByName(Object? listId) {
    final ids = object(listId)?['buildConfigurations'];
    final result = <String, List<Object?>>{};
    if (ids is! List<Object>) return result;
    for (final id in ids) {
      final config = object(id);
      final name = config?['name'];
      if (name is! String) continue;
      final settings = config?['buildSettings'];
      // A conditional setting (`KEY[sdk=...]`) applies to some builds only, so
      // the level's value is unknown when one exists.
      final conditional = settings is Map<String, Object> && settings.keys.any((k) => k.startsWith('$key['));
      final own = conditional ? unknown : (settings is Map<String, Object> ? settings[key] : null);
      final base = config?['baseConfigurationReference'];
      Object? xcconfig;
      if (base != null) {
        final path = filePath(base);
        xcconfig = path == null ? unknown : fromXcconfig(path, 0);
      }
      result[name] = [identical(own, unknown) ? unknown : (own is String ? own : null), xcconfig];
    }
    return result;
  }

  final byId = object(flutterRunnerTargetId(platform));
  Map<String, Object>? runner = byId?['isa'] == 'PBXNativeTarget' ? byId : null;
  Map<String, Object>? project;
  for (final o in objects.values) {
    if (o is! Map<String, Object>) continue;
    if (o['isa'] == 'PBXNativeTarget' && o['name'] == 'Runner') runner ??= o;
    if (o['isa'] == 'PBXProject') project = o;
  }
  if (runner == null) return null;

  final targetLevels = levelsByName(runner['buildConfigurationList']);
  final projectLevels = levelsByName(project?['buildConfigurationList']);
  final names = targetLevels.keys.toList();
  return [
    for (final name in names)
      RunnerConfiguration(name, _resolve([...targetLevels[name]!, ...?projectLevels[name]], unknown)),
  ];
}

/// The first level that sets a value other than `$(inherited)`. An unknown
/// level gives a value that no version comparison accepts.
String? _resolve(List<Object?> levels, Object unknown) {
  for (final level in levels) {
    if (identical(level, unknown)) return 'unknown';
    if (level is String && level != r'$(inherited)') return level;
  }
  return null;
}
