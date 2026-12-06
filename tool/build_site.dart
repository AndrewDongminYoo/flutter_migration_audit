import 'dart:convert';
import 'dart:io';

const _repository = 'https://github.com/AndrewDongminYoo/flutter_migration_audit';
const _origin = 'https://andrewdongminyoo.github.io/flutter_migration_audit/';
const _escape = HtmlEscape();

String escape(Object? value) => _escape.convert(value.toString());

final _summaryPattern = RegExp(r'^Summary: (\d+) affected, (\d+) needs check, (\d+) not affected$');
final _spmFindingPattern = RegExp(r'^(  )\[(affected|needs check|not affected)\] (.+)$');
final _edgeFindingPattern = RegExp(r'^\[(affected|needs check|not affected)\] (.+)$');
final _labeledLinePattern = RegExp(r'^( {2,4})(Action:|Check:|Sources:|Missing evidence:)(.*)$');
final _sectionHeaderPattern = RegExp(r'^(  )(App clues:|Doc evidence:|Device tests:)$');

String _span(String cls, String text) => '<span class="$cls">${escape(text)}</span>';

String _verdictClass(String label) => switch (label) {
      'affected' => 'ansi-red',
      'needs check' => 'ansi-yellow',
      _ => 'ansi-green',
    };

/// Renders plain CLI report text with HTML spans matching the terminal ANSI
/// palette in `lib/src/report/ansi.dart`.
String highlightReport(String text) {
  final lines = text.split('\n');
  final out = <String>[];
  var inAppClues = false;
  var nextLineIsSpmTitle = false;

  for (final line in lines) {
    if (nextLineIsSpmTitle) {
      nextLineIsSpmTitle = false;
      if (line.startsWith('    ')) {
        out.add('    ${_span('ansi-bold', line.substring(4))}');
        continue;
      }
    }

    if (inAppClues) {
      if (line.startsWith('    ')) {
        out.add('    ${_span('ansi-cyan', line.substring(4))}');
        continue;
      }
      inAppClues = false;
    }

    final summary = _summaryPattern.firstMatch(line);
    if (summary != null) {
      String part(String countText, String label) {
        final full = '$countText $label';
        return int.parse(countText) > 0 ? _span(_verdictClass(label), full) : escape(full);
      }

      out.add(
        '${_span('ansi-bold', 'Summary:')} '
        '${part(summary[1]!, 'affected')}, '
        '${part(summary[2]!, 'needs check')}, '
        '${part(summary[3]!, 'not affected')}',
      );
      continue;
    }

    final spmFinding = _spmFindingPattern.firstMatch(line);
    if (spmFinding != null) {
      final verdict = spmFinding[2]!;
      out.add('${spmFinding[1]}${_span(_verdictClass(verdict), '[$verdict]')} ${_span('ansi-cyan', spmFinding[3]!)}');
      nextLineIsSpmTitle = true;
      continue;
    }

    final edgeFinding = _edgeFindingPattern.firstMatch(line);
    if (edgeFinding != null) {
      final verdict = edgeFinding[1]!;
      out.add('${_span(_verdictClass(verdict), '[$verdict]')} ${_span('ansi-bold', edgeFinding[2]!)}');
      continue;
    }

    final section = _sectionHeaderPattern.firstMatch(line);
    if (section != null) {
      out.add('${section[1]}${_span('ansi-bold', section[2]!)}');
      if (section[2] == 'App clues:') inAppClues = true;
      continue;
    }

    final labeled = _labeledLinePattern.firstMatch(line);
    if (labeled != null) {
      out.add('${labeled[1]}${_span('ansi-bold', labeled[2]!)}${escape(labeled[3]!)}');
      continue;
    }

    if (line.startsWith('flutter_migration_audit ') ||
        line.startsWith('iOS: ') ||
        line.startsWith('macOS: ') ||
        line == 'Sources') {
      out.add(_span('ansi-bold', line));
      continue;
    }

    if (line.startsWith('Note: ')) {
      out.add('${_span('ansi-yellow', 'Note:')}${escape(line.substring(5))}');
      continue;
    }

    if (line.startsWith('  Closest Flutter Podfile template:') ||
        line.startsWith('    Pinned: ') ||
        line.startsWith('    Live: ') ||
        line.startsWith('      Live: ') ||
        line.startsWith('      Pinned: ') ||
        (line.startsWith('      ') && line.contains(' · ')) ||
        (line.startsWith('    Flutter ') && line.contains(' docs ('))) {
      out.add(_span('ansi-dim', line));
      continue;
    }

    out.add(escape(line));
  }
  return out.join('\n');
}

String _renderDefinitionList(List<dynamic> items, {bool codeTerm = true}) {
  return items.map((entry) {
    final pair = entry as List;
    final term = codeTerm ? '<dt><code lang="en">${escape(pair[0])}</code></dt>' : '<dt>${escape(pair[0])}</dt>';
    return '<div class="ref-row">$term<dd>${escape(pair[1])}</dd></div>';
  }).join();
}

