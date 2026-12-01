import '../podfile/podfile_template.dart';
import '../podfile/template_match.dart';
import '../xcode/xcode_project.dart';
import 'appsflyer.dart';
import 'finding.dart';
import 'firebase_analytics.dart';
import 'geolocator.dart';
import 'permission_handler.dart';
import 'pubspec_lock.dart';

/// Turns the lines of a `Podfile` that its closest template lacks into
/// findings, one per group of adjacent lines with the same rule. With
/// [permissionHandler], an iOS group of preprocessor macros that has
/// permission_handler macros gets the rule of permission_handler.dart; with
/// [geolocator], the `pubspec.lock` entry of geolocator_apple, one that has
/// the geolocator macro and no permission_handler macro gets the rule of
/// geolocator.dart.
List<Finding> podfileFindings({
  required String file,
  required ApplePlatform platform,
  required TemplateMatch match,
  required XcodeProject project,
  PermissionHandlerSetup? permissionHandler,
  LockedPackage? geolocator,
  LockedPackage? firebaseAnalytics,
  LockedPackage? appsFlyer,
}) {
  final changed = match.changed.toList();
  final blanks = {
    for (final l in match.lines)
      if (l.origin == LineOrigin.blank) l.line.number,
  };
  bool adjacent(MatchedLine a, MatchedLine b) {
    for (var n = a.line.number + 1; n < b.line.number; n++) {
      if (!blanks.contains(n)) return false;
    }
    return true;
  }

  final keys = _classify(changed, adjacent, _flutterTargets(project.appTargetName));
  final groups = _group(changed, keys);
  final podfileMacros = [
    for (final g in groups)
      if (g.key == 'preprocessor') ..._macros(g),
  ];
  final geolocatorMacros = [
    for (final g in groups)
      if (g.key == 'preprocessor' && _forGeolocator(g)) ..._macros(g),
  ];
  final strictModeEnabled =
      groups.any((g) => g.key == 'global:$appsFlyerStrictModeGlobal') ? _strictModeEnabled(changed) : null;
  return [
    for (final g in groups)
      _finding(g,
          file: file,
          platform: platform,
          project: project,
          permissionHandler: permissionHandler,
          geolocator: geolocator,
          firebaseAnalytics: firebaseAnalytics,
          appsFlyer: appsFlyer,
          strictModeEnabled: strictModeEnabled,
          podfileMacros: podfileMacros,
          geolocatorMacros: geolocatorMacros),
  ];
}

/// The macros (`NAME=VALUE` or `NAME`) in the code of [g], without comments.
///
/// A macro may have no value, such as `'MY_FEATURE'`; the name of a build
/// setting, such as in `build_settings['GCC_PREPROCESSOR_DEFINITIONS']`, is not
/// a macro.
List<String> _macros(_Group g) => [
      for (final m in g.lines)
        for (final match in RegExp(r'''['"]([A-Z][A-Z0-9_]*(?:=[^'"]*)?)['"]''')
            .allMatches(m.line.code.replaceAll(RegExp(r'''build_settings\[\s*['"][^'"]*['"]\s*\]'''), '')))
          match[1]!,
    ];

class _Group {
  _Group(this.key);

  final String key;
  final List<MatchedLine> lines = [];
}

final _platformLine = RegExp(r'''^platform\s+:(ios|osx)\s*,\s*['"]([0-9.]+)['"]''');
final _targetLine = RegExp(r'''^target\s+['"]([^'"]+)['"]\s+do\b''');

/// CocoaPods settings inside a target block that only change how CocoaPods
/// builds it, plus the closing `end`.
final _knownTargetSetting = RegExp(r'^(end|use_frameworks!.*|use_modular_headers!|inherit!\s+:\w+|platform\s+:\w+.*)$');

/// `pod 'Name'` or `pod('Name')`; group 1 is the pod name.
final _podLine = RegExp(r'''^pod\s*\(?\s*['"]([^'"]+)['"]''');
final _configMapLine = RegExp(r'''^['"][^'"]+['"]\s*=>\s*:(debug|release)\s*,?$''');

/// A call that only opens a block, such as `target.build_configurations.each do |config|`.
final _wrapperLine = RegExp(r'^[\w.]+\s+do(\s*\|[^|]*\|)?$');

