import 'dart:io';

import '../podfile/podfile_reader.dart';
import '../podfile/podfile_template.dart';
import '../podfile/template_match.dart';
import '../xcode/xcode_project.dart';
import 'finding.dart';
import 'permission_handler.dart';
import 'podfile_rules.dart';
import 'pubspec_lock.dart';

/// The Flutter release whose sources the rules were checked against.
const rulesVerifiedAgainst = 'Flutter 3.50.0';

/// Where one platform of the app stands in the migration.
enum MigrationStage {
  noXcodeProject('no Xcode project'),
  severalXcodeProjects('more than one Xcode project; the one Flutter uses is not known'),
  podfileOnly('Podfile present; Swift Package Manager integration not started'),
  podfileAndSwiftPm('Podfile present; Swift Package Manager integration started'),
  podfileAndUnknownIntegration(
      'Podfile present; whether Swift Package Manager integration started is not known (no app target with the '
      'Flutter template id)'),
  noPodfile('no Podfile');

  const MigrationStage(this.label);

  final String label;
}

class PlatformAudit {
  const PlatformAudit({required this.platform, required this.stage, required this.findings, this.template});

  final ApplePlatform platform;
  final MigrationStage stage;
  final List<Finding> findings;

  /// The closest Flutter template of the app's Podfile, when there is one.
  final PodfileTemplate? template;
}

class AuditReport {
  const AuditReport({required this.appDir, required this.platforms});

  final String appDir;
  final List<PlatformAudit> platforms;
}

/// Audits the iOS and macOS parts of the Flutter app in [appDir]. Reads files
/// only; never writes.
AuditReport audit(Directory appDir) {
  return AuditReport(
    appDir: appDir.path,
    platforms: [for (final p in ApplePlatform.values) _auditPlatform(appDir, p)],
  );
}

String _dirName(ApplePlatform p) => p == ApplePlatform.ios ? 'ios' : 'macos';

PlatformAudit _auditPlatform(Directory appDir, ApplePlatform platform) {
  final dir = _dirName(platform);
  final platformDir = Directory('${appDir.path}/$dir');
  final podfile = File('${platformDir.path}/Podfile');
  final hasPodfile = podfile.existsSync();
  // Flutter uses the `.xcodeproj` in the platform directory, whatever its name.
  final names = xcodeProjectNames(platformDir);
  if (names.isEmpty) {
    return PlatformAudit(
      platform: platform,
      stage: MigrationStage.noXcodeProject,
      findings: [if (hasPodfile) _missingProjectFinding(dir)],
    );
  }
  if (names.length > 1) {
    return PlatformAudit(
      platform: platform,
      stage: MigrationStage.severalXcodeProjects,
      findings: [_severalProjectsFinding(dir, names)],
    );
  }
  final project = readXcodeProject(platformDir, platform, name: names.single);
  final projectPath = '$dir/${project.name}.xcodeproj';
  final shown = XcodeProject(
    name: project.name,
    pbxprojPath: '$projectPath/project.pbxproj',
    configurations: project.configurations,
    schemes: project.schemes,
    hasRunnerTarget: project.hasRunnerTarget,
    appTargetName: project.appTargetName,
  );
  // Without the app target that Flutter's migration looks for, the tool cannot
  // tell which target is the app, so whether integration started is not known.
  final noRunnerTarget = project.hasRunnerTarget == false;
  final anyMigrated = project.schemes.any((s) => s.buildsRunner && s.migrated);
  final stage = !hasPodfile
      ? MigrationStage.noPodfile
      : noRunnerTarget
          ? MigrationStage.podfileAndUnknownIntegration
          : anyMigrated
              ? MigrationStage.podfileAndSwiftPm
              : MigrationStage.podfileOnly;

  final findings = <Finding>[];
  TemplateMatch? match;
  if (hasPodfile) {
    match = matchTemplate(readPodfile(podfile.readAsStringSync()), platform, appTarget: project.appTargetName);
    findings
      ..add(_pluginsFinding('$dir/Podfile'))
      ..addAll(podfileFindings(
        file: '$dir/Podfile',
        platform: platform,
        match: match,
        project: shown,
        permissionHandler: platform == ApplePlatform.ios ? PermissionHandlerSetup.read(appDir) : null,
        geolocator: platform == ApplePlatform.ios ? LockedPackage.read(appDir, 'geolocator_apple') : null,
        firebaseAnalytics: platform == ApplePlatform.ios ? LockedPackage.read(appDir, 'firebase_analytics') : null,
        appsFlyer: platform == ApplePlatform.ios ? LockedPackage.read(appDir, 'appsflyer_sdk') : null,
      ));
  }

  if (noRunnerTarget) {
    findings.add(_runnerTargetFinding(projectPath, platform));
  } else {
    // Every scheme is checked at every stage: whether a flavor exists is read
    // from the Xcode project, not from the Podfile.
    findings.addAll(_schemeFindings(projectPath, platform, project));
  }
  if (stage == MigrationStage.noPodfile) {
    findings.addAll(_xcconfigFindings(dir, platformDir));
  }
  return PlatformAudit(platform: platform, stage: stage, findings: findings, template: match?.template);
}

