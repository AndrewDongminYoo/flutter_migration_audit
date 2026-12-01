import 'dart:io';

import 'package:yaml/yaml.dart';

const evidenceSpecsFile = 'tool/edge_to_edge_specs.yaml';

/// The docs snapshot of the pinned current docs, which a spec reads for the
/// targets in its `later_correction` list.
const latestSnapshot = 'latest';

/// The keys a spec can have, in the order the spec file documents them.
const _specKeys = ['must_contain', 'heading', 'kinds', 'later_correction', 'must_contain_at', 'targets'];

/// The keys of the spec file.
const _fileKeys = ['specs', 'expected_absent'];

/// The text at [field] of the spec [spec]. Null if [optional] and absent.
String? _text(YamlMap map, String spec, String field, {bool optional = false}) {
  final value = map[field];
  if (value == null && optional && !map.containsKey(field)) return null;
  if (value is! String) throw FormatException('Spec $spec: $field must be text.');
  return value;
}

/// The list of texts at [field] of the spec [spec]. Null if [optional] and
/// absent.
List<String>? _texts(YamlMap map, String spec, String field, {bool optional = false}) {
  final value = map[field];
  if (value == null && optional && !map.containsKey(field)) return null;
  if (value is! YamlList || value.any((v) => v is! String)) {
    throw FormatException('Spec $spec: $field must be a list of texts.');
  }
  return value.cast<String>().toList();
}

/// The map of texts to texts at [field] of the spec [spec]. Empty if absent.
Map<String, String> _textMap(YamlMap map, String spec, String field) {
  if (!map.containsKey(field)) return {};
  final value = map[field];
  if (value is! YamlMap || value.entries.any((e) => e.key is! String || e.value is! String)) {
    throw FormatException('Spec $spec: $field must map targets to texts.');
  }
  return {for (final e in value.entries) e.key as String: e.value as String};
}

/// The evidence that an edge-to-edge rule cites: which section of which docs
/// snapshot must contain which text. A port of `Spec` in the removed Python
/// `evidence.py`, without the retrieval query.
class EvidenceSpec {
  EvidenceSpec(this.key, YamlMap map)
      : mustContain = _text(map, key, 'must_contain')!,
        heading = _text(map, key, 'heading', optional: true),
        kinds = _texts(map, key, 'kinds', optional: true)?.toSet(),
        laterCorrectionTargets = (_texts(map, key, 'later_correction', optional: true) ?? const []).toSet(),
        _mustContainAt = _textMap(map, key, 'must_contain_at'),
        targets = _texts(map, key, 'targets')! {
    for (final name in map.keys) {
      if (name == 'snapshot') {
        throw FormatException('Spec $key uses the removed key snapshot; list the targets in later_correction.');
      }
      if (!_specKeys.contains(name)) {
        throw FormatException('Spec $key has the unknown key $name; the keys are ${_specKeys.join(', ')}.');
      }
    }
    for (final (field, named) in [
      ('later_correction', laterCorrectionTargets),
      ('must_contain_at', _mustContainAt.keys),
    ]) {
      for (final target in named) {
        if (!targets.contains(target)) {
          throw FormatException('Spec $key names $target in $field, which is not one of its targets.');
        }
      }
    }
  }

  final String key;

  /// The text that the section must contain, unless [mustContainAt] gives
  /// another for the target.
  final String mustContain;
  final String? heading;

  /// The doc kinds to scan, or null for any kind.
  final Set<String>? kinds;

  /// The targets whose docs snapshot leaves out what the spec needs, so their
  /// evidence comes from the pinned latest docs, as a later correction.
  final Set<String> laterCorrectionTargets;

  final Map<String, String> _mustContainAt;

  /// The target docs snapshots whose rules can request this spec.
  final List<String> targets;

  /// Whether the evidence for [targetSnapshot] is a later correction.
  bool laterCorrectionAt(String targetSnapshot) => laterCorrectionTargets.contains(targetSnapshot);

  /// The text that the section must contain for [targetSnapshot]. A newer
  /// docs revision can say the same thing in other words.
  String mustContainAt(String targetSnapshot) => _mustContainAt[targetSnapshot] ?? mustContain;

  /// The docs snapshot that evidence for an upgrade to [targetSnapshot] must
  /// come from (`required_snapshot` in `evidence.py`).
  String requiredSnapshot(String targetSnapshot) => laterCorrectionAt(targetSnapshot) ? latestSnapshot : targetSnapshot;
}

class EvidenceSpecs {
  EvidenceSpecs(this.specs, this.expectedAbsent);

  /// The specs by key, in file order.
  final Map<String, EvidenceSpec> specs;

  /// The spec keys without evidence, by target docs snapshot.
  final Map<String, List<String>> expectedAbsent;

  /// The spec keys that the rules for [targetSnapshot] can request, in file
  /// order.
  List<String> keysFor(String targetSnapshot) => [
        for (final s in specs.values)
          if (s.targets.contains(targetSnapshot)) s.key,
      ];

  static EvidenceSpecs read([String path = evidenceSpecsFile]) {
    final yaml = loadYaml(File(path).readAsStringSync());
    if (yaml is! YamlMap) throw FormatException('$path must be a map with the keys ${_fileKeys.join(', ')}.');
    for (final name in yaml.keys) {
      if (!_fileKeys.contains(name)) {
        throw FormatException('$path has the unknown key $name; the keys are ${_fileKeys.join(', ')}.');
      }
    }
    for (final name in _fileKeys) {
      if (yaml[name] is! YamlMap) throw FormatException('$path: $name must be a map.');
    }
    final specs = <String, EvidenceSpec>{};
    for (final MapEntry(:key, :value) in (yaml['specs'] as YamlMap).entries) {
      if (key is! String || value is! YamlMap) throw FormatException('$path: spec $key must be a map of its keys.');
      specs[key] = EvidenceSpec(key, value);
    }
    final absent = <String, List<String>>{};
    for (final MapEntry(:key, :value) in (yaml['expected_absent'] as YamlMap).entries) {
      if (key is! String || value is! YamlList || value.any((v) => v is! String)) {
        throw FormatException('$path: expected_absent of $key must be a list of spec keys.');
      }
      absent[key] = value.cast<String>().toList();
    }
    for (final MapEntry(key: target, value: keys) in absent.entries) {
      for (final key in keys) {
        if (!(specs[key]?.targets.contains(target) ?? false)) {
          throw FormatException('expected_absent names $key for $target, which no spec requests there.');
        }
      }
    }
    return EvidenceSpecs(specs, absent);
  }
}
