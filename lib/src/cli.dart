import 'dart:io';

import 'package:args/args.dart';

import 'audit/audit.dart';
import 'report/report.dart';
import 'version.dart';

const _usageHeader = '''
Usage: flutter_migration_audit [--input <app directory>] [--json]

Reads the iOS and macOS files of a Flutter app and reports what each hand edit
in its Podfile needs for the move from CocoaPods to Swift Package Manager.
It only reads files; it never changes the app.
''';

/// Runs the command line and returns the process exit code: 0 when a report
/// was printed (whatever its verdicts), 64 for bad arguments, 66 when the app
/// directory does not exist.
Future<int> runCli(List<String> arguments, IOSink out, IOSink err) async {
  final parser = ArgParser()
    ..addOption('input', abbr: 'i', defaultsTo: '.', help: 'The Flutter app directory.')
    ..addFlag('json', negatable: false, help: 'Print the report as JSON.')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Print this usage information.')
    ..addFlag('version', negatable: false, help: 'Print the version.');

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    err
      ..writeln(e.message)
      ..writeln()
      ..write(_usageHeader)
      ..writeln(parser.usage);
    return 64;
  }

  if (args.flag('help')) {
    out
      ..write(_usageHeader)
      ..writeln()
      ..writeln(parser.usage);
    return 0;
  }
  if (args.flag('version')) {
    out.writeln(packageVersion);
    return 0;
  }
  if (args.rest.isNotEmpty) {
    err.writeln('Unexpected arguments: ${args.rest.join(' ')}. Use --input <app directory>.');
    return 64;
  }

  final input = args.option('input')!;
  final dir = Directory(input);
  if (!dir.existsSync()) {
    err.writeln('No such directory: $input');
    return 66;
  }
  final report = audit(dir);
  out.write(args.flag('json') ? toJson(report) : toText(report));
  return 0;
}
