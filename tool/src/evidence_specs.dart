import 'dart:io';

import 'package:yaml/yaml.dart';

const evidenceSpecsFile = 'tool/edge_to_edge_specs.yaml';

/// The docs snapshot of the pinned current docs, which a spec reads for the
/// targets in its `later_correction` list.
const latestSnapshot = 'latest';

/// The evidence that an edge-to-edge rule cites: which section of which docs
/// snapshot must contain which text. A port of `Spec` in the removed Python
/// `evidence.py`, without the retrieval query.
class EvidenceSpec {
  EvidenceSpec(this.key, YamlMap map)
      : mustContain = map['must_contain'] as String,
        heading = map['heading'] as String?,
        kinds = map['kinds'] == null ? null : {for (final k in map['kinds'] as YamlList) k as String},
        laterCorrectionTargets = {for (final t in map['later_correction'] as YamlList? ?? const []) t as String},
        _mustContainAt = {
          for (final e in (map['must_contain_at'] as YamlMap? ?? YamlMap()).entries) e.key as String: e.value as String,
        },
        targets = [for (final t in map['targets'] as YamlList) t as String] {
    if (map.containsKey('snapshot')) {
      throw FormatException('Spec $key uses the removed key snapshot; list the targets in later_correction.');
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
    final yaml = loadYaml(File(path).readAsStringSync()) as YamlMap;
    final specs = {
      for (final e in (yaml['specs'] as YamlMap).entries)
        e.key as String: EvidenceSpec(e.key as String, e.value as YamlMap),
    };
    final absent = {
      for (final e in (yaml['expected_absent'] as YamlMap).entries)
        e.key as String: [for (final k in e.value as YamlList) k as String],
    };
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