String _renderPlugins(String heading, List<Map<String, dynamic>> plugins) {
  final cards = plugins.map((plugin) {
    return '''
<div class="plugin-card">
<div class="plugin-head"><code lang="en">${escape(plugin['name'])}</code><span class="plugin-versions" lang="en">${escape(plugin['versions'])}</span></div>
<p class="plugin-from">${escape(plugin['from'])}</p>
<p class="plugin-to">${escape(plugin['to'])}</p>
</div>''';
  }).join();
  return '<div class="plugins-block"><h4>${escape(heading)}</h4><div class="plugins-grid">$cards</div></div>';
}

String _renderCommandBox(String label, String command, String copyLabel) {
  return '''
<div class="command-block">
<span class="command-label">${escape(label)}</span>
<div class="command"><code lang="en">${escape(command)}</code><button type="button" class="copy-button" hidden>${escape(copyLabel)}</button></div>
</div>''';
}

void main(List<String> arguments) {
  if (arguments.length > 1) {
    stderr.writeln('Usage: dart run tool/build_site.dart [output-directory]');
    exitCode = 64;
    return;
  }
  final root = File.fromUri(Platform.script).parent.parent;
  final output = Directory(arguments.isEmpty ? '_site' : arguments.single);
  final content = jsonDecode(
    File('${root.path}/site/content.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final template = File('${root.path}/site/index.html').readAsStringSync();
  output.createSync(recursive: true);

  for (final locale in ['en', 'ko']) {
    final data = content[locale] as Map<String, dynamic>;
    final cases = (data['cases'] as List).cast<Map<String, dynamic>>();
    final plugins = (data['plugins'] as List).cast<Map<String, dynamic>>();
    final values = <String, String>{
      for (final entry in data.entries)
        if (entry.value is String) entry.key: escape(entry.value),
      'canonical': '$_origin$locale/',
      'locale': locale,
      'origin': _origin,
      'otherLocale': locale == 'en' ? 'ko' : 'en',
      'qualifiersDoc': '$_repository/blob/main/docs/resource-qualifiers.md',
      'readme': '$_repository/blob/main/README${locale == 'ko' ? '.ko' : ''}.md',
    };
    values['heroPreviewCode'] = highlightReport(data['heroPreviewCode'] as String);

    values['caseLinks'] = cases.map((item) {
      return '''
<a href="#${escape(item['id'])}" class="case-choice" data-case="${escape(item['id'])}">
<span class="case-tag">${escape(item['tag'])}</span><strong>${escape(item['name'])}</strong><span class="case-subtitle">${escape(item['subtitle'])}</span></a>''';
    }).join();

    values['casePanels'] = cases.map((item) {
      final report = File('${root.path}/test/goldens/${item['golden']}').readAsStringSync();
      final image = item['image'] as String?;
      final figure = image == null
          ? ''
          : '''
<figure class="compare-figure">
<div class="compare-viewport" tabindex="0"><img src="../images/${escape(image)}" alt="${escape(item['imageAlt'])}" loading="lazy" width="900" height="2942"></div>
<figcaption><span>${escape(data['imageLabel'])}</span><a href="../images/${escape(image)}" target="_blank" rel="noopener">${escape(data['imageOpen'])}</a></figcaption>
</figure>''';
      final secondaryCommand = item['secondaryCommand'] as String?;
      final secondaryBlock = secondaryCommand == null
          ? ''
          : '''
<div class="command command-secondary"><code lang="en">${escape(secondaryCommand)}</code><button type="button" class="copy-button" hidden>${escape(data['copy'])}</button></div>''';
      final pluginsSection =
          item['showPlugins'] == true ? _renderPlugins(data['pluginsHeading'] as String, plugins) : '';
      return '''
<article id="${escape(item['id'])}" class="case-panel" aria-labelledby="${escape(item['id'])}-title">
<div class="case-panel-head"><span class="case-tag">${escape(item['tag'])}</span><h3 id="${escape(item['id'])}-title">${escape(item['title'])}</h3><p class="case-intro">${escape(item['body'])}</p></div>
${_renderCommandBox(data['commandLabel'] as String, item['command'] as String, data['copy'] as String)}$secondaryBlock
<ul class="facts">${(item['facts'] as List).map((fact) => '<li>${escape(fact)}</li>').join()}</ul>
$pluginsSection
<p class="case-note">${escape(item['note'])}</p>$figure
<details class="report"><summary>${escape(item['reportLabel'] ?? data['reportLabel'])}</summary><pre tabindex="0" lang="en">${highlightReport(report)}</pre></details>
<a class="source-link" href="$_repository/blob/main/${escape(item['source'])}">${escape(item['sourceLabel'] ?? data['sourceLabel'])}</a></article>''';
    }).join();

    values['commandsList'] = _renderDefinitionList(data['commands'] as List);
    values['optionsList'] = _renderDefinitionList(data['options'] as List);
    values['exitCodesList'] = _renderDefinitionList(data['exitCodes'] as List);

    values['steps'] = (data['steps'] as List).asMap().entries.map((entry) {
      final step = entry.value as List;
      return '<li><span class="step-index" aria-hidden="true">${entry.key + 1}</span><h3>${escape(step[0])}</h3><p>${escape(step[1])}</p></li>';
    }).join();

    values['verdicts'] = (data['verdicts'] as List).map((entry) {
      final item = entry as List;
      final slug = (item[0] as String).replaceAll(' ', '-');
      return '<div class="verdict-row"><dt><code class="verdict-badge verdict-$slug" lang="en">${escape(item[0])}</code></dt><dd>${escape(item[1])}</dd></div>';
    }).join();

    values['scopeDetails'] = _renderDefinitionList(data['scopeDetails'] as List, codeTerm: false);

    final html = template.replaceAllMapped(RegExp(r'\{\{(\w+)\}\}'), (match) {
      final key = match[1]!;
      if (!values.containsKey(key)) {
        throw StateError('Unknown template key: $key');
      }
      return values[key]!;
    });
    final directory = Directory('${output.path}/$locale')..createSync(recursive: true);
    File('${directory.path}/index.html').writeAsStringSync(html);
  }

  for (final asset in ['site.js', 'style.css']) {
    File('${root.path}/site/$asset').copySync('${output.path}/$asset');
  }
  Directory('${output.path}/images').createSync(recursive: true);
  for (final name in ['upgrade-3.24-to-3.27.png', 'upgrade-3.32-to-3.35.png']) {
    File('${root.path}/docs/images/device-check/$name').copySync('${output.path}/images/$name');
  }
  File('${output.path}/.nojekyll').writeAsStringSync('');
  File('${output.path}/robots.txt').writeAsStringSync('''
User-agent: *
Allow: /
''');
  File('${output.path}/llms.txt').writeAsStringSync('''
# flutter_migration_audit

> Read-only Dart CLI that audits a Flutter app's native files and reports what a CocoaPods-to-SwiftPM migration or an Android edge-to-edge Flutter upgrade changes, with source-backed actions and device checks.

## Install

- Requires Dart 3.5 or later (included with Flutter).
- `dart pub global activate flutter_migration_audit`
- Fallback if not on PATH: `dart pub global run flutter_migration_audit --help`

## Commands

- `flutter_migration_audit spm --input path/to/app [--json]`
  Audits iOS and macOS `Podfile` hand edits against bundled Flutter templates (`v0.1.0` to `3.50.1`), Xcode configurations, flavor scheme pre-actions, leftover `Pods/` includes in `Flutter/*.xcconfig`, and four plugins (`permission_handler_apple` 9.6.2-9.6.5, `geolocator_apple` 2.3.15-2.4.4, `firebase_analytics` 12.4.3-13.1.0, `appsflyer_sdk` 6.18.1 / 7.0.2-7.0.4). General plugin SwiftPM compatibility is outside scope (`flutter_spm_doctor`).
- `flutter_migration_audit edge-to-edge --from <ver> --to <ver> --input path/to/app [--json]`
  Audits Gradle `targetSdk`, `AndroidManifest.xml` themes, `res/values*` styles, and Dart `SystemUiMode` / `SafeArea` clues using offline, version-pinned Flutter docs quotes.
  Supported ranges: `3.24.x -> 3.27.x` (`targetSdk` 34 -> 35), `3.32.x -> 3.35.x` (35 -> 36), `3.32.x -> 3.50.x` (35 -> 36).

## Options and Exit Codes

- `--input, -i`: Flutter app directory (default: current directory).
- `--json`: Output JSON instead of text.
- `--from, --to`: Current and target Flutter versions (`edge-to-edge` only).
- `--help, -h`, `--version`: Print usage or package version.
- Exit code `0`: Report printed (also returned when `affected` findings exist).
- Exit code `64`: Invalid arguments or unsupported version range.
- Exit code `66`: App directory does not exist.

## Pages and Docs

- [English guide](${_origin}en/): Bilingual usage website in English.
- [Korean guide](${_origin}ko/): Bilingual usage website in Korean.
- [README (English)]($_repository/blob/main/README.md): Full package documentation.
- [README (Korean)]($_repository/blob/main/README.ko.md): Full Korean documentation.
- [SwiftPM build checks]($_repository/blob/main/docs/spm-check.md): Migration actions verified in real builds.
- [Android device checks]($_repository/blob/main/docs/device-check.md): Emulator comparisons of sample apps (Korean).
- [Android resource qualifiers]($_repository/blob/main/docs/resource-qualifiers.md): How opt-out styles and qualifiers are judged (Korean).
- [pub.dev package](https://pub.dev/packages/flutter_migration_audit): Published Dart package.
''');
  File('${output.path}/index.html').writeAsStringSync('''
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="refresh" content="0; url=en/"><title>flutter_migration_audit</title><a href="en/">English</a> · <a href="ko/" lang="ko">한국어</a></html>
''');
  stdout.writeln('Built ${output.path}: en/, ko/, llms.txt, robots.txt');
}
