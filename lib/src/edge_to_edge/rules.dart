/// Audit rules for Android system bars and edge-to-edge across a Flutter
/// upgrade. A port of the removed Python `rules.py`, with English messages.
///
/// Each rule reads app clues, picks a verdict, and names the doc evidence that
/// backs it. The evidence comes from `lib/src/data/edge_to_edge_evidence.g.dart`.
/// If a spec has no evidence for the target docs, the verdict drops to
/// [Verdict.needsCheck]: the audit does not state what the docs do not say.
///
/// The rules keep the Python rules' verdicts, cited specs, missing evidence,
/// and clue locations. `test/edge_to_edge/rules_parity_test.dart` replays the
/// Python results.
library;

import 'dart:convert';

import '../audit/finding.dart';
import '../data/edge_to_edge_evidence.g.dart';
import 'doc_evidence.dart';
import 'python_text.dart';
import 'qualifiers.dart';
import 'signals.dart';
import 'versions.dart';

/// The spec keys of the rules (`E` in `rules.py`).
abstract final class E {
  static const targetDefault = 'target_default';
  static const targetExplicit = 'target_explicit';
  static const edgeDefault = 'edge_default';
  static const unsetMode = 'unset_mode';
  static const alreadyMigrated = 'already_migrated';
  static const optOutWorks = 'opt_out_works';
  static const optOutParent = 'opt_out_parent';
  static const optOutTemporary = 'opt_out_temporary';
  static const launchSwitch = 'launch_switch';
  static const optOutNight = 'opt_out_night';
  static const edgeApi = 'edge_api';
  static const safeArea = 'safe_area';
  static const safeAreaScaffold = 'safe_area_scaffold';
  static const appBarPrimary = 'app_bar_primary';

  /// A probe: the docs do not say how overlay colors behave under
  /// edge-to-edge, so this spec has no evidence on purpose.
  static const overlayColorEdge = 'overlay_color_edge';

  static const all = [
    targetDefault,
    targetExplicit,
    edgeDefault,
    unsetMode,
    alreadyMigrated,
    optOutWorks,
    optOutParent,
    optOutTemporary,
    launchSwitch,
    optOutNight,
    edgeApi,
    safeArea,
    safeAreaScaffold,
    appBarPrimary,
    overlayColorEdge,
  ];
}

/// The spec keys for a target release whose default targetSdk is 36
/// (`A16` in `rules.py`). The values are the spec keys, which differ from the
/// Python dict keys for `target_default`.
abstract final class A16 {
  static const targetDefault = 'target_default_36';
  static const optOutIgnored = 'opt_out_ignored';
  static const modesNoOptOut = 'modes_no_opt_out';
  static const overlayColorApi36 = 'overlay_color_api36';
  static const optOutCrash = 'opt_out_crash';

  static const all = [targetDefault, optOutIgnored, modesNoOptOut, overlayColorApi36, optOutCrash];
}

String modeSpec(String mode) => 'mode_$mode';

String modeIgnoredSpec(String mode) => 'mode_ignored_$mode';

const uiModes = ['leanBack', 'immersive', 'immersiveSticky', 'edgeToEdge', 'manual'];

/// The docs say these modes do not work (targetSdk 35 without an opt-out) or
/// are ignored (targetSdk 36). On emulators, immersiveSticky still hid the
/// bars and manual showed the requested bars. So findings quote the docs
/// without asserting the claim, and the device test asks what happens.
const _modeCheck = 'The device can behave differently from the docs, so check on a device how the screen changes.';

/// The device test for a SystemUiMode finding. manual shows the overlays the
/// app asks for, so it is checked for those bars, not for hiding.
String modeTest(String device, String mode) {
  if (mode == 'manual') {
    return 'On a $device emulator, open the screen that sets manual mode, and check whether the requested system bars '
        'show and whether content draws behind the status and navigation bars.';
  }
  return 'On a $device emulator, open the screen that uses $mode mode, and check whether the status and navigation '
      'bars hide and how far content draws: behind the status bar, the navigation bar, or the display cutout.';
}

/// Every spec key the rules for an upgrade to [release] can request.
List<String> allSpecs(Release release) {
  if (release.defaultTargetSdk > edgeToEdgeApi) {
    return [...E.all, ...A16.all, for (final m in uiModes) modeIgnoredSpec(m)];
  }
  return [...E.all, for (final m in uiModes) modeSpec(m)];
}

const optOutTitle = 'edge-to-edge opt-out';

class EdgeToEdgeFinding {
  EdgeToEdgeFinding({
    required this.key,
    required this.title,
    required this.verdict,
    required this.reason,
    required this.clues,
    required this.tests,
    this.check,
  });

  /// A stable id of the rule, such as `opt_out` or `ui_mode_immersive`.
  final String key;
  final String title;
  Verdict verdict;
  String reason;

  /// The app lines the verdict reads, in order.
  final List<Clue> clues;

  /// The doc quotes that back the verdict, in the order of the specs.
  final evidence = <DocEvidence>[];

  /// Device tests that show the effect.
  final List<String> tests;

  /// What to find out, for a [Verdict.needsCheck] finding.
  String? check;

  /// Spec keys whose evidence the target docs do not have.
  final missingEvidence = <String>[];
}

class EdgeToEdgeReport {
  EdgeToEdgeReport(this.current, this.target, this.files, this.findings, this.notes);

  final String current;
  final String target;
  final List<String> files;
  final List<EdgeToEdgeFinding> findings;
  final List<String> notes;
}

/// The evidence for [specKey] in the docs of [target], or null.
DocEvidence? evidenceFor(Release target, String specKey) => edgeToEdgeEvidence[target.snapshotId]?[specKey];

bool _truthy(String? s) => s != null && s.isNotEmpty;

/// Python's `list(dict.fromkeys(items))`: the items without repeats, in
/// order.
List<T> _unique<T>(Iterable<T> items) => <T>{...items}.toList();

String _ticked(Iterable<String> items) => items.map((q) => '`$q`').join(', ');

String _used(OptOutResolution r) => r.styles.map((s) => '${s.qualifier}/${s.name}').join(' → ');

