// Replays the Python readers' recorded inputs through the Dart readers and
// compares the results. The recording is frozen: the Python recorder was
// removed in #76, so it cannot be recorded again. See AGENTS.md.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_migration_audit/src/edge_to_edge/qualifiers.dart';
import 'package:flutter_migration_audit/src/edge_to_edge/signals.dart';
import 'package:test/test.dart';

const recording = 'test/data/edge_to_edge_signals_parity.json';

typedef Json = Map<String, Object?>;

void main() {
  final data = jsonDecode(File(recording).readAsStringSync()) as Map<String, Object?>;
  final tests = (data['tests']! as Map<String, Object?>).cast<String, Json>();

  test('the recording has cases', () {
    expect(tests, isNotEmpty);
    expect(tests.keys, containsAll(['samples/player_default', 'samples/player_opt_out']));
  });

  for (final MapEntry(key: nodeid, value: entry) in tests.entries) {
    group(nodeid, () {
      final cases = (entry['cases']! as List<Object?>).cast<Json>();
      for (var i = 0; i < cases.length; i++) {
        test('case $i', () => _replayCase((cases[i]['ops']! as List<Object?>).cast<Json>()));
      }
      final calls = (entry['calls']! as List<Object?>).cast<Json>();
      for (var i = 0; i < calls.length; i++) {
        final call = calls[i];
        test('call $i ${call['fn']}', () {
          final args = call['args']! as Json;
          expect(_call(call['fn'] as String, args), equals(call['result']));
        });
      }
    });
  }
}

void _replayCase(List<Json> ops) {
  AppInputs? inputs;
  String? prefix;
  Object? strip(Object? value) => prefix == null ? value : _strip(value, prefix);

  for (final (index, op) in ops.indexed) {
    final kind = op['op'] as String;
    final where = 'op $index ($kind)';
    switch (kind) {
      case 'read_gradle':
        readGradle(op['text'] as String, op['name'] as String, inputs ??= AppInputs());
      case 'read_manifest':
        readManifest(op['text'] as String, op['name'] as String, inputs ??= AppInputs());
      case 'read_dart':
        readDart(op['text'] as String, op['name'] as String, inputs ??= AppInputs());
      case 'read_styles':
        final text = op['text'] as String;
        expect(stylesParserFor(text).name, op['parser'], reason: '$where parser');
        readStyles(text, op['name'] as String, op['qualifier'] as String, inputs ??= AppInputs());
      case 'discover' || 'read_paths':
        final base = Directory.systemTemp.createTempSync('fma_parity_');
        addTearDown(() => base.deleteSync(recursive: true));
        _writeTree(base.path, op['tree']! as Json);
        // The readers name files with '/', on Windows too.
        final basePath = normalizePath(base.path);
        prefix = '$basePath/';
        String at(String rel) => rel.isEmpty ? basePath : '$basePath/$rel';
        final root = op['root'] as String?;
        inputs = kind == 'discover'
            ? discover(at(root!))
            : readPaths(
                [for (final p in op['paths'] as List) at(p as String)],
                root: root == null ? null : at(root),
              );
      case 'resolve':
        final q = op['qualifier'];
        final styles = inputs!.styles;
        final name = op['name'] as String;
        final result = q is String
            ? resolveOptOut(styles, name, q, op['api'] as int)
            : resolveOptOutFor(styles, name, _config((q! as Json)['config']));
        expect(strip(result?.toJson()), equals(op['result']), reason: where);
      default:
        fail('unknown op $kind');
    }
    if (op.containsKey('after')) {
      expect(strip(inputs.toJson()), equals(op['after']), reason: where);
    }
  }
}

Object? _call(String fn, Map<String, Object?> a) {
  List<String> strings(Object? v) => (v! as List).cast<String>();
  List<Object?> pairs(Config c) => [
        for (final e in c.entries) [e.key, e.value],
      ];
  switch (fn) {
    case 'best_match':
      return bestMatch(strings(a['qualifiers']), _config(a['config']));
    case 'canonical_locale':
      return canonicalLocale(a['value']! as String);
    case 'config_name':
      return configName(_config(a['config']));
    case 'device_config':
      return pairs(deviceConfig(a['qualifier']! as String, a['api']! as int));
    case 'locale_parts':
      final (lang, script, region) = localeParts(a['value']! as String);
      return [lang, script, region];
    case 'normalize_config':
      return pairs(normalizeConfig(_config(a['config']), strings(a['kinds']).toSet()));
    case 'qualifier_parts':
      return pairs(qualifierParts(a['qualifier']! as String));
    case 'source_set':
      return sourceSet(a['path']! as String);
    case 'unchecked_qualifiers':
      final out = uncheckedQualifiers(strings(a['qualifiers']).toSet());
      return [
        for (final q in out.keys.toList()..sort()) [q, out[q]!.toList()..sort()],
      ];
    case 'resolve_opt_out':
      final styles = [for (final s in a['styles']! as List) _style(s! as Json)];
      final q = a['qualifier'];
      final name = a['name']! as String;
      return (q is String
              ? resolveOptOut(styles, name, q, a['api']! as int)
              : resolveOptOutFor(styles, name, _config((q! as Json)['config'])))
          ?.toJson();
  }
  throw ArgumentError('unknown function $fn');
}

Config _config(Object? pairs) => {
      for (final p in pairs! as List) (p as List)[0] as String: p[1] as Object,
    };

Clue? _clue(Object? json) {
  if (json == null) return null;
  final m = json as Json;
  return Clue(m['file'] as String, m['line'] as int, m['text'] as String);
}

Style _style(Json m) => Style(
      name: m['name'] as String,
      qualifier: m['qualifier'] as String,
      optOut: _clue(m['opt_out']),
      clue: _clue(m['clue'])!,
      optOutValue: m['opt_out_value'] as bool?,
      optOutRaw: m['opt_out_raw'] as String?,
      parent: m['parent'] as String?,
    );

void _writeTree(String base, Map<String, Object?> tree) {
  for (final dir in tree['dirs']! as List) {
    Directory('$base/$dir').createSync(recursive: true);
  }
  for (final MapEntry(:key, :value) in (tree['files']! as Json).cast<String, String>().entries) {
    File('$base/$key')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(value);
  }
}

/// [value] with [prefix] removed from the start of every string, as the
/// recorder removes the temporary directory.
Object? _strip(Object? value, String prefix) => switch (value) {
      String s when s.startsWith(prefix) => s.substring(prefix.length),
      List<Object?> l => [for (final v in l) _strip(v, prefix)],
      Json m => {for (final e in m.entries) e.key: _strip(e.value, prefix)},
      _ => value,
    };
