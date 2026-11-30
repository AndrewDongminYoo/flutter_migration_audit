import 'dart:io';

import 'package:yaml/yaml.dart';

const evidenceSpecsFile = 'tool/edge_to_edge_specs.yaml';

/// The docs snapshot of the pinned current docs, which a `later_correction`
/// spec reads.
const latestSnapshot = 'latest';

/// The evidence that an edge-to-edge rule cites: which section of which docs
/// snapshot must contain which text. A port of `Spec` in the removed Python
/// `evidence.py`, without the retrieval query.
class EvidenceSpec {
  EvidenceSpec(this.key, YamlMap map)
      : mustContain = map['must_contain'] as String,
        heading = map['heading'] as String?,
        kinds = map['kinds'] == null ? null : {for (final k in map['kinds'] as YamlList) k as String},
        snapshot = map['snapshot'] as String? ?? 'target',
        targets = [for (final t in map['targets'] as YamlList) t as String] {
    if (snapshot != 'target' && snapshot != 'later_correction') {
      throw FormatException('Spec $key has unknown snapshot policy $snapshot.');
    }
  }

  final String key;
  final String mustContain;
  final String? heading;

  /// The doc kinds to scan, or null for any kind.
  final Set<String>? kinds;

  /// `target` or `later_correction`.
  final String snapshot;

  /// The target docs snapshots whose rules can request this spec.
  final List<String> targets;

  bool get laterCorrection => snapshot == 'later_correction';

  /// The docs snapshot that evidence for an upgrade to [targetSnapshot] must
  /// come from (`required_snapshot` in `evidence.py`).
  String requiredSnapshot(String targetSnapshot) => laterCorrection ? latestSnapshot : targetSnapshot;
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