/// How to drop the opt-out item on API 36 and later devices only, for the
/// directories whose styles these chains start from. A directory such as
/// `values-night` needs `values-night-v36`, because a device in that
/// configuration does not select `values-v36` over it.
String _v36Advice(Iterable<OptOutResolution> chains) {
  final dirs = {
    for (final r in chains)
      if (r.styles.isNotEmpty) r.styles.first.qualifier,
  }.toList()
    ..sort(pyCompare);
  final moves = <String>[];
  final selected = <String>[];
  for (final q in dirs) {
    final m = RegExp(r'^(.*)-v([0-9]+)$').firstMatch(q);
    if (m != null && int.parse(m[2]!) >= 36) {
      selected.add(q);
    } else {
      moves.add('`${m?[1] ?? q}-v36` for `$q`');
    }
  }
  return [
    if (moves.isNotEmpty)
      'To drop the item on Android 16 devices only, use a directory that applies from API 36 and keeps the other '
          'qualifiers of the directory the device selects: ${moves.join(', ')}.',
    if (selected.isNotEmpty)
      'The device already selects ${_ticked(selected)}, which applies from API 36, so the style chain from there '
          'must not set the item to true.',
  ].join(' ');
}

List<Clue> _chainClues(OptOutResolution r) => [
      for (final s in r.styles) s.clue,
      if (r.clue != null) r.clue!,
    ];

/// A key that is equal for two resolutions with the same style chain.
String _stylesKey(OptOutResolution r) => jsonEncode([
      for (final s in r.styles) [s.qualifier, s.name],
    ]);

/// Python's equality of two dicts, which ignores order.
bool _sameConfig(Config a, Config b) =>
    a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

/// Whether the configuration [larger] includes everything [smaller] selects,
/// so a result for [larger] shows nothing new.
bool covers(Config smaller, Config larger) {
  for (final MapEntry(key: k, value: v) in smaller.entries) {
    if (!larger.containsKey(k)) return false;
    // Every configuration has a screen size, and the default is `normal`,
    // not the smallest; a smaller screen with the same style chain shows
    // nothing new either.
    if (k == 'size') continue;
    final have = larger[k]!;
    if (have != v && !(thresholdKinds.contains(k) && thresholdAtLeast(have, v))) {
      return false;
    }
  }
  return true;
}

/// Style chains that opt out or are unknown, with the smallest device
/// configurations that select each one.
class _Group {
  _Group(this.stylesKey, this.result);

  final String stylesKey;
  final OptOutResolution result;
  final configs = <Config>[];
}

class Auditor {
  Auditor(this.cur, this.tgt, this.inputs, {this.maxConfigs = defaultMaxConfigs});

  static const defaultMaxConfigs = 256;

  final Release cur;
  final Release tgt;
  final AppInputs inputs;

  /// The most device configurations the variant checks resolve.
  final int maxConfigs;

  final findings = <EdgeToEdgeFinding>[];
  final notes = <String>[];

  /// The targetSdk after the upgrade is unknown.
  bool conditional = false;

  EdgeToEdgeFinding add(
    String key,
    String title,
    Verdict verdict,
    String reason, {
    List<Clue> clues = const [],
    List<String> specs = const [],
    List<String> tests = const [],
    String? check,
  }) {
    final finding = EdgeToEdgeFinding(
      key: key,
      title: title,
      verdict: verdict,
      reason: reason,
      clues: List.of(clues),
      tests: List.of(tests),
      check: check,
    );
    for (final spec in specs) {
      final ev = evidenceFor(tgt, spec);
      if (ev != null) {
        finding.evidence.add(ev);
      } else {
        finding.missingEvidence.add(spec);
      }
    }
    if (finding.missingEvidence.isNotEmpty && verdict != Verdict.needsCheck) {
      finding.verdict = Verdict.needsCheck;
      finding.check ??= 'No doc evidence was found. Check the official docs before you decide.';
    }
    if (conditional && finding.verdict != Verdict.needsCheck) {
      finding.reason = 'If targetSdk becomes ${tgt.defaultTargetSdk}: ${finding.reason}';
      finding.verdict = Verdict.needsCheck;
      finding.check ??= 'Check the targetSdk value first.';
    }
    findings.add(finding);
    return finding;
  }

  // -- rules -----------------------------------------------------------------

  /// Returns true if later rules apply (the target reaches [edgeToEdgeApi]
  /// or is unknown).
  bool targetSdk() {
    final inp = inputs;
    final curSdk = cur.defaultTargetSdk;
    final tgtSdk = tgt.defaultTargetSdk;
    final ts = inp.targetSdk;
    const title = 'targetSdk change';
    final compare = 'On a $device emulator, open the first screen of the $curLabel build and of the $tgtLabel build, '
        'and compare the areas around the status bar and the navigation bar.';
    if (!inp.gradleProvided || ts == null) {
      final where = !inp.gradleProvided ? 'No build.gradle was given' : 'build.gradle has no targetSdk line';
      add(
        'target_sdk',
        title,
        Verdict.needsCheck,
        '$where. With the default (flutter.targetSdkVersion), it changes from $curSdk to $tgtSdk.',
        specs: [targetDefaultSpec],
        check: 'Check the targetSdk value in android/app/build.gradle(.kts).',
      );
      conditional = true;
      return true;
    }
    if (ts.usesFlutterDefault) {
      add(
        'target_sdk',
        title,
        Verdict.affected,
        'targetSdk follows flutter.targetSdkVersion, so it changes from API $curSdk to API $tgtSdk '
            '(${androidName(tgtSdk)}).',
        clues: [ts.clue],
        specs: [targetDefaultSpec],
        tests: [compare],
      );
      return true;
    }
    final explicit = ts.explicit;
    if (explicit != null && explicit < BigInt.from(edgeToEdgeApi)) {
      add(
        'target_sdk',
        title,
        Verdict.notAffected,
        'targetSdk is set to $explicit, so this upgrade does not change it. '
            'The same effect comes when it is raised to $edgeToEdgeApi.',
        clues: [ts.clue],
        specs: [E.targetExplicit],
      );
      notes.add('targetSdk is fixed below $edgeToEdgeApi, so the other system bar items were not checked.');
      return false;
    }
    if (explicit != null && explicit < BigInt.from(tgtSdk)) {
      // Only when the target raises the default past edgeToEdgeApi (35 to
      // 36): an explicit 35 does not move with Flutter.
      add(
        'target_sdk',
        title,
        Verdict.notAffected,
        'targetSdk is set to $explicit, so this upgrade does not change it. '
            'Raising it to $tgtSdk can bring the ${androidName(tgtSdk)} behavior changes; audit again then.',
        clues: [ts.clue],
        specs: [A16.optOutIgnored],
      );
      notes.add('targetSdk is fixed at $explicit, so the other items are not counted as effects of this upgrade.');
      return false;
    }
    if (explicit != null && explicit == BigInt.from(tgtSdk)) {
      add(
        'target_sdk',
        title,
        Verdict.notAffected,
        'targetSdk is already set to $tgtSdk, whatever the Flutter version. $alreadyState '
            'This upgrade changes nothing.',
        clues: [ts.clue],
        specs: [alreadySpec],
      );
      notes.add('targetSdk was $tgtSdk before the upgrade, so the other items are not counted as effects of this '
          'upgrade.');
      return false;
    }
    if (explicit != null) {
      add(
        'target_sdk',
        title,
        Verdict.needsCheck,
        'targetSdk $explicit is a value that the docs of this range ($tgtLabel, ${androidName(tgtSdk)}) do not '
            'cover.',
        clues: [ts.clue],
        check: 'The docs of this range cannot tell how an app behaves when it targets ${androidName(tgtSdk + 1)} or '
            'later. Read the ${androidName(tgtSdk + 1)} behavior changes.',
      );
      return false;
    }
    add(
      'target_sdk',
      title,
      Verdict.needsCheck,
      'targetSdk is set by the expression `${ts.raw}`, so its value is not known.',
      clues: [ts.clue],
      specs: [targetDefaultSpec],
      check: 'Check the value of `${ts.raw}`. If it is flutter.targetSdkVersion, it changes from $curSdk to $tgtSdk.',
    );
    conditional = true;
    return true;
  }