// Only literal assignments count. A condition or computed expression may
// leave the global undefined.
final _globalAssignment = RegExp(r'''^\$(\w+)\s*=\s*(true|false|nil|\d+|'[^']*'|"[^"]*")$''');

/// The name of a Podfile global that a rule reads, or null for other code.
String? _knownGlobal(String code) {
  final name = _globalAssignment.firstMatch(code)?[1];
  return const {appsFlyerPurchaseConnectorGlobal, appsFlyerStrictModeGlobal, firebaseAnalyticsGlobal}.contains(name)
      ? name
      : null;
}

final _strictModeReference = RegExp(r'\$' + appsFlyerStrictModeGlobal + r'\b');

/// Inspect other references that may change the effective Strict setting.
bool? _strictModeEnabled(List<MatchedLine> changed) {
  final values = <bool>{};
  for (final m in changed) {
    final line = m.line;
    if (!_strictModeReference.hasMatch(line.code)) continue;
    final assignment = _globalAssignment.firstMatch(line.code);
    if (assignment == null || assignment[1] != appsFlyerStrictModeGlobal || line.blocks.isNotEmpty) return null;
    values.add(assignment[2] != 'false' && assignment[2] != 'nil');
  }
  return values.length == 1 ? values.single : null;
}

bool _isCloser(String trimmed) => const {'end', ']', '}', ')'}.contains(trimmed);

/// A condition that only selects a pod target, such as
/// `if target.name == "geolocator_apple"` in the README of geolocator.
final _targetGuardLine = RegExp(r'''^(if|unless)\s+target\.name\s*==\s*['"][^'"]+['"]\s*(#.*)?$''');

bool _isOpener(String trimmed) =>
    (_wrapperLine.hasMatch(trimmed) && !trimmed.startsWith('post_install')) || _targetGuardLine.hasMatch(trimmed);

/// Assigns a rule key to each changed line. Comments and structure lines get
/// the key of the code they belong to: a closer (`end`, `]`) the code right
/// above it, an opener (`x.each do |y|`) the code right below it.
Map<int, String> _classify(
  List<MatchedLine> changed,
  bool Function(MatchedLine, MatchedLine) adjacent,
  Set<String> flutterTargets,
) {
  final keys = <int, String>{};
  String? openList;
  // The blocks around the line that started an xcodeproj script. The script
  // ends at `.save` or when a line leaves those blocks.
  List<String>? scriptBlocks;
  final extraTargets = <String>{};

  for (final m in changed) {
    final line = m.line;
    final t = line.trimmed;
    String key;

    final targets = line.blocks.map(_targetName).whereType<String>().toList();
    final enclosingExtra = targets.where(extraTargets.contains).toList();
    if (scriptBlocks != null && !_within(line.blocks, scriptBlocks)) scriptBlocks = null;

    if (openList != null) {
      key = openList;
      if (t.startsWith(']')) openList = null;
    } else if (scriptBlocks != null) {
      key = 'xcodeproj-script';
      if (t.contains('.save')) scriptBlocks = null;
    } else if (_targetLine.firstMatch(t) case final match? when !flutterTargets.contains(match[1])) {
      // Checked before the enclosing target, so that a target nested in an
      // extension target gets its own pods.
      extraTargets.add(match[1]!);
      key = 'target:${match[1]}';
    } else if (enclosingExtra.isNotEmpty) {
      // The `end` of a nested block is read outside that block; as a closer
      // it takes the key of the code above it, which is inside the block.
      key = _isCloser(t) ? 'closer' : 'target:${enclosingExtra.last}';
    } else if (line.isComment) {
      key = 'comment';
    } else if (_knownGlobal(line.code) case final name? when line.blocks.isEmpty) {
      key = 'global:$name';
    } else if (_platformLine.hasMatch(t)) {
      key = 'platform';
    } else if (t == 'use_modular_headers!') {
      key = 'modular-headers';
    } else if (t.startsWith('source ')) {
      key = 'specs-source';
    } else if (line.blocks.any((b) => b.startsWith('project ')) && _configMapLine.hasMatch(t)) {
      key = 'build-configurations';
    } else if (t.contains('GCC_PREPROCESSOR_DEFINITIONS')) {
      key = 'preprocessor';
      if (t.endsWith('[')) openList = key;
    } else if (t.contains('DEPLOYMENT_TARGET')) {
      key = 'deployment-floor';
    } else if (t.contains("require 'xcodeproj'") || t.contains('Xcodeproj::')) {
      key = 'xcodeproj-script';
      // A script runs in a `pre_install` or `post_install` hook. Elsewhere,
      // such as at the top level or in a target block, the line is one line
      // and code after it is not part of a script.
      final inHook = line.blocks.any((b) => b.startsWith('post_install') || b.startsWith('pre_install'));
      if (inHook && !t.contains('.save')) scriptBlocks = line.blocks;
    } else if (_podLine.hasMatch(t) && targets.isNotEmpty && flutterTargets.contains(targets.last)) {
      // The innermost target block gets the pod: a pod in the RunnerTests
      // block inside the Runner block is for RunnerTests.
      key = 'target:${targets.last}';
    } else if (_isCloser(t)) {
      key = 'closer';
    } else if (_isOpener(t)) {
      key = 'opener';
    } else {
      key = m.origin == LineOrigin.drift ? 'drift' : 'unknown';
    }
    keys[line.number] = key;
  }

  bool isCode(String key) => !const {'comment', 'closer', 'opener'}.contains(key);

  // Openers and comments take the key of the code right below them. Walking
  // upwards lets a comment above an opener reach the code below both.
  for (var i = changed.length - 1; i >= 0; i--) {
    final n = changed[i].line.number;
    final key = keys[n]!;
    if ((key == 'opener' || key == 'comment') && i + 1 < changed.length && adjacent(changed[i], changed[i + 1])) {
      final next = keys[changed[i + 1].line.number]!;
      if (isCode(next)) keys[n] = next;
    }
  }
  // Closers take the key of the code right above them.
  for (var i = 1; i < changed.length; i++) {
    final n = changed[i].line.number;
    if (keys[n] != 'closer') continue;
    final previous = keys[changed[i - 1].line.number]!;
    if (adjacent(changed[i - 1], changed[i]) && isCode(previous)) keys[n] = previous;
  }
  return keys;
}