Finding _pluginsFinding(String file) => Finding(
      rule: 'plugins-support-swiftpm',
      file: file,
      verdict: Verdict.needsCheck,
      title: 'Every plugin must support Swift Package Manager before CocoaPods is removed',
      detail: 'Flutter falls back to CocoaPods for a plugin without Swift Package Manager support. This tool does not '
          'check plugins; `flutter_spm_doctor` (pub.dev) checks them from pubspec.lock.',
      verification: 'Every plugin in pubspec.lock that has iOS or macOS code has a Package.swift.',
      sources: const ['cocoapods-fallback', 'all-plugins-support-spm'],
    );

Finding _missingProjectFinding(String dir) => Finding(
      rule: 'xcode-project-missing',
      file: '$dir/Podfile',
      verdict: Verdict.needsCheck,
      title: 'Podfile present but no Xcode project in $dir',
      detail: 'The SwiftPM audit needs the Xcode project to check this platform. '
          'Point --input at the full Flutter app root.',
      verification: "Check that $dir contains the app's .xcodeproj.",
      sources: const ['host-app-project-name'],
    );

Finding _severalProjectsFinding(String dir, List<String> names) => Finding(
      rule: 'xcode-project-ambiguous',
      file: dir,
      verdict: Verdict.needsCheck,
      title: 'More than one Xcode project in $dir',
      detail: 'Flutter uses the first .xcodeproj that it lists in $dir, and this directory has '
          '${names.map((n) => '$n.xcodeproj').join(', ')}. The tool cannot tell which one Flutter uses, so it does '
          'not audit this platform. Keep only the project of the app.',
      verification: '$dir has one .xcodeproj.',
      sources: const ['host-app-project-name'],
    );

Finding _runnerTargetFinding(String projectPath, ApplePlatform platform) {
  final id = flutterRunnerTargetId(platform);
  return Finding(
    rule: 'runner-target-not-found',
    file: '$projectPath/project.pbxproj',
    verdict: Verdict.needsCheck,
    title: 'No app target with the id of the Flutter template',
    detail: "When Flutter's Swift Package Manager migration has to add the integration, it finds the app target by "
        'the id $id, not by name, and this project has no native target with that id. The migration then stops '
        "with an error, and the integration must be added by hand as Flutter's manual steps describe. If the scheme "
        'and the project are already migrated, Flutter skips the migration and this does not apply. The tool '
        'cannot tell which target is the app, so it does not check the schemes.',
    verification: 'The app target has Swift Package Manager integration (added by Flutter or by hand), and the app '
        'builds.',
    sources: [
      platform == ApplePlatform.ios ? 'runner-target-id-ios' : 'runner-target-id-macos',
      'migration-needs-runner-reference',
      'migration-skips-migrated-project',
    ],
  );
}