  String get alreadyState => 'Edge-to-edge already applied.';

  String get targetDefaultSpec => E.targetDefault;

  String get alreadySpec => E.edgeDefault;

  /// The theme the app screen uses: the NormalTheme meta-data, else the
  /// activity's own theme, which Flutter keeps without the meta-data. Null
  /// when a manifest was given but names neither. Without a manifest, the
  /// template's NormalTheme.
  (String?, List<Clue>) theme() {
    final inp = inputs;
    if (inp.ambiguousThemes.isNotEmpty) {
      return (null, const []); // several FlutterActivities, none the launcher
    }
    if (inp.normalFramework != null && inp.normalTheme == null) {
      return (null, const []); // the meta-data names a theme styles.xml cannot hold
    }
    final found = inp.normalTheme ?? inp.launchTheme;
    if (found != null) return (found.$1, [found.$2]);
    return (inp.manifestProvided ? null : 'NormalTheme', const []);
  }

  /// Resolves the theme's opt-out on a device that runs [api]. Returns the
  /// resolution when the value is known (set, `false`, or absent); otherwise
  /// adds a needs-check finding and returns null.
  OptOutResolution? optOutState(int api) {
    final inp = inputs;
    if (!inp.stylesProvided) {
      final where = inp.variantStyles.isNotEmpty
          ? 'No styles.xml of the main source set (src/main) was given (only styles.xml of build-type source sets)'
          : 'No styles.xml was given';
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        '$where, so whether the app opts out is not known.',
        specs: [E.edgeDefault],
        check: 'Check whether NormalTheme in res/values/styles.xml has the item '
            'android:windowOptOutEdgeToEdgeEnforcement.',
      );
      return null;
    }
    final (themeName, clues) = theme();
    if (themeName == null) {
      var framework = inp.normalFramework ?? inp.frameworkTheme;
      final String reason;
      if (inp.ambiguousThemes.isNotEmpty) {
        final names = _ticked(inp.ambiguousThemes.map((t) => t.$1));
        reason = 'Several activities have a NormalTheme meta-data ($names) and none of them is the launcher, so it '
            'is not known which style to check for the opt-out.';
        framework = null;
      } else if (framework != null) {
        reason = 'FlutterActivity uses the theme `${framework.$1}`, which is not an app style, so styles.xml cannot '
            'tell whether the app opts out.';
      } else {
        reason = 'AndroidManifest.xml names no theme for FlutterActivity (a NormalTheme meta-data or '
            'android:theme), so it is not known which style to check for the opt-out.';
      }
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        reason,
        clues: inp.ambiguousThemes.isNotEmpty
            ? [for (final t in inp.ambiguousThemes) t.$2]
            : (framework != null ? [framework.$2] : const []),
        specs: [E.launchSwitch],
        check: inp.ambiguousThemes.isNotEmpty
            ? 'Find the FlutterActivity that runs, and check its NormalTheme style.'
            : (framework != null
                ? 'Check whether this theme has the opt-out item, and whether code changes the theme.'
                : 'Find the theme that FlutterActivity uses, and add the AndroidManifest.xml that holds the '
                    'activity.'),
      );
      return null;
    }
    final judged = <String, (String?, String?)>{
      for (final st in inp.styles) jsonEncode([st.qualifier, st.name]): (st.optOutRaw, st.parent),
    };
    final names = {for (final st in inp.styles) st.name};
    for (final st in inp.variantStyles) {
      final key = jsonEncode([st.qualifier, st.name]);
      if (!names.contains(st.name) || (judged.containsKey(key) && judged[key] == (st.optOutRaw, st.parent))) {
        continue; // a style main lacks, or the same opt-out and parent
      }
      _note('Line ${st.clue.line} of `${st.clue.file}` defines the style `${st.name}` differently in a build-type '
          'source set. The opt-out was judged from the styles of the main source set, so a build that uses this '
          'source set can differ.');
    }
    for (final clue in inp.mergeDirectives) {
      _note('Line ${clue.line} of `${clue.file}` has a manifest merger directive (such as tools:node). The merged '
          'result was not computed, so a build that uses this manifest can have another theme.');
    }
    for (final (other, clue) in inp.otherThemes) {
      _note('Line ${clue.line} of `${clue.file}` names the theme `$other`, but the theme of the main manifest, read '
          'first, was judged. A build that uses this manifest can differ.');
    }
    if (inp.normalTheme == null && inp.launchTheme != null) {
      _note('AndroidManifest.xml has no NormalTheme meta-data, so the style `$themeName`, which FlutterActivity '
          'keeps, was judged.');
    }
    final day = resolveOptOut(inp.styles, themeName, 'values', api);
    if (day == null) {
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        'The style `$themeName` that the app uses is not in the given res/values/styles.xml.',
        clues: clues,
        check: 'Find the definition of the style `$themeName` and check its opt-out item.',
      );
      return null;
    }
    final own = day.styles.first; // the theme as Android selects it (may be values-v21 etc.)
    if (day.value == true) return day;
    if (_truthy(day.unresolvedValue)) {
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        'The opt-out item in `${day.source}` is `${day.unresolvedValue}`, so it is not known whether it is true. '
            'With this item, the value of the parent style is not used.',
        clues: [...clues, day.clue!],
        specs: [E.optOutWorks],
        check: 'Check the value of the resource `${day.unresolvedValue}` (for example in res/values/bools.xml).',
      );
      return null;
    }
    if (_truthy(day.missingParent)) {
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        'The style `${day.missingParent}`, the parent of `$themeName`, is not in the given styles.xml, so it is '
            'not known whether the opt-out item is inherited.',
        clues: [...clues, own.clue],
        specs: [E.optOutParent],
        check: 'Add the styles.xml that defines the style `${day.missingParent}`.',
      );
      return null;
    }
    return day;
  }

  void _note(String note) {
    if (!notes.contains(note)) notes.add(note);
  }

  /// Returns true if the app opts out, false if not, null if unknown.
  bool? optOut() {
    final day = optOutState(api);
    if (day == null) return null;
    final (themeName, clues) = theme();
    final own = day.styles.first;
    final inherited = day.source != null && day.source != themeName;
    if (day.value == true) {
      final caveat = inputs.manifestProvided
          ? ''
          : ' (No AndroidManifest.xml was given, so whether the app uses this style was not checked.)';
      final where = inherited
          ? 'The style `$themeName` inherits the opt-out item from its parent `${day.source}`'
          : '`$themeName` has the opt-out item';
      add(
        'opt_out',
        optOutTitle,
        Verdict.notAffected,
        '$where, so on $android devices the app still draws outside the system bars. '
            'The docs call this a temporary workaround.$caveat',
        clues: [...clues, if (inherited) own.clue, day.clue!],
        specs: [E.optOutWorks, if (inherited) E.optOutParent, E.optOutTemporary],
        tests: [
          'On a $device emulator, check that the top content of the first screen does not go under the '
              'status bar.'
        ],
      );
      if (optOutVariants(themeName!)) {
        // Some configuration may lose the opt-out, so the checks that assume
        // edge-to-edge still run.
        return null;
      }
      return true;
    }
    final String reason;
    final List<Clue> extra;
    if (day.value == false) {
      reason = 'The opt-out item is set to `false`${inherited ? ' (inherited from `${day.source}`)' : ''}, so on '
          '${androidName(edgeToEdgeApi)} and later devices the app draws edge-to-edge.';
      extra = [day.clue!];
    } else {
      reason = 'The style `$themeName` and its parents have no opt-out item, so on ${androidName(edgeToEdgeApi)} '
          'and later devices the app draws edge-to-edge.';
      extra = [];
    }
    add(
      'opt_out',
      optOutTitle,
      Verdict.affected,
      reason,
      clues: [...clues, own.clue, ...extra],
      specs: [E.edgeDefault],
      tests: ['On a $device emulator, check whether the app draws behind the status and navigation bars.'],
    );
    return false;
  }

  /// Every device configuration other than the default that the supplied
  /// qualifier values can produce on a device that runs [api], smallest
  /// first, with the number of combinations. The list is null when the
  /// combinations exceed [maxConfigs].
  (List<Config>?, BigInt) variantConfigs(Set<String> unmodeled) {
    final values = <String, Set<Object>>{};
    for (final q in {for (final s in inputs.styles) s.qualifier}.difference(unmodeled)) {
      for (final MapEntry(key: kind, value: value) in qualifierParts(q).entries) {
        if (kind == 'version') continue; // every configuration runs the audited device API
        values.putIfAbsent(kind, () => <Object>{}).add(value);
      }
    }
    final kinds = values.keys.toList()..sort(pyCompare);

    // A device is always in day or night mode, so both are checked whenever
    // any directory uses the night qualifier, even when only values-notnight
    // is supplied. Other kinds may be unset.
    List<Object?> options(String kind) {
      if (kind == 'night') return const ['notnight', 'night'];
      return [null, ...values[kind]!.toList()..sort((a, b) => pyCompare('$a', '$b'))];
    }

    // A BigInt, as Python's int, so a large product cannot wrap under the cap.
    var combos = BigInt.one;
    for (final kind in kinds) {
      combos *= BigInt.from(options(kind).length);
    }
    if (combos > BigInt.from(maxConfigs)) return (null, combos);
    final defaultConfig = deviceConfig('values', api);
    var configs = [Config.of(defaultConfig)];
    for (final kind in kinds) {
      configs = [
        for (final c in configs)
          for (final v in options(kind)) v == null ? Config.of(c) : (Config.of(c)..[kind] = v),
      ];
    }
    final normalized = <Config>[];
    for (final c in configs) {
      final n = normalizeConfig(c, kinds.toSet());
      if (!_sameConfig(n, defaultConfig) && !normalized.any((m) => _sameConfig(m, n))) {
        normalized.add(n);
      }
    }
    // A stable sort by size, as Python's `sorted`.
    final order = [for (var i = 0; i < normalized.length; i++) i]..sort((a, b) {
        final bySize = normalized[a].length.compareTo(normalized[b].length);
        return bySize != 0 ? bySize : a.compareTo(b);
      });
    return ([for (final i in order) normalized[i]], combos);
  }

  /// Checks the other device configurations the supplied resources can
  /// produce. Returns whether it added a finding.
  ///
  /// The default result covers a day-mode device that runs [api]. Android
  /// resolves each style in the chain separately, so qualified variants of
  /// different ancestors can combine. Every combination of the supplied
  /// qualifier values is resolved; only the smallest configurations that lose
  /// the opt-out are reported.
  bool optOutVariants(String themeName) {
    final inp = inputs;
    final before = findings.length;
    final unchecked = uncheckedQualifiers({for (final s in inp.styles) s.qualifier});
    final unmodeled = unchecked.keys.toList()..sort(pyCompare);
    if (unmodeled.isNotEmpty) {
      final kindsText = ({for (final reasons in unchecked.values) ...reasons}.toList()..sort(pyCompare)).join(', ');
      add(
        'opt_out_variant',
        'Resource qualifiers not judged exactly',
        Verdict.needsCheck,
        'The given resources have qualifiers ($kindsText) whose Android selection rules this tool does not follow '
            'exactly: ${_ticked(unmodeled)}. Whether the styles of these directories change the opt-out was not '
            'checked.',
        clues: [
          for (final s in inp.styles)
            if (unmodeled.contains(s.qualifier)) s.clue,
        ].take(5).toList(),
        tests: [
          'On a $android device or emulator set up for these qualifiers (screen density, language), check the '
              'top of the first screen.'
        ],
        check: 'Check that the styles in these directories keep the opt-out.',
      );
    }
    final (configs, combos) = variantConfigs(unmodeled.toSet());
    if (configs == null) {
      add(
        'opt_out_variant',
        'Opt-out in other device configurations',
        Verdict.needsCheck,
        'The given resource qualifiers make $combos combinations, so not all were checked. The opt-out applies in '
            'the default configuration.',
        check: 'Check that the opt-out holds for each qualifier: language, dark mode, screen size, and so on.',
      );
      return true;
    }
    final reported = <(Config, String)>[];
    for (final config in configs) {
      final result = resolveOptOutFor(inp.styles, themeName, config);
      if (result == null || result.value == true) continue;
      final outcome = jsonEncode([
        _stylesKey(result),
        result.value,
        result.unresolvedValue,
        result.missingParent,
      ]);
      if (reported.any((r) => r.$2 == outcome && covers(r.$1, config))) {
        continue; // a smaller configuration with the same style chain already shows this
      }
      reported.add((config, outcome));
      final name = configName(config);
      final String detail;
      if (_truthy(result.unresolvedValue)) {
        detail = 'the opt-out item is `${result.unresolvedValue}`, which cannot be checked directly';
      } else if (result.value == false) {
        detail = 'the style `${result.source}` sets the opt-out item to `false`';
      } else if (_truthy(result.missingParent)) {
        detail = 'the parent style `${result.missingParent}` is not in the input, so it cannot be checked';
      } else {
        detail = 'there is no opt-out item';
      }
      final used = _used(result);
      final clues = _chainClues(result);
      if (config['night'] == 'night') {
        add(
          'opt_out_night',
          'Opt-out in the dark mode style',
          Verdict.needsCheck,
          'In `$name`, along the style chain that Android selects ($used), $detail. The $tgtLabel docs did not '
              'mention dark mode styles; later docs added that the same item goes there.',
          clues: clues,
          specs: [E.optOutNight],
          tests: [
            'Switch the device to dark mode and check the top of the first screen again on a $android '
                'emulator.'
          ],
          check: 'Check whether dark mode needs the opt-out too.',
        );
      } else {
        add(
          'opt_out_variant',
          'Opt-out in `$name`',
          Verdict.needsCheck,
          'The opt-out applies in the default configuration, but in `$name`, along the style chain that Android '
              'selects ($used), $detail. The $tgtLabel docs do not cover such resource variants, so check on a '
              'device.',
          clues: clues,
          tests: [
            'Set a $android emulator to the configuration `$name` and check the top of the first screen '
                'again.'
          ],
          check: 'Check whether `$name` needs the opt-out too.',
        );
      }
    }
    return findings.length > before;
  }

  void uiMode() {
    final inp = inputs;
    const title = 'SystemUiMode';
    if (!inp.dartProvided) {
      add(
        'ui_mode',
        title,
        Verdict.needsCheck,
        'No Dart code was given.',
        specs: [E.unsetMode],
        check: 'Find the calls to SystemChrome.setEnabledSystemUIMode in the app and add them.',
      );
      return;
    }
    final modes = <String, List<Clue>>{};
    for (final (mode, clue) in inp.uiModes) {
      modes.putIfAbsent(mode, () => []).add(clue);
    }
    if (modes.isEmpty) {
      add(
        'ui_mode',
        title,
        Verdict.needsCheck,
        'The given code has no setEnabledSystemUIMode call. An app without the call also changes to edge-to-edge '
            'by default.',
        specs: [E.unsetMode],
        check: 'Check the whole app for setEnabledSystemUIMode calls.',
      );
      return;
    }
    for (final MapEntry(key: mode, value: clues) in modes.entries) {
      if (mode == 'edgeToEdge') {
        add(
          'ui_mode_$mode',
          '$title: edgeToEdge',
          Verdict.notAffected,
          'The app already turns on SystemUiMode.edgeToEdge, so by the docs it is already migrated.',
          clues: clues,
          specs: [E.alreadyMigrated],
        );
      } else {
        modeFinding('$title: $mode', mode, clues);
      }
    }
  }

  void modeFinding(String title, String mode, List<Clue> clues) {
    add(
      'ui_mode_$mode',
      title,
      Verdict.affected,
      'The Flutter docs say that with targetSdk $edgeToEdgeApi or later, SystemUiMode.$mode must follow the '
          'edge-to-edge migration guide. $_modeCheck',
      clues: clues,
      specs: [modeSpec(mode)],
      tests: [modeTest(device, mode)],
    );
  }

  void layout() {
    final inp = inputs;
    const title = 'Layout near the system bars';
    if (!inp.dartProvided) {
      add(
        'layout',
        title,
        Verdict.needsCheck,
        'No Dart code was given.',
        specs: [E.edgeApi],
        check: 'Add the Scaffold and SafeArea code of the first screen.',
      );
      return;
    }
    if (inp.uiModes.any((m) => m.$1 == 'edgeToEdge')) {
      add(
        'layout',
        title,
        Verdict.notAffected,
        'The app already turns on edge-to-edge, so this change does not change the layout.',
        clues: [
          for (final (m, c) in inp.uiModes)
            if (m == 'edgeToEdge') c,
        ],
        specs: [E.alreadyMigrated],
      );
      return;
    }
    final tests = [
      'On a $device emulator, check that text and buttons at the top of the screen do not overlap the status bar, '
          'and that buttons at the bottom do not overlap the navigation bar (both 3-button and gesture).',
    ];
    if (inp.safeAreas.isNotEmpty) {
      add(
        'layout',
        title,
        Verdict.notAffected,
        'The given screens keep out of the system bars with SafeArea. Other screens were not checked.',
        clues: inp.safeAreas,
        specs: [E.safeArea],
        tests: tests,
      );
    } else if (inp.appBars.isNotEmpty) {
      add(
        'layout',
        title,
        Verdict.needsCheck,
        'AppBar pads the top by the status bar height, but the given code shows nothing for the navigation bar at '
            'the bottom.',
        clues: inp.appBars,
        specs: [E.appBarPrimary, E.edgeApi],
        tests: tests,
        check: 'Check whether the bottom of the screen has buttons or the end of a list.',
      );
    } else if (inp.scaffolds.isNotEmpty) {
      add(
        'layout',
        title,
        Verdict.affected,
        'The Scaffold body draws without SafeArea or AppBar, so under edge-to-edge the top content goes behind the '
            'status bar.',
        clues: inp.scaffolds,
        specs: [E.edgeApi, E.safeArea, E.safeAreaScaffold],
        tests: tests,
      );
    } else {
      add(
        'layout',
        title,
        Verdict.needsCheck,
        'The given code has no screen structure (Scaffold, SafeArea, AppBar).',
        specs: [E.edgeApi],
        tests: tests,
        check: 'Add the build method of the first screen.',
      );
    }
  }

  void overlayColors() {
    if (inputs.overlayColors.isEmpty) return;
    final f = add(
      'overlay_colors',
      'Status and navigation bar colors',
      Verdict.needsCheck,
      'The app sets system bar colors. The $tgtLabel docs do not say how these colors apply under edge-to-edge.',
      clues: inputs.overlayColors,
      specs: [E.overlayColorEdge],
      tests: ['On a $device emulator, check whether the status and navigation bars show the colors the app sets.'],
      check: 'The docs cannot tell; check on a device.',
    );
    // Absence of evidence is the point here; do not list it as a failure.
    f.missingEvidence.clear();
  }

  String get curLabel => cur.label;

  String get tgtLabel => tgt.label;

  /// The API level of the device the audit checks: the target's default.
  int get api => tgt.defaultTargetSdk;

  String get android => androidName(api);

  String get device => '$android (API $api)';

  /// Reports a configuration where the launch theme's opt-out differs from
  /// the app theme's: the launch screen then draws differently from the app
  /// screen.
  void launchTheme() {
    final inp = inputs;
    final normalTheme = inp.normalTheme;
    final launch = inp.launchTheme;
    if (normalTheme == null || launch == null || !inp.stylesProvided) return;
    final (normalName, normalClue) = normalTheme;
    final (launchName, launchClue) = launch;
    if (normalName == launchName) return;
    final unchecked = uncheckedQualifiers({for (final s in inp.styles) s.qualifier}).keys.toSet();
    final (variants, combos) = variantConfigs(unchecked);

    /// Both resolutions when both are known, else null. A null [config]
    /// is the default configuration.
    (OptOutResolution, OptOutResolution)? compare(Config? config) {
      OptOutResolution? resolve(String name) =>
          config == null ? resolveOptOut(inp.styles, name, 'values', api) : resolveOptOutFor(inp.styles, name, config);
      final normal = resolve(normalName);
      final launch = resolve(launchName);
      if (normal == null || launch == null) return null;
      if ([normal, launch].any((r) => _truthy(r.unresolvedValue) || _truthy(r.missingParent))) {
        return null;
      }
      return (normal, launch);
    }

    final configs = <(String?, Config?)>[
      (null, null),
      for (final c in variants ?? const <Config>[]) (configName(c), c),
    ];
    (String?, OptOutResolution, OptOutResolution)? found;
    for (final (label, config) in configs) {
      final pair = compare(config);
      if (pair != null && launchDiffers(pair.$1.value == true, pair.$2.value == true)) {
        found = (label, pair.$1, pair.$2);
        break;
      }
    }
    if (found == null) {
      // Other configurations were not compared; say so only when the default
      // was compared and showed nothing.
      if (variants == null && compare(null) != null) {
        launchUnchecked(launchName, normalName, combos, [launchClue, normalClue]);
      }
      return;
    }
    final (label, normal, launchResult) = found;
    final where = label == null ? 'in the default configuration' : 'in `$label`';
    final (reason, specs, check) = launchMessage(where, normalName, launchName, launchResult.value == true);
    add(
      'launch_theme',
      'Opt-out of the launch theme',
      Verdict.needsCheck,
      conditional ? 'If targetSdk becomes ${tgt.defaultTargetSdk}: $reason' : reason,
      clues: _unique([
        launchClue,
        normalClue,
        for (final r in [launchResult, normal]) ...r.styles.map((s) => s.clue),
        for (final r in [launchResult, normal])
          if (r.clue != null) r.clue!,
      ]),
      specs: specs,
      tests: [
        'On a $device emulator, start the app and compare the status bar area of the launch screen and of the '
            'first screen.'
      ],
      check: check,
    );
  }

  bool launchDiffers(bool normal, bool launch) => normal != launch;

  void launchUnchecked(String launchName, String normalName, BigInt combos, List<Clue> clues) {
    final prefix = conditional ? 'If targetSdk becomes ${tgt.defaultTargetSdk}: ' : '';
    add(
      'launch_theme',
      'Opt-out of the launch theme',
      Verdict.needsCheck,
      '${prefix}In the default configuration, the launch screen style `$launchName` and the app screen style '
          '`$normalName` show no difference to report. But the resource qualifiers make $combos combinations, so other '
          'device configurations were not compared.',
      clues: clues,
      specs: launchSpecs,
      check: launchUncheckedCheck,
    );
  }

  List<String> get launchSpecs => [E.launchSwitch];

  String get launchUncheckedCheck =>
      'Check that the two styles have the same opt-out item in other configurations, such as dark mode.';

  (String, List<String>, String) launchMessage(String where, String normalName, String launchName, bool launchOpted) {
    final (has, lacks) = launchOpted ? (launchName, normalName) : (normalName, launchName);
    return (
      'On a $device device $where, the style `$has` has the opt-out item but `$lacks` does not. The launch screen '
          'draws with `$launchName`, and after it goes, Flutter switches to `$normalName`. So the launch screen '
          'and the app screen can treat the system bars differently.',
      launchSpecs,
      'To draw the launch screen like the app screen, give both styles the same opt-out item.',
    );
  }

  void run() {
    if (!targetSdk()) return;
    final opted = optOut();
    launchTheme();
    if (opted == true) return;
    uiMode();
    layout();
    overlayColors();
  }
}