/// The targets of Flutter's template: the app target and its test target. The
/// test target keeps the name `RunnerTests` when only the app target is renamed.
Set<String> _flutterTargets(String appTarget) => {appTarget, '${appTarget}Tests', 'RunnerTests'};

/// Whether [blocks] is [outer] or lies inside it.
bool _within(List<String> blocks, List<String> outer) {
  if (blocks.length < outer.length) return false;
  for (var i = 0; i < outer.length; i++) {
    if (blocks[i] != outer[i]) return false;
  }
  return true;
}

String? _targetName(String blockHeader) => RegExp(r'''^target\s+['"]([^'"]+)['"]''').firstMatch(blockHeader)?[1];

List<_Group> _group(List<MatchedLine> changed, Map<int, String> keys) {
  final groups = <_Group>[];
  // A comment takes the guard of the code below it, as it takes its key.
  final guards = <int, String?>{};
  String? below;
  for (final m in changed.reversed) {
    if (!m.line.isComment) below = _guardOf(m);
    guards[m.line.number] = below;
  }
  for (final m in changed) {
    final key = keys[m.line.number]!;
    // A lone `end` or `x.each do` with no code next to it belongs to code
    // that the closest template has; it adds nothing to report.
    if (key == 'closer' || key == 'opener') continue;
    final last = groups.isEmpty ? null : groups.last;
    // Each platform declaration is its own finding: a global one and one in a
    // target block can set different versions.
    // A comment takes the key of the code below it, so a platform-keyed line
    // after a declaration belongs to the next declaration.
    final secondPlatform =
        key == 'platform' && last != null && last.lines.any((l) => _platformLine.hasMatch(l.line.trimmed));
    final sameRun = last != null &&
        last.key == key &&
        !secondPlatform &&
        _sameRun(last.lines.last, m, keys, changed) &&
        (key != 'preprocessor' || _sameGuard(last, m, guards));
    if (sameRun) {
      last.lines.add(m);
    } else {
      groups.add(_Group(key)..lines.add(m));
    }
  }
  return groups;
}

