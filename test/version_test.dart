import 'dart:io';

import 'package:flutter_migration_audit/src/version.dart';
import 'package:test/test.dart';

void main() {
  test('packageVersion equals the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();
    final line = pubspec.firstWhere((l) => l.startsWith('version:'));
    expect(packageVersion, line.substring('version:'.length).trim());
  });
}