/// Rules for an upgrade that moves the default targetSdk from 35 to 36.
///
/// Only Android 16 devices behave differently: Android 15 and earlier devices
/// treat targetSdk 35 and 36 the same. So the opt-out is read on an API 36
/// device. Before the upgrade it still applied there; after it, Android 16
/// ignores it. An app whose API 36 style has no opt-out already drew
/// edge-to-edge on Android 16 and does not change. For an app that loses the
/// opt-out, the checks that assume edge-to-edge run, and the item is reported
/// because the later docs warn that it may crash the app.
class Android16Auditor extends Auditor {
  Android16Auditor(super.cur, super.tgt, super.inputs, {super.maxConfigs});

  @override
  String get alreadyState => 'Android 16 devices already ignored the opt-out.';

  @override
  List<String> get launchSpecs => [A16.optOutIgnored, E.launchSwitch];

  @override
  String get launchUncheckedCheck =>
      'Check whether only the launch screen style has the opt-out item in other configurations, such as dark mode. '
      'If it has, targetSdk 36 ignores that opt-out and the launch screen changes to edge-to-edge.';

  // After the upgrade Android 16 ignores both opt-outs. The launch screen
  // changes only when its own theme opts out; the app theme's loss is the
  // opt_out finding.
  @override
  bool launchDiffers(bool normal, bool launch) => launch && !normal;

