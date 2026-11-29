import 'dart:io';

import 'package:flutter_migration_audit/src/cli.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runCli(arguments, stdout, stderr);
}
