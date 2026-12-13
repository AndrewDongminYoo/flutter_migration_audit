import 'dart:io';

import 'package:args/args.dart';

import 'audit/audit.dart' as spm;
import 'edge_to_edge/report.dart' as edge_report;
import 'edge_to_edge/rules.dart' as edge;
import 'edge_to_edge/signals.dart';
import 'edge_to_edge/versions.dart';
import 'report/ansi.dart';
import 'report/report.dart' as spm_report;
import 'version.dart';

const _spm = 'spm';
const _edgeToEdge = 'edge-to-edge';

const _spmExample = 'flutter_migration_audit spm --input . --json';
final _edgeToEdgeExamples = [
  for (final ((fromMajor, fromMinor), (toMajor, toMinor)) in supportedRanges)
    'flutter_migration_audit edge-to-edge --from $fromMajor.$fromMinor '
        '--to $toMajor.$toMinor --input . --json',
];

final _usageHeader = '''
Usage: flutter_migration_audit <command> [arguments]

Reads the native files of a Flutter app and reports what a migration or an
upgrade changes. It only reads files; it never changes the app.

Commands:
  spm           What each hand edit in the Podfile needs for the move from
                CocoaPods to Swift Package Manager.
  edge-to-edge  What a Flutter upgrade changes for Android system bars and
                edge-to-edge.

Examples (run from the Flutter app directory):
  $_spmExample
  ${_edgeToEdgeExamples.first}

Run "flutter_migration_audit <command> --help" for the arguments of a command.
''';

const _spmHeader = '''
Usage: flutter_migration_audit spm [--input <app directory>] [--json]

Reads the iOS and macOS files of a Flutter app and reports what each hand edit
in its Podfile needs for the move from CocoaPods to Swift Package Manager.

Example (run from the Flutter app directory):
  $_spmExample
''';

final _edgeToEdgeHeader = '''
Usage: flutter_migration_audit edge-to-edge --from <version> --to <version> [--input <app directory>] [--json]

Reads the Android build file, manifests, styles, and Dart files of a Flutter
app and reports what the upgrade from --from to --to changes for Android
system bars and edge-to-edge.

Examples for the supported Flutter upgrade ranges (run from the app directory):
  ${_edgeToEdgeExamples.join('\n  ')}
''';

void _addCommon(ArgParser parser) {
  parser
    ..addOption('input', abbr: 'i', defaultsTo: '.', help: 'The Flutter app directory.')
    ..addFlag('json', negatable: false, help: 'Print the report as JSON.')
    ..addFlag(
      'color',
      defaultsTo: null,
      help: 'Colorize text output (auto on a terminal unless NO_COLOR is set).',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Print this usage information.');
}

/// Runs the command line and returns the process exit code: 0 when a report
/// was printed (whatever its verdicts), 64 for bad arguments, 66 when the app
/// directory does not exist.
Future<int> runCli(
  List<String> arguments,
  IOSink out,
  IOSink err, {
  bool? supportsAnsi,
  Map<String, String>? environment,
}) async {
  final spmParser = ArgParser();
  _addCommon(spmParser);
  final edgeParser = ArgParser()
    ..addOption('from', help: 'The current Flutter version, such as 3.24.5.')
    ..addOption('to', help: 'The target Flutter version, such as 3.27.1.');
  _addCommon(edgeParser);
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Print this usage information.')
    ..addFlag('version', negatable: false, help: 'Print the version.')
    ..addCommand(_spm, spmParser)
    ..addCommand(_edgeToEdge, edgeParser);

  final headers = {_spm: _spmHeader, _edgeToEdge: _edgeToEdgeHeader};
  String usageOf(String? command) => command == null
      ? '$_usageHeader\n${parser.usage}\n'
      : '${headers[command]}\n${parser.commands[command]!.usage}\n';

  int usageError(String message, String? command) {
    err
      ..writeln(message)
      ..writeln()
      ..write(usageOf(command));
    return 64;
  }

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on ArgParserException catch (e) {
    // e.commands names the subcommand whose options failed to parse.
    return usageError(e.message, e.commands.isEmpty ? null : e.commands.last);
  }

  if (args.flag('help')) {
    out.write(usageOf(null));
    return 0;
  }
  if (args.flag('version')) {
    out.writeln(packageVersion);
    return 0;
  }
  final command = args.command;
  if (command == null) {
    return usageError(
      args.rest.isEmpty ? 'Missing command.' : 'Unknown command: ${args.rest.first}.',
      null,
    );
  }
  final name = command.name!;
  if (command.flag('help')) {
    out.write(usageOf(name));
    return 0;
  }
  if (command.rest.isNotEmpty) {
    return usageError('Unexpected arguments: ${command.rest.join(' ')}. Use --input <app directory>.', name);
  }

  final input = command.option('input')!;
  final json = command.flag('json');
  final color = resolveColor(
    colorFlag: command.wasParsed('color') ? command.flag('color') : null,
    supportsAnsi: supportsAnsi ?? (out is Stdout && out.supportsAnsiEscapes),
    environment: environment ?? Platform.environment,
  );
  if (name == _spm) {
    final dir = Directory(input);
    if (!dir.existsSync()) return _noDirectory(input, err);
    final report = spm.audit(dir);
    out.write(json ? spm_report.toJson(report) : spm_report.toText(report, color: color));
    return 0;
  }

  // The version arguments are checked before the directory, so a bad range
  // exits with 64 even when the directory is missing too.
  final from = command.option('from');
  final to = command.option('to');
  if (from == null || to == null) {
    return usageError('Missing ${from == null ? '--from' : '--to'}.', name);
  }
  try {
    checkRange(from, to);
  } on UnsupportedVersion catch (e) {
    err.writeln(e.message);
    return 64;
  }
  if (!Directory(input).existsSync()) return _noDirectory(input, err);
  final report = edge.audit(from, to, discover(input));
  out.write(
    json ? edge_report.toJson(report, appDir: input) : edge_report.toText(report, appDir: input, color: color),
  );
  return 0;
}

int _noDirectory(String input, IOSink err) {
  err.writeln('No such directory: $input');
  return 66;
}