  @override
  (String, List<String>, String) launchMessage(String where, String normalName, String launchName, bool launchOpted) {
    return (
      'On a $device device $where, the launch screen style `$launchName` has the opt-out item, but the app screen '
          'style `$normalName` does not. When targetSdk becomes $api, Android 16 devices ignore this opt-out, so '
          'the launch screen also draws edge-to-edge, like the app screen.',
      launchSpecs,
      'Check that the launch screen may draw behind the status and navigation bars.',
    );
  }

  @override
  String get targetDefaultSpec => A16.targetDefault;

  @override
  String get alreadySpec => A16.optOutIgnored;

  /// Returns true if the upgrade leaves the app as it was (stop), false if
  /// Android 16 changes it, null if unknown.
  @override
  bool? optOut() {
    final day = optOutState(api);
    final (themeName, clues) = theme();
    if (themeName == null) return null;
    final unchecked = uncheckedQualifiers({for (final s in inputs.styles) s.qualifier}).keys.toSet();
    final (configs, combos) = variantConfigs(unchecked);
    final opted = <String, _Group>{};
    final unknown = <String, _Group>{};
    for (final config in configs ?? const <Config>[]) {
      final result = resolveOptOutFor(inputs.styles, themeName, config);
      if (result == null) continue;
      final Map<String, _Group> groups;
      if (result.value == true) {
        groups = opted;
      } else if (_truthy(result.unresolvedValue) || _truthy(result.missingParent)) {
        groups = unknown;
      } else {
        continue;
      }
      final chain = jsonEncode([_stylesKey(result), result.unresolvedValue, result.missingParent]);
      final group = groups.putIfAbsent(chain, () => _Group(_stylesKey(result), result));
      if (!group.configs.any((c) => covers(c, config))) {
        group.configs.add(config); // a smaller configuration may show this chain already
      }
    }
    List<String> namesOf(_Group g) => [for (final c in g.configs) configName(c)];
    if (day == null) {
      // The default stays "needs check"; a configuration known to opt out is
      // still reported.
      if (opted.isNotEmpty) {
        lostOptOut(
          [for (final g in opted.values) (namesOf(g), g.result)],
          themeName,
          clues,
          key: 'opt_out_variant',
        );
        return false;
      }
      return null;
    }
    if (day.value == true || opted.isNotEmpty) {
      final defaultChain = _stylesKey(day);
      final groups = <(List<String>?, OptOutResolution)>[
        if (day.value == true) (null, day),
        for (final g in opted.values)
          if (!(day.value == true && g.stylesKey == defaultChain)) (namesOf(g), g.result),
      ];
      lostOptOut(groups, themeName, clues);
      return false;
    }
    final own = day.styles.first;
    final used = _used(day);
    final defaultText = day.value == false
        ? 'In the style that the default configuration of a $device device selects ($used), the opt-out item is set '
            'to `false`.'
        : 'The style that the default configuration of a $device device selects ($used) has no opt-out item.';
    final defaultClues = [...clues, own.clue, if (day.value == false) day.clue!];
    final openParts = <String>[];
    final openClues = <Clue>[];
    if (configs == null) {
      openParts.add('The resource qualifiers make $combos combinations, so other device configurations were not '
          'checked.');
    }
    for (final g in unknown.values) {
      final names = _ticked(namesOf(g));
      final r = g.result;
      if (_truthy(r.unresolvedValue)) {
        openParts.add('In $names, the opt-out item of the style is the resource `${r.unresolvedValue}`, which '
            'cannot be checked.');
      } else {
        openParts.add('In $names, the parent style `${r.missingParent}` is not in the input, so the style cannot be '
            'checked.');
      }
      openClues.addAll(_chainClues(r));
    }
    final (caveat, uncheckedClues) = uncheckedCaveat();
    if (openParts.isNotEmpty || caveat.isNotEmpty) {
      add(
        'opt_out',
        optOutTitle,
        Verdict.needsCheck,
        [
          '$defaultText This configuration drew edge-to-edge before the upgrade.',
          ...openParts,
          pyStrip(caveat),
          'If the opt-out applies in a configuration that was not checked, Android 16 devices in that configuration '
              'ignore it once targetSdk becomes $api.',
        ].where((part) => part.isNotEmpty).join(' '),
        clues: [...defaultClues, ...openClues, ...uncheckedClues],
        specs: [A16.optOutIgnored],
        tests: [
          'On a $device emulator in that configuration, check whether the top of the first screen goes behind '
              'the status bar.'
        ],
        check: 'Check the opt-out item in the styles of the configurations that were not checked.',
      );
      return null;
    }
    final others = configs != null && configs.isNotEmpty
        ? ' The other device configurations in the input have no opt-out item.'
        : '';
    add(
      'opt_out',
      optOutTitle,
      Verdict.notAffected,
      '$defaultText Since before the upgrade (targetSdk $edgeToEdgeApi), the app drew edge-to-edge on Android 16 '
          'devices too.$others This upgrade changes nothing.',
      clues: defaultClues,
      specs: [E.edgeDefault],
    );
    notes.add('The app was edge-to-edge before the upgrade, so the other items are not counted as effects of this '
        'upgrade.');
    return true;
  }

