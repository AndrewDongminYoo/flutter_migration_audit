import 'dart:io';

import 'package:flutter_migration_audit/src/data/podfile_templates.g.dart';

/// The Flutter 3.50.0 Podfile template for [platform] (`ios` or `macos`).
String podfileTemplate(String platform) => podfileTemplates
    .singleWhere((t) => t.origins.contains('3.50.0/Podfile-${platform == 'ios' ? 'ios' : 'macos'}'))
    .text;

/// Inserts [added] after the first line that contains [after].
String insertAfter(String source, String after, List<String> added) {
  final lines = source.split('\n');
  final at = lines.indexWhere((l) => l.contains(after));
  if (at < 0) throw ArgumentError('No line contains $after');
  lines.insertAll(at + 1, added);
  return lines.join('\n');
}

/// A `project.pbxproj` whose Runner target has the given build configurations
/// and deployment targets.
String pbxproj(Map<String, String> configurations, {String setting = 'IPHONEOS_DEPLOYMENT_TARGET'}) {
  final ids = <String>[];
  final configs = StringBuffer();
  var n = 0;
  configurations.forEach((name, target) {
    final id = 'C${(n++).toString().padLeft(23, '0')}';
    ids.add(id);
    configs.writeln('$id = { isa = XCBuildConfiguration; buildSettings = { $setting = $target; }; name = "$name"; };');
  });
  return '''
// !\$*UTF8*\$!
{
  objects = {
    T00000000000000000000000 = { isa = PBXNativeTarget; buildConfigurationList = L00000000000000000000000; name = Runner; };
    P00000000000000000000000 = { isa = PBXProject; buildConfigurationList = L00000000000000000000001; };
    $configs
    L00000000000000000000000 = { isa = XCConfigurationList; buildConfigurations = (${ids.join(', ')}); };
    L00000000000000000000001 = { isa = XCConfigurationList; buildConfigurations = (); };
  };
}
''';
}

/// The Runner `BuildableReference` that Xcode writes into a scheme; its id is
/// the Runner target id of [pbxproj].
const runnerReference = '<BuildableReference BuildableIdentifier = "primary" '
    'BlueprintIdentifier = "T00000000000000000000000" BuildableName = "Runner.app" BlueprintName = "Runner" '
    'ReferencedContainer = "container:Runner.xcodeproj"></BuildableReference>';

const migratedIosScheme = '<Scheme><BuildAction><PreActions><ExecutionAction><ActionContent '
    'title = "Run Prepare Flutter Framework Script" '
    'scriptText = "/bin/sh &quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot; prepare&#10;">'
    '<EnvironmentBuildable>$runnerReference</EnvironmentBuildable>'
    '</ActionContent></ExecutionAction></PreActions>'
    '<BuildActionEntries><BuildActionEntry>$runnerReference</BuildActionEntry></BuildActionEntries>'
    '</BuildAction></Scheme>';

const plainScheme = '<Scheme><BuildAction><BuildActionEntries><BuildActionEntry>$runnerReference'
    '</BuildActionEntry></BuildActionEntries></BuildAction></Scheme>';

/// A scheme that builds only an app extension, not Runner.
const extensionScheme = '<Scheme><BuildAction><BuildActionEntries><BuildActionEntry><BuildableReference '
    'BlueprintIdentifier = "E00000000000000000000000" BuildableName = "ImageNotification.appex" '
    'BlueprintName = "ImageNotification"></BuildableReference></BuildActionEntry></BuildActionEntries>'
    '</BuildAction></Scheme>';

/// A scheme that names xcode_backend.sh in a post-action, without the prepare
/// pre-action.
const markerInPostActionScheme = '<Scheme><BuildAction><PostActions><ExecutionAction><ActionContent '
    'title = "Upload" scriptText = "&quot;\$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh&quot; embed">'
    '</ActionContent></ExecutionAction></PostActions>'
    '<BuildActionEntries><BuildActionEntry>$runnerReference</BuildActionEntry></BuildActionEntries>'
    '</BuildAction></Scheme>';

/// A temporary app directory; call [delete] in tearDown.
class FixtureApp {
  FixtureApp() : dir = Directory.systemTemp.createTempSync('fma_app_');

  final Directory dir;

  void write(String path, String content) => File('${dir.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  /// An iOS app with a Runner project at [deploymentTarget] for each of
  /// [configurations], and the given schemes.
  void iosProject({
    List<String> configurations = const ['Debug', 'Release', 'Profile'],
    String deploymentTarget = '13.0',
    Map<String, String> schemes = const {'Runner': plainScheme},
  }) {
    write('ios/Runner.xcodeproj/project.pbxproj', pbxproj({for (final c in configurations) c: deploymentTarget}));
    schemes.forEach((name, content) => write('ios/Runner.xcodeproj/xcshareddata/xcschemes/$name.xcscheme', content));
  }

  void delete() => dir.deleteSync(recursive: true);
}
