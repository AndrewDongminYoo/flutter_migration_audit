import 'dart:io';

import 'package:args/args.dart';

import 'version.dart';

/// Runs the command line and returns the process exit code.
Future<int> runCli(List<String> arguments, IOSink out, IOSink err) async {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Print this usage information.')
    ..addFlag('version', negatable: false, help: 'Print the version.');

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    err.writeln(e.message);
    err.writeln(parser.usage);
    return 64;
  }

  if (args.flag('help')) {
    out.writeln('Usage: flutter_migration_audit [options]');
    out.writeln(parser.usage);
    return 0;
  }
  if (args.flag('version')) {
    out.writeln(packageVersion);
    return 0;
  }
  out.writeln('Usage: flutter_migration_audit [options]');
  out.writeln(parser.usage);
  return 0;
}