  /// Reports an opt-out that Android 16 devices apply now and ignore after the
  /// upgrade. Each group is a style chain that opts out, with the device
  /// configurations that select it (null for the default).
  void lostOptOut(
    List<(List<String>?, OptOutResolution)> groups,
    String themeName,
    List<Clue> clues, {
    String key = 'opt_out',
  }) {
    final chainClues = _unique([for (final (_, r) in groups) ..._chainClues(r)]);
    final chains = [for (final (names, r) in groups) (names, _used(r), r)];
    String listed(Iterable<(List<String>?, String, OptOutResolution)> items) =>
        items.map((c) => '${c.$1!.map((n) => '`$n`').join(', ')} (${c.$2})').join('; ');
    final (names, _, result) = chains.first;
    final String now;
    final String testWhere;
    if (names == null) {
      final own = result.styles.first;
      final String where;
      if (result.source != null && result.source != themeName) {
        where = 'The style `${own.qualifier}/$themeName` that a $device device selects inherits the opt-out item '
            'from its parent `${result.source}`,';
      } else {
        where = 'The style `${own.qualifier}/$themeName` that a $device device selects has the opt-out item,';
      }
      var text = '$where so for now the app draws outside the system bars on Android 16 devices too.';
      if (chains.length > 1) {
        text += ' Other configurations also select style chains with the opt-out item: ${listed(chains.skip(1))}.';
      }
      now = text;
      testWhere = 'On a $device emulator,';
    } else {
      final defaultText = key != 'opt_out'
          ? 'the default configuration was not checked'
          : 'the default configuration has no opt-out item';
      now = 'On a $device device, $defaultText, but the style chains '
          'that these configurations select have the opt-out item: ${listed(chains)}. For now Android 16 devices in '
          'these configurations draw outside the system bars.';
      testWhere = 'On a $device emulator set to that configuration (dark mode, for example),';
    }
    add(
      key,
      key == 'opt_out' ? optOutTitle : 'Opt-out in other device configurations',
      Verdict.affected,
      '$now When targetSdk becomes $api, Android 16 devices ignore the opt-out and the app draws edge-to-edge.',
      clues: _unique([...clues, ...chainClues]),
      specs: [A16.optOutIgnored],
      tests: [
        '$testWhere open the Flutter 3.32 build and the Flutter 3.35 build, and compare whether the app '
            'draws behind the status and navigation bars.'
      ],
    );
    final (caveat, uncheckedClues) = uncheckedCaveat();
    final sources = chains.map((c) => '${c.$2} (`${c.$3.source}`)').join(', ');
    final configNames = [for (final c in chains) ...?c.$1];
    add(
      'opt_out_android16',
      'Opt-out item on ${androidName(api)} devices',
      Verdict.needsCheck,
      'The style chains that a $device device selects still have the opt-out item: $sources. Later docs say that '
          'opting out this way on Android 16 or later can crash the app, and that version-specific resources avoid it. '
          '${_v36Advice(chains.map((c) => c.$3))}$caveat',
      clues: [...chainClues, ...uncheckedClues],
      specs: [A16.optOutCrash],
      tests: [
        if (chains.any((c) => c.$1 == null))
          'On a $device emulator, start the app and check that it opens the first screen without a crash.',
        if (configNames.isNotEmpty)
          'On a $device emulator set to each configuration that selects ${_ticked(configNames)} (dark mode, for '
              'example), start the app and check that it opens the first screen without a crash.',
      ],
      check: 'Consider removing the opt-out item from the styles that API 36 and later devices use.',
    );
  }

