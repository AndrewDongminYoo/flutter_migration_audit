import 'dart:io';

import '../podfile/podfile_reader.dart';
import '../podfile/podfile_template.dart';
import '../podfile/template_match.dart';
import '../xcode/xcode_project.dart';
import 'finding.dart';
import 'podfile_rules.dart';

/// The Flutter release whose sources the rules were checked against.
const rulesVerifiedAgainst = 'Flutter 3.50.0';

/// Where one platform of the app stands in the migration.
enum MigrationStage {
  noXcodeProject('no Xcode project'),
  podfileOnly('Podfile present; Swift Package Manager integration not started'),
  podfileAndSwiftPm('Podfile present; Swift Package Manager integration started'),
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
  if (!Directory('${platformDir.path}/Runner.xcodeproj').existsSync()) {
    return PlatformAudit(platform: platform, stage: MigrationStage.noXcodeProject, findings: const []);
  }
  final project = readXcodeProject(platformDir, platform);
  final shown = XcodeProject(
    pbxprojPath: '$dir/Runner.xcodeproj/project.pbxproj',
    configurations: project.configurations,
    schemes: project.schemes,
  );
  final podfile = File('${platformDir.path}/Podfile');
  final anyMigrated = project.schemes.any((s) => s.buildsRunner && s.migrated);
  final stage = !podfile.existsSync()
      ? MigrationStage.noPodfile
      : anyMigrated
          ? MigrationStage.podfileAndSwiftPm
          : MigrationStage.podfileOnly;

  final findings = <Finding>[];
  TemplateMatch? match;
  if (podfile.existsSync()) {
    match = matchTemplate(readPodfile(podfile.readAsStringSync()), platform);
    findings
      ..add(_pluginsFinding('$dir/Podfile'))
      ..addAll(podfileFindings(file: '$dir/Podfile', platform: platform, match: match, project: shown));
  }

  // Every scheme is checked at every stage: whether a flavor exists is read
  // from the Xcode project, not from the Podfile.
  findings.addAll(_schemeFindings(dir, platform, project));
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

List<Finding> _schemeFindings(String dir, ApplePlatform platform, XcodeProject project) {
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
      file: '$dir/Runner.xcodeproj/xcshareddata/xcschemes/${s.name}.xcscheme',
      verdict: Verdict.needsCheck,
      title: "Scheme '${s.name}' names $marker but has no prepare pre-action",
      detail: 'Flutter counts a scheme as migrated when $marker occurs anywhere in it, so a Flutter command will not '
          'add the "Run Prepare Flutter Framework Script" pre-action to this scheme. No build pre-action of this '
          'scheme runs `$marker prepare`. Find out what the existing $marker reference does, and add the pre-action '
          "by hand as Flutter's manual steps describe if the scheme needs it.",
      verification: 'Under Build > Pre-actions of this scheme, a Run Script action with "Provide build settings from" '
          'set to Runner runs the quoted prepare command.',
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
      file: '$dir/Runner.xcodeproj/xcshareddata/xcschemes/${s.name}.xcscheme',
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
      file: '$dir/Runner.xcodeproj/xcshareddata/xcschemes',
      verdict: Verdict.notAffected,
      title: 'Schemes with the Swift Package Manager pre-action: ${migrated.join(', ')}',
      detail: 'These schemes already run the "Run Prepare Flutter Framework Script" pre-action.',
      sources: sources,
    ));
  }
  if (others.isNotEmpty) {
    findings.add(Finding(
      rule: 'scheme-without-runner',
      file: '$dir/Runner.xcodeproj/xcshareddata/xcschemes',
      verdict: Verdict.notAffected,
      title: 'Schemes that do not build the Runner target: ${others.join(', ')}',
      detail: "Flutter's Swift Package Manager migration adds the pre-action only to a scheme that has a "
          'BuildableReference to the Runner target, and these schemes have none. The tool does not check them.',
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