/// The innermost `if target.name == ...` block of [m], or the guard that
/// [m] opens: macros for different pod targets are different findings.
String? _guardOf(MatchedLine m) {
  if (_targetGuardLine.hasMatch(m.line.trimmed)) return m.line.code;
  for (final b in m.line.blocks.reversed) {
    if (_targetGuardLine.hasMatch(b)) return b;
  }
  return null;
}

/// Whether the macros of [g] reach geolocator_apple in a form that the
/// geolocator rule reads: a list for every pod target, or a list in the
/// `if target.name == "geolocator_apple"` block of its README, with the guard
/// line in [g]. Other guards and `else` branches keep the general finding.
bool _forGeolocator(_Group g) {
  final code = [
    for (final l in g.lines)
      if (!_isCloser(l.line.trimmed) && !l.line.isComment) l,
  ];
  if (code.isEmpty) return false;
  // Every condition around or on the lines: only the README guard is read.
  final conditional = RegExp(r'^(if|unless|elsif|else|case|when)\b|\s(if|unless)\s');
  final conditions = {
    for (final l in code) ...[
      for (final b in l.line.blocks)
        if (conditional.hasMatch(b)) b,
      if (conditional.hasMatch(l.line.code)) l.line.code,
    ],
  };
  if (conditions.isEmpty) return true;
  if (conditions.length > 1) return false;
  final guard = conditions.single;
  return RegExp(r'''^if\s+target\.name\s*==\s*['"]geolocator_apple['"]$''').hasMatch(guard) &&
      code.any((l) => l.line.code == guard);
}

/// Whether [m] has the guard of the last line of [g] that is not a closer. A
/// closer, such as the `end` of a guard, stays with the lines above it.
bool _sameGuard(_Group g, MatchedLine m, Map<int, String?> guards) {
  if (_isCloser(m.line.trimmed)) return true;
  final code = g.lines.lastWhere((l) => !_isCloser(l.line.trimmed), orElse: () => g.lines.last);
  return guards[code.line.number] == guards[m.line.number];
}

/// Lines with the same key belong to one finding when no differently keyed
/// changed line lies between them.
bool _sameRun(MatchedLine a, MatchedLine b, Map<int, String> keys, List<MatchedLine> changed) {
  final key = keys[a.line.number];
  for (final m in changed) {
    if (m.line.number > a.line.number && m.line.number < b.line.number && keys[m.line.number] != key) {
      return false;
    }
  }
  return true;
}