  /// A sentence naming the style directories this resolver does not judge,
  /// and their clues. Directories such as `values-35` (the name the later docs
  /// use) get the platform version qualifier format.
  (String, List<Clue>) uncheckedCaveat() {
    final styles = inputs.styles;
    final unchecked = uncheckedQualifiers({for (final s in styles) s.qualifier}).keys.toList()..sort(pyCompare);
    if (unchecked.isEmpty) return ('', const []);
    var caveat = ' This judgment does not consider the directories ${_ticked(unchecked)}.';
    for (final q in unchecked) {
      final m = RegExp(r'^values-([0-9]+)$').firstMatch(q);
      if (m != null) {
        caveat += ' A platform version qualifier takes a `v`, as in `values-v${m[1]}`, so `$q` is not a '
            'version-specific resource. `values-v35` applies on API 35 and later devices, `values-v36` on API 36 and '
            'later.';
      }
    }
    return (
      caveat,
      [
        for (final s in styles)
          if (unchecked.contains(s.qualifier)) s.clue,
      ].take(5).toList(),
    );
  }

  @override
  void modeFinding(String title, String mode, List<Clue> clues) {
    add(
      'ui_mode_$mode',
      title,
      Verdict.affected,
      'The Flutter docs say that from targetSdk $api, Android ignores SystemUiMode.$mode on ${androidName(api)} '
          'devices, and an opt-out cannot bring it back. $_modeCheck',
      clues: clues,
      specs: [modeIgnoredSpec(mode), A16.modesNoOptOut],
      tests: [modeTest(device, mode)],
    );
  }

