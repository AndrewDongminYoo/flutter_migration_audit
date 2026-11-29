import 'dart:io';

import 'package:yaml/yaml.dart';

const sourcesFile = 'tool/sources.yaml';

class DocumentEntry {
  DocumentEntry(this.id, YamlMap map)
      : title = map['title'] as String,
        pinned = map['pinned'] as String?,
        pinnedRaw = map['pinned_raw'] as String?,
        live = map['live'] as String,
        liveRaw = map['live_raw'] as String;

  final String id;
  final String title;
  final String? pinned;
  final String? pinnedRaw;
  final String live;
  final String liveRaw;
}

class SourceEntry {
  SourceEntry(this.id, YamlMap map)
      : document = map['document'] as String,
        quote = map['quote'] as String;

  final String id;
  final String document;
  final String quote;
}

class SourcesFile {
  SourcesFile(this.documents, this.sources);

  final Map<String, DocumentEntry> documents;
  final Map<String, SourceEntry> sources;

  static SourcesFile read([String path = sourcesFile]) {
    final yaml = loadYaml(File(path).readAsStringSync()) as YamlMap;
    final documents = {
      for (final e in (yaml['documents'] as YamlMap).entries)
        e.key as String: DocumentEntry(e.key as String, e.value as YamlMap),
    };
    final sources = {
      for (final e in (yaml['sources'] as YamlMap).entries)
        e.key as String: SourceEntry(e.key as String, e.value as YamlMap),
    };
    for (final s in sources.values) {
      if (!documents.containsKey(s.document)) {
        throw FormatException('Source ${s.id} names unknown document ${s.document}.');
      }
    }
    for (final d in documents.values) {
      if ((d.pinned == null) != (d.pinnedRaw == null)) {
        throw FormatException('Document ${d.id} must set both pinned and pinned_raw, or neither.');
      }
    }
    return SourcesFile(documents, sources);
  }
}