Finding _finding(
  _Group g, {
  required String file,
  required ApplePlatform platform,
  required XcodeProject project,
  PermissionHandlerSetup? permissionHandler,
  LockedPackage? geolocator,
  LockedPackage? firebaseAnalytics,
  LockedPackage? appsFlyer,
  bool? strictModeEnabled,
  List<String> podfileMacros = const [],
  List<String> geolocatorMacros = const [],
}) {
  final lines = [for (final m in g.lines) m.line.number];
  final codeLines = [
    for (final m in g.lines)
      if (!m.line.isComment) m.line.trimmed,
  ];
  final configOnly =
      platform == ApplePlatform.ios ? 'flutter build ios --config-only' : 'flutter build macos --config-only';
  final regenerate = platform == ApplePlatform.ios ? 'regenerate-ios-config' : 'regenerate-macos-config';

  if (g.key.startsWith('target:')) {
    final target = g.key.substring('target:'.length);
    final pods = [
      for (final l in codeLines)
        if (_podLine.firstMatch(l) case final m?) m[1]!,
    ];
    // Lines that are neither a pod nor a known CocoaPods target setting, for
    // example `script_phase` or plain Ruby: the tool cannot say what they do.
    final unknown = [
      for (final l in codeLines)
        if (!_podLine.hasMatch(l) && !_targetLine.hasMatch(l) && !_knownTargetSetting.hasMatch(l)) l,
    ];
    // A target nested in another target can get the pods of the outer one,
    // which this tool does not resolve.
    // The outer target is read from the block's own declaration, which can
    // follow a comment in the group. A group that continues the outer block
    // after a nested one has no declaration and is not a nested target. The
    // tool does not resolve `inherit!`, so every nested target needs a check.
    final declaration = g.lines.map((m) => m.line).where((l) => _targetLine.firstMatch(l.trimmed)?[1] == target);
    final outer = declaration.firstOrNull?.blocks.map(_targetName).whereType<String>().lastOrNull;
    final inherits = outer == null
        ? ''
        : " A nested target can also get the pods of target '$outer' from CocoaPods; the tool does not resolve "
            'that, so find out which pods it uses before you remove CocoaPods.';
    if (pods.isEmpty && outer != null) {
      return Finding(
        rule: 'podfile-nested-target',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: "Target '$target' is nested in target '$outer'",
        detail: "This block adds no pod of its own, but a nested target can get the pods of target '$outer' from "
            'CocoaPods. The tool does not resolve that. Find out which pods it uses before you remove CocoaPods.'
            '${unknown.isEmpty ? '' : ' The block also has code that no rule of this tool knows, which stops running '
                'too; find out what it does: ${unknown.join('; ')}.'}',
        sources: const ['manual-podfile-edits'],
      );
    }
    if (pods.isEmpty && unknown.isNotEmpty) {
      return Finding(
        rule: 'podfile-target-unknown',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: "Hand edit in the CocoaPods block of target '$target'",
        detail: "This block adds no pod but has code that no rule of this tool knows: ${unknown.join('; ')}. It stops "
            'running when CocoaPods is removed. Find out what it does before you remove CocoaPods.',
        sources: const ['manual-podfile-edits'],
      );
    }
    if (pods.isEmpty) {
      return Finding(
        rule: 'podfile-target-settings',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: "CocoaPods settings for target '$target'",
        detail: "This block sets how CocoaPods builds target '$target' and adds no pod. It goes away with the Podfile.",
        sources: const ['manual-podfile-edits'],
      );
    }
    return Finding(
      rule: 'podfile-target-pods',
      file: file,
      lines: lines,
      verdict: Verdict.affected,
      title: "Pods that only CocoaPods gives to target '$target': ${pods.join(', ')}",
      detail:
          "Target '$target' gets ${pods.length == 1 ? 'this pod' : 'these pods'} from CocoaPods, not from a Flutter "
          'plugin. After CocoaPods is removed, nothing provides ${pods.length == 1 ? 'it' : 'them'}.'
          '${unknown.isEmpty ? '' : ' The block also has code that no rule of this tool knows, which stops running '
              'too; find out what it does: ${unknown.join('; ')}.'}'
          '$inherits',
      action: "In Xcode, add a Swift package that provides each pod to target '$target': select the target, open the "
          'General tab, and under Frameworks, Libraries, and Embedded Content click + > Add Other > Add Package '
          'Dependency. This tool does not know which Swift package provides a pod; the pod\'s own documentation does.',
      verification: "After CocoaPods is removed, target '$target' builds and the code that uses "
          '${pods.length == 1 ? 'the pod' : 'the pods'} still links.',
      sources: const ['manual-podfile-edits', 'add-package-to-target'],
    );
  }

  switch (g.key) {
    case 'platform':
      return _platformFinding(g,
          file: file, platform: platform, project: project, configOnly: configOnly, regenerate: regenerate);
    case 'modular-headers':
      return Finding(
        rule: 'podfile-modular-headers',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: 'use_modular_headers!',
        detail: 'This tells CocoaPods to build pods with modular headers. It has no effect outside CocoaPods and goes '
            'away with the Podfile.',
        sources: const ['modular-headers'],
      );
    case 'specs-source':
      return Finding(
        rule: 'podfile-specs-source',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: 'CocoaPods spec repository',
        detail: 'This line names where CocoaPods looks up pods. It goes away with the Podfile.',
        sources: const ['specs-source'],
      );
    case 'build-configurations':
      final names = [
        for (final l in codeLines)
          if (RegExp(r'''^['"]([^'"]+)['"]''').firstMatch(l) case final m?) m[1]!,
      ];
      return Finding(
        rule: 'podfile-build-configurations',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: 'Build configurations mapped for CocoaPods: ${names.join(', ')}',
        detail: 'This map tells CocoaPods whether each custom build configuration builds pods like Debug or like '
            'Release. It goes away with the Podfile. The flavors behind these configurations still need their '
            'schemes migrated; see the scheme findings.',
        sources: const ['build-configuration-presets', 'migration-reads-one-scheme'],
      );
    case 'deployment-floor':
      return Finding(
        rule: 'podfile-pod-deployment-target',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: 'post_install raises the deployment target of pods',
        detail: 'This code runs on every pod install and changes the deployment target of each pod. It stops running '
            'with CocoaPods, and Swift packages are not affected by it. If a Swift package needs a higher OS version '
            'than the app, Xcode stops with an error like the quoted one, and the fix is to raise the Minimum '
            'Deployments of the app target.',
        verification: 'After CocoaPods is removed, the build log has no "requires minimum platform version" error. '
            'If it has one, raise Minimum Deployments of the ${project.appTargetName} target and run `$configOnly`.',
        sources: ['higher-os-version-error', 'raise-minimum-deployments', regenerate],
      );
    case 'preprocessor':
      final macros = _macros(g);
      // permission_handler_apple is an iOS package, so a macOS Podfile keeps
      // the general finding.
      if (permissionHandler != null && platform == ApplePlatform.ios && macros.any(isPermissionHandlerMacro)) {
        return permissionHandlerFinding(
            file: file, lines: lines, macros: macros, setup: permissionHandler, podfileMacros: podfileMacros);
      }
      // The README of geolocator gives the macro for iOS only.
      if (geolocator != null && platform == ApplePlatform.ios && _forGeolocator(g) && macros.any(isGeolocatorMacro)) {
        return geolocatorFinding(
            file: file, lines: lines, macros: macros, lock: geolocator, podfileMacros: geolocatorMacros);
      }
      return Finding(
        rule: 'podfile-preprocessor-definitions',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: 'post_install sets preprocessor macros for pods${macros.isEmpty ? '' : ': ${macros.join(', ')}'}',
        detail: 'A plugin may read these macros to turn features on or off. Under Swift Package Manager this '
            'CocoaPods build setting no longer reaches the plugin. Find the plugin that reads them and how it takes '
            'this setting under Swift Package Manager, before you remove CocoaPods.',
        verification: 'After CocoaPods is removed, the features that these macros turned on still work on a device.',
        sources: const ['manual-podfile-edits'],
      );
    case 'xcodeproj-script':
      return Finding(
        rule: 'podfile-xcodeproj-script',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: 'post_install edits the Xcode project with the xcodeproj gem',
        detail: 'This Ruby code runs on every pod install and changes the Xcode project. After CocoaPods is removed it '
            'never runs again. Find out what it changes, and make that change once in Xcode or in another script.',
        verification: 'After CocoaPods is removed and the project is regenerated with `$configOnly`, the change that '
            'this code made is still in the Xcode project.',
        sources: const ['manual-podfile-edits'],
      );
    case 'comment':
      return Finding(
        rule: 'podfile-comment',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: 'Comment',
        detail: 'A comment that no Flutter template has and no code next to it. The tool has no source on comments, so '
            'it cannot say more. Read it: it may describe a hand edit elsewhere that must be removed with CocoaPods.',
        sources: const ['manual-podfile-edits'],
      );
    case 'drift':
      return Finding(
        rule: 'podfile-template-difference',
        file: file,
        lines: lines,
        verdict: Verdict.notAffected,
        title: 'Line from another Flutter Podfile template',
        detail: 'Flutter does not rewrite an existing Podfile when it upgrades, so lines of older templates stay. '
            'This line is in another Flutter template, and no rule of this tool applies to it.',
        sources: const ['existing-podfile-kept'],
      );
    case 'global:$appsFlyerPurchaseConnectorGlobal' when appsFlyer != null && platform == ApplePlatform.ios:
      return appsFlyerFinding(file: file, lines: lines, lock: appsFlyer, strictMode: false, enabled: true);
    case 'global:$appsFlyerStrictModeGlobal' when appsFlyer != null && platform == ApplePlatform.ios:
      return appsFlyerFinding(file: file, lines: lines, lock: appsFlyer, strictMode: true, enabled: strictModeEnabled);
    case 'global:$firebaseAnalyticsGlobal' when firebaseAnalytics != null && platform == ApplePlatform.ios:
      return firebaseAnalyticsFinding(file: file, lines: lines, lock: firebaseAnalytics);
    default:
      return Finding(
        rule: 'podfile-unknown',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: 'Hand edit that no rule covers',
        detail: 'No Flutter template has this code, and no rule of this tool knows it. It stops running when CocoaPods '
            'is removed. Find out what it does before you remove CocoaPods.',
        sources: const ['manual-podfile-edits'],
      );
  }
}