  @override
  void overlayColors() {
    if (inputs.overlayColors.isEmpty) return;
    add(
      'overlay_colors',
      'Status and navigation bar colors',
      Verdict.affected,
      'The app sets system bar colors. From targetSdk $api the app cannot opt out, so on ${androidName(api)} '
          'devices statusBarColor and systemNavigationBarColor do not work.',
      clues: inputs.overlayColors,
      specs: [A16.overlayColorApi36],
      tests: ['On a $device emulator, check whether the status and navigation bars show the colors the app sets.'],
    );
  }
}

Auditor Function(Release, Release, AppInputs, {int maxConfigs}) auditorClass(Release release) {
  if (release.defaultTargetSdk > edgeToEdgeApi) return Android16Auditor.new;
  return Auditor.new;
}

/// Audits an upgrade from Flutter [current] to [target]. Throws
/// [UnsupportedVersion] when the range is not supported.
EdgeToEdgeReport audit(
  String current,
  String target,
  AppInputs inputs, {
  int maxConfigs = Auditor.defaultMaxConfigs,
}) {
  final (cur, tgt) = checkRange(current, target);
  final auditor = auditorClass(tgt)(cur, tgt, inputs, maxConfigs: maxConfigs);
  auditor.run();
  return EdgeToEdgeReport(current, target, inputs.files, auditor.findings, auditor.notes);
}