List<Finding> _schemeFindings(String projectPath, ApplePlatform platform, XcodeProject project) {
  final configOnly =
      platform == ApplePlatform.ios ? 'flutter build ios --config-only' : 'flutter build macos --config-only';
  final ios = platform == ApplePlatform.ios;
  final marker = ios ? 'xcode_backend.sh' : 'macos_assemble.sh';
  final sources = [
    'migration-reads-one-scheme',
    ios ? 'pre-action-each-flavor-ios' : 'pre-action-each-flavor-macos',
    ios ? 'scheme-migrated-ios' : 'scheme-migrated-macos',
    'flavor-selects-scheme',
    'scheme-match-ignores-case',
  ];
  final findings = <Finding>[];
  final runnerSchemes = project.schemes.where((s) => s.buildsRunner).toList();
  final others = [
    for (final s in project.schemes)
      if (!s.buildsRunner) s.name,
  ];
  final migrated = [
    for (final s in runnerSchemes)
      if (s.migrated) s.name,
  ];
  for (final s in runnerSchemes.where((s) => s.markerElsewhere)) {
    findings.add(Finding(
      rule: 'scheme-marker-without-pre-action',
      file: '$projectPath/xcshareddata/xcschemes/${s.name}.xcscheme',
      verdict: Verdict.needsCheck,
      title: "Scheme '${s.name}' names $marker but has no prepare pre-action",
      detail: 'Flutter counts a scheme as migrated when $marker occurs anywhere in it, so a Flutter command will not '
          'add the "Run Prepare Flutter Framework Script" pre-action to this scheme. No build pre-action of this '
          'scheme runs `$marker prepare`. Find out what the existing $marker reference does, and add the pre-action '
          "by hand as Flutter's manual steps describe if the scheme needs it.",
      verification: 'Under Build > Pre-actions of this scheme, a Run Script action with "Provide build settings from" '
          'set to ${project.appTargetName} runs the quoted prepare command.',
      sources: [
        ios ? 'scheme-migrated-ios' : 'scheme-migrated-macos',
        ios ? 'pre-action-script-ios' : 'pre-action-script-macos',
      ],
    ));
  }
  for (final s in runnerSchemes.where((s) => !s.migrated && !s.markerElsewhere)) {
    final command = s.name == 'Runner' ? configOnly : '$configOnly --flavor ${s.name}';
    findings.add(Finding(
      rule: 'scheme-not-migrated',
      file: '$projectPath/xcshareddata/xcschemes/${s.name}.xcscheme',
      verdict: Verdict.affected,
      title: "Scheme '${s.name}' has no Swift Package Manager pre-action",
      detail: 'Flutter adds the "Run Prepare Flutter Framework Script" pre-action only to the scheme of the build it '
          'runs. A scheme that was never built with Swift Package Manager turned on lacks it, and a build started '
          "from Xcode with this scheme fails: the plugins' Swift packages cannot find the Flutter module.",
      action: 'With Swift Package Manager turned on, run `$command`.',
      verification: 'The scheme file now contains `$marker`.',
      sources: sources,
    ));
  }
  if (migrated.isNotEmpty) {
    findings.add(Finding(
      rule: 'scheme-migrated',
      file: '$projectPath/xcshareddata/xcschemes',
      verdict: Verdict.notAffected,
      title: 'Schemes with the Swift Package Manager pre-action: ${migrated.join(', ')}',
      detail: 'These schemes already run the "Run Prepare Flutter Framework Script" pre-action.',
      sources: sources,
    ));
  }
  if (others.isNotEmpty) {
    findings.add(Finding(
      rule: 'scheme-without-runner',
      file: '$projectPath/xcshareddata/xcschemes',
      verdict: Verdict.notAffected,
      title: 'Schemes that do not build the ${project.appTargetName} target: ${others.join(', ')}',
      detail: "Flutter's Swift Package Manager migration adds the pre-action only to a scheme that has a "
          'BuildableReference to the ${project.appTargetName} target, and these schemes have none. The tool does not check them.',
      sources: const ['migration-needs-runner-reference'],
    ));
  }
  return findings;
}

/// `#include "path"` or `#include? "path"`; group 1 is the path.
final _includePath = RegExp(r'^#include\??\s+"([^"]+)"');

List<Finding> _xcconfigFindings(String dir, Directory platformDir) {
  final flutterDir = Directory('${platformDir.path}/Flutter');
  if (!flutterDir.existsSync()) return const [];
  final files = flutterDir.listSync().whereType<File>().where((f) => f.path.endsWith('.xcconfig')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final findings = <Finding>[];
  for (final f in files) {
    final name = f.uri.pathSegments.last;
    final lines = f.readAsLinesSync();
    final hits = [
      for (var i = 0; i < lines.length; i++)
        if (_includePath.firstMatch(lines[i].trim())?[1]?.contains('Pods/') ?? false) i + 1,
    ];
    if (hits.isEmpty) continue;
    findings.add(Finding(
      rule: 'xcconfig-pods-include',
      file: '$dir/Flutter/$name',
      lines: hits,
      verdict: Verdict.affected,
      title: 'CocoaPods configuration still included',
      detail: 'The Podfile is gone, but this file still includes a CocoaPods configuration file.',
      action: 'Remove ${hits.length == 1 ? 'this line' : 'these lines'}.',
      verification: 'No `#include` line of $dir/Flutter/$name has a path under `Pods/`, and the app builds.',
      sources: const ['remove-pods-xcconfig-includes'],
    ));
  }
  return findings;
}