Finding _platformFinding(
  _Group g, {
  required String file,
  required ApplePlatform platform,
  required XcodeProject project,
  required String configOnly,
  required String regenerate,
}) {
  final lines = [for (final m in g.lines) m.line.number];
  final declaration = g.lines.firstWhere((m) => _platformLine.hasMatch(m.line.trimmed)).line;
  final version = _platformLine.firstMatch(declaration.trimmed)![2]!;
  final setting = deploymentTargetSetting(platform);
  final configs = project.configurations;
  final sources = ['podfile-platform', 'raise-minimum-deployments', regenerate];

  // A declaration in another target's block, such as RunnerTests, sets that
  // target's platform. The tool reads only the app target.
  final app = project.appTargetName;
  final target = declaration.blocks.map(_targetName).whereType<String>().lastOrNull;
  if (target != null && target != app) {
    return Finding(
      rule: 'podfile-platform',
      file: file,
      lines: lines,
      verdict: Verdict.needsCheck,
      title: "Podfile platform $version for target '$target'",
      detail: "This declaration builds the pods of target '$target' for $version. The tool reads the deployment "
          "target of the $app target only, so it cannot tell whether '$target' already targets $version.",
      verification: "In Xcode, the Minimum Deployments of target '$target' is $version or higher.",
      sources: const ['podfile-platform'],
    );
  }

  // A missing value, or one the tool cannot compare (another build setting
  // reference), is never read as 0.
  if (configs == null || configs.isEmpty || configs.any((c) => !c.isNumeric)) {
    return Finding(
      rule: 'podfile-platform',
      file: file,
      lines: lines,
      verdict: Verdict.needsCheck,
      title: 'Podfile platform $version',
      detail: 'The Podfile builds pods for $version. The tool could not read a version number for $setting in every '
          '$app build configuration in ${project.pbxprojPath} (a value may be missing or refer to another build '
          'setting), so it cannot tell whether the app already targets $version.',
      verification: 'In Xcode, the Minimum Deployments of the $app target is $version or higher.',
      sources: sources,
    );
  }
  final low = configs.map((c) => c.deploymentTarget!).reduce((a, b) => compareVersions(a, b) <= 0 ? a : b);
  if (compareVersions(low, version) >= 0) {
    return Finding(
      rule: 'podfile-platform',
      file: file,
      lines: lines,
      verdict: Verdict.notAffected,
      title: 'Podfile platform $version',
      detail: 'Every $app build configuration already sets $setting to $version or higher (the lowest is $low). The '
          'line goes away with the Podfile.',
      sources: sources,
    );
  }
  final below = configs.where((c) => compareVersions(c.deploymentTarget!, version) < 0).toList();
  final values = below.map((c) => c.deploymentTarget).toSet();
  final which = below.length == configs.length && values.length == 1
      ? 'every $app build configuration (${configs.length}) targets ${values.single}'
      : 'these $app build configurations target less: '
          '${below.map((c) => '${c.name} (${c.deploymentTarget})').join(', ')}';
  return Finding(
    rule: 'podfile-platform',
    file: file,
    lines: lines,
    verdict: Verdict.affected,
    title: 'Podfile platform $version is higher than the $app target',
    detail: 'The pods are built for $version, but $which. A Swift package that needs $version will not build for '
        '${below.length == 1 ? 'it' : 'them'}.',
    action: 'In Xcode, set the Minimum Deployments of the $app target to $version (General tab), then run '
        '`$configOnly`.',
    verification: 'Every $app build configuration in ${project.pbxprojPath} sets $setting to $version or higher.',
    sources: sources,
  );
}

/// Compares dotted version strings numerically: `9.0` < `12.0` < `12.0.1`.
int compareVersions(String a, String b) {
  final pa = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pb = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  for (var i = 0; i < pa.length || i < pb.length; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
