import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_migration_audit/src/audit/finding.dart';
import 'package:flutter_migration_audit/src/cli.dart';
import 'package:flutter_migration_audit/src/report/ansi.dart';
import 'package:test/test.dart';

final _ansiEscape = RegExp(r'\x1B\[[0-9;]*m');

String _stripAnsi(String input) => input.replaceAll(_ansiEscape, '');

Future<(int, String, String)> _invoke(
  List<String> args, {
  bool? supportsAnsi,
  Map<String, String>? environment,
}) async {
  final outController = StreamController<List<int>>();
  final errController = StreamController<List<int>>();
  final outBuf = StringBuffer();
  final errBuf = StringBuffer();
  final outSub = outController.stream.transform(utf8.decoder).listen(outBuf.write);
  final errSub = errController.stream.transform(utf8.decoder).listen(errBuf.write);
  final outSink = IOSink(outController.sink);
  final errSink = IOSink(errController.sink);
  final code = await runCli(
    args,
    outSink,
    errSink,
    supportsAnsi: supportsAnsi,
    environment: environment,
  );
  await outSink.close();
  await errSink.close();
  await outSub.cancel();
  await errSub.cancel();
  return (code, outBuf.toString(), errBuf.toString());
}

void main() {
  group('resolveColor', () {
    test('explicit flag overrides TTY and NO_COLOR', () {
      expect(
        resolveColor(colorFlag: true, supportsAnsi: false, environment: {'NO_COLOR': '1'}),
        isTrue,
      );
      expect(
        resolveColor(colorFlag: false, supportsAnsi: true, environment: const {}),
        isFalse,
      );
    });

    test('non-empty NO_COLOR disables color on a TTY', () {
      expect(
        resolveColor(colorFlag: null, supportsAnsi: true, environment: {'NO_COLOR': '1'}),
        isFalse,
      );
      expect(
        resolveColor(colorFlag: null, supportsAnsi: true, environment: {'NO_COLOR': ''}),
        isTrue,
      );
    });

    test('falls back to supportsAnsi when no flag and no NO_COLOR', () {
      expect(resolveColor(colorFlag: null, supportsAnsi: true, environment: const {}), isTrue);
      expect(resolveColor(colorFlag: null, supportsAnsi: false, environment: const {}), isFalse);
    });
  });

  group('AnsiStyle', () {
    test('plain emits no escape sequences', () {
      expect(AnsiStyle.plain.verdictBadge(Verdict.affected), '[affected]');
      expect(AnsiStyle.plain.verdictBadge(Verdict.needsCheck), '[needs check]');
      expect(AnsiStyle.plain.verdictBadge(Verdict.notAffected), '[not affected]');
      expect(
        AnsiStyle.plain.summaryLine({Verdict.affected: 2, Verdict.needsCheck: 1, Verdict.notAffected: 0}),
        'Summary: 2 affected, 1 needs check, 0 not affected',
      );
    });

    test('colored wraps badges and non-zero summary counts and strips back to plain', () {
      final colored = AnsiStyle.colored.summaryLine({
        Verdict.affected: 2,
        Verdict.needsCheck: 0,
        Verdict.notAffected: 1,
      });
      expect(colored, contains('\x1B[1;31m2 affected\x1B[0m'));
      expect(colored, contains('0 needs check'));
      expect(colored, isNot(contains('\x1B[1;33m0 needs check')));
      expect(colored, contains('\x1B[1;32m1 not affected\x1B[0m'));
      expect(_stripAnsi(colored), 'Summary: 2 affected, 0 needs check, 1 not affected');
    });
  });

  group('CLI color handling', () {
    test('edge-to-edge --color adds ANSI codes whose stripped text matches plain output', () async {
      final (plainCode, plainOut, _) = await _invoke(
        ['edge-to-edge', '--from', '3.24.5', '--to', '3.27.1', '--input', 'samples/player_default', '--no-color'],
        supportsAnsi: true,
        environment: const {},
      );
      final (colorCode, colorOut, _) = await _invoke(
        ['edge-to-edge', '--from', '3.24.5', '--to', '3.27.1', '--input', 'samples/player_default', '--color'],
        supportsAnsi: false,
        environment: const {'NO_COLOR': '1'},
      );
      expect(plainCode, 0);
      expect(colorCode, 0);
      expect(plainOut, isNot(contains('\x1B[')));
      expect(colorOut, contains('\x1B[1;31m[affected]\x1B[0m'));
      expect(_stripAnsi(colorOut), plainOut);
    });

    test('edge-to-edge auto-enables color on TTY and disables when NO_COLOR is set', () async {
      final (_, ttyOut, _) = await _invoke(
        ['edge-to-edge', '--from', '3.24.5', '--to', '3.27.1', '--input', 'samples/player_default'],
        supportsAnsi: true,
        environment: const {},
      );
      final (_, noColorOut, _) = await _invoke(
        ['edge-to-edge', '--from', '3.24.5', '--to', '3.27.1', '--input', 'samples/player_default'],
        supportsAnsi: true,
        environment: const {'NO_COLOR': '1'},
      );
      expect(ttyOut, contains('\x1B['));
      expect(noColorOut, isNot(contains('\x1B[')));
    });

    test('spm --color adds ANSI codes and --json stays valid JSON even with --color', () async {
      final (textCode, textOut, _) = await _invoke(
        ['spm', '--input', 'samples/player_default', '--color'],
        supportsAnsi: false,
        environment: const {},
      );
      final (jsonCode, jsonOut, _) = await _invoke(
        ['spm', '--input', 'samples/player_default', '--json', '--color'],
        supportsAnsi: true,
        environment: const {},
      );
      expect(textCode, 0);
      expect(textOut, contains('\x1B['));
      expect(jsonCode, 0);
      expect(jsonOut, isNot(contains('\x1B[')));
      expect(() => jsonDecode(jsonOut), returnsNormally);
    });
  });
}
