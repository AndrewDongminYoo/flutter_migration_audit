/// Android resource qualifiers, and the opt-out a style resolves to on a
/// device configuration. A port of the resolver in the removed Python `signals.py`.
///
/// A configuration maps a qualifier kind to a value: an `int` for the
/// threshold kinds and the screen size, else a `String`. Its order matters
/// for unknown qualifiers, which [configName] writes in order.
library;

import 'python_text.dart';
import 'signals.dart';

typedef Config = Map<String, Object>;

/// Android resource qualifiers in precedence order. A resource directory's
/// qualifiers must all match the device configuration; among the matching
/// directories, Android eliminates candidates one qualifier type at a time
/// in this order.
/// https://developer.android.com/guide/topics/resources/providing-resources#BestMatch
///
/// Known difference: Python's `\d` also matches digits beyond ASCII; these
/// patterns take ASCII digits only.
final List<(String, RegExp)> qualifierKinds = [
  for (final (kind, pattern) in const [
    ('mcc', r'mcc[0-9]+'),
    ('mnc', r'mnc[0-9]+'),
    ('layoutdir', r'ldrtl|ldltr'),
    ('sw', r'sw[0-9]+dp'),
    ('w', r'w[0-9]+dp'),
    ('h', r'h[0-9]+dp'),
    ('size', r'small|normal|large|xlarge'),
    ('long', r'long|notlong'),
    ('round', r'round|notround'),
    ('gamut', r'widecg|nowidecg'),
    ('hdr', r'highdr|lowdr'),
    ('orientation', r'port|land'),
    ('uimode', r'car|desk|television|appliance|watch|vrheadset'),
    ('night', r'night|notnight'),
    ('density', r'ldpi|mdpi|hdpi|xhdpi|xxhdpi|xxxhdpi|nodpi|tvdpi|anydpi|[0-9]+dpi'),
    ('touch', r'notouch|finger'),
    ('keys', r'keysexposed|keyshidden|keyssoft'),
    ('input', r'nokeys|qwerty|12key'),
    ('navexp', r'navexposed|navhidden'),
    ('nav', r'nonav|dpad|trackball|wheel'),
    ('version', r'v[0-9]+'),
    ('locale', '[a-z]{2,3}|r[a-z]{2}|b\\+[$pyWordChars+]+'),
  ])
    (kind, pyRegExp('^(?:$pattern)\$')),
];

const precedence = [
  'mcc',
  'mnc',
  'locale',
  'layoutdir',
  'sw',
  'w',
  'h',
  'size',
  'long',
  'round',
  'gamut',
  'hdr',
  'orientation',
  'uimode',
  'night',
  'density',
  'touch',
  'keys',
  'input',
  'navexp',
  'nav',
  'version',
];

/// Default device API for a configuration. The audit passes the API of the
/// device it checks; directories for later versions (values-v36 on an API 35
/// device) never apply.
const deviceApi = 35;

/// Qualifiers that name a minimum value: a directory applies when the device
/// value is at least this, and the largest such threshold wins. Screen size
/// behaves the same way: a device falls back to resources for smaller sizes.
const thresholdKinds = {'version', 'sw', 'w', 'h', 'size'};

/// A threshold value as Python's `int` reads [digits]: an `int`, or a
/// `BigInt` when the number does not fit in 64 bits. Compare them with
/// [_greater] only.
Object _threshold(String digits) {
  final value = BigInt.parse(digits);
  return value.isValidInt ? value.toInt() : value;
}

bool _isThreshold(Object? value) => value is int || value is BigInt;

BigInt _big(Object value) => value is BigInt ? value : BigInt.from(value as int);

/// Whether threshold [a] is above threshold [b].
bool _greater(Object a, Object b) => a is int && b is int ? a > b : _big(a) > _big(b);

/// Whether threshold [a] is at least threshold [b]. Each is an `int` or a
/// `BigInt`, as [qualifierParts] gives them.
bool thresholdAtLeast(Object a, Object b) => !_greater(b, a);
const screenSizes = {'small': 1, 'normal': 2, 'large': 3, 'xlarge': 4};
final screenSizeNames = {for (final e in screenSizes.entries) e.value: e.key};

/// The default configuration is an ordinary phone. Android treats a
/// resource without a size as `normal` on a device that is at least
/// `normal`, so there values beats values-small (ResTable_config::isBetterThan
/// in AOSP's ResourceTypes.cpp).
const normalSize = 2;

/// Brings `b+en+US` and `en-rUS` to one form (`en-rUS`); a script is kept as
/// its own part (`b+zh+Hant+TW` becomes `zh-Hant-rTW`). A tag with other
/// subtags, such as a variant (`b+en+US+POSIX`), is returned unchanged: this
/// resolver does not compare them, and the tag must stay distinct.
String canonicalLocale(String value) {
  if (!value.startsWith('b+')) return value;
  var lang = '';
  String? script;
  String? region;
  final subs = value.substring(2).split('+');
  for (var i = 0; i < subs.length; i++) {
    final sub = subs[i];
    final length = pyLength(sub);
    if (i == 0) {
      lang = sub.toLowerCase();
    } else if (i == 1 && length == 4 && pyIsAlpha(sub)) {
      script = pyTitleWord(sub);
    } else if (region == null && ((length == 2 && pyIsAlpha(sub)) || (length == 3 && pyIsAsciiDigits(sub)))) {
      region = sub.toUpperCase();
    } else {
      return value;
    }
  }
  return [lang, if (script != null) script, if (region != null) 'r$region'].join('-');
}

/// Splits a canonical locale into (language, script, region).
(String, String?, String?) localeParts(String value) {
  final parts = value.split('-');
  final rest = parts.skip(1);
  // Scripts are title case (`Hant`); regions carry a lowercase `r` (`r419`).
  final script = rest.where((s) => pyLength(s) == 4 && pyIsUpperChar(s[0])).firstOrNull;
  final region = rest.where((s) => s.startsWith('r') && pyLength(s) > 1).map((s) => s.substring(1)).firstOrNull;
  return (parts.first, script, region);
}

/// Renders a canonical locale as a directory qualifier. The legacy form
/// (`en-rUS`) has no script and only two-letter regions; anything else is
/// written in BCP-47 form (`b+es+419`).
String localeQualifier(String value) {
  final (lang, script, region) = localeParts(value);
  if (script == null && (region == null || pyIsAlpha(region))) return value;
  return ['b', lang, if (script != null) script, if (region != null) region].join('+');
}

final _legacyRegion = RegExp(r'^r[a-z]{2}$');
final _language = RegExp(r'^[a-z]{2,3}$');

/// Parses `values-zh-rCN-night-v35` into
/// `{locale: zh-rCN, night: night, version: 35}`.
///
/// Android ignores the case of qualifier values (it lowercases the directory
/// name), so tokens are compared in lowercase. A legacy region (`rUS`) is
/// told from a three-letter language (`rus`) by position: it follows a
/// language token.
Config qualifierParts(String qualifier) {
  final parts = <String, Object>{};
  var afterLanguage = false;
  for (final token in qualifier.split('-').skip(1)) {
    final low = token.toLowerCase();
    final followsLanguage = afterLanguage;
    afterLanguage = false;
    var matched = false;
    for (final (kind, pattern) in qualifierKinds) {
      if (!pattern.hasMatch(low)) continue;
      if (kind == 'locale') {
        if (low.startsWith('b+')) {
          // canonicalLocale fixes the case of each subtag.
          parts[kind] = 'b+${token.substring(2)}';
        } else if (followsLanguage && _legacyRegion.hasMatch(low)) {
          parts[kind] = '${parts[kind]}-r${low.substring(1).toUpperCase()}';
        } else if (!parts.containsKey('locale') && _language.hasMatch(low)) {
          parts[kind] = low;
          afterLanguage = true;
        } else {
          continue;
        }
      } else if (kind == 'size') {
        parts[kind] = screenSizes[low]!;
      } else if (thresholdKinds.contains(kind)) {
        parts[kind] = _threshold(low.replaceAll(RegExp(r'[^0-9]'), ''));
      } else {
        parts[kind] = low;
      }
      matched = true;
      break;
    }
    if (!matched) parts['unknown:$token'] = token;
  }
  final locale = parts['locale'];
  if (locale is String) parts['locale'] = canonicalLocale(locale);
  return parts;
}

/// Languages Android treats as one (langsAreEquivalent in AOSP's
/// ResourceTypes.cpp): a fil device uses values-tl, and the reverse.
const equivalentLanguages = [
  {'fil', 'tl'},
];

/// One code for a group of equivalent languages (`tl` becomes `fil`).
String languageKey(String lang) {
  for (final group in equivalentLanguages) {
    if (group.contains(lang)) {
      return (group.toList()..sort()).first;
    }
  }
  return lang;
}

bool sameLanguage(String a, String b) => languageKey(a) == languageKey(b);

/// Qualifiers whose Android matching this resolver does not model. Density
/// picks the closest bucket, prefers scaling a higher density down, and
/// treats nodpi and anydpi specially. Directories using them are reported as
/// unchecked instead. See docs/resource-qualifiers.md.
const unmodeledKinds = {'density'};

Set<String> unmodeledQualifiers(String qualifier) {
  final out = <String>{};
  for (final MapEntry(key: kind, value: value) in qualifierParts(qualifier).entries) {
    if (unmodeledKinds.contains(kind)) {
      out.add(kind);
    } else if (kind == 'locale' && '$value'.startsWith('b+')) {
      // Left unchanged by canonicalLocale: a variant or other subtag.
      out.add('BCP-47 variant');
    } else if (kind == 'locale' && localeParts('$value').$2 != null) {
      // Android infers a script for every device locale (zh-TW is Hant);
      // without that inference the match would be a guess.
      out.add('BCP-47 script');
    } else if (kind.startsWith('unknown:')) {
      out.add('unknown qualifier $value');
    }
  }
  return out;
}

/// Directories this resolver does not judge, with the reasons.
///
/// Besides the per-directory reasons of [unmodeledQualifiers], a regional
/// directory is unchecked when its language also appears with another
/// region. Android does not require the region to match when the scripts
/// agree, so an es-US device can take values-b+es+419; the better region is
/// then chosen by CLDR region distance, which this resolver does not model.
Map<String, Set<String>> uncheckedQualifiers(Set<String> qualifiers) {
  final out = {for (final q in qualifiers) q: unmodeledQualifiers(q)};
  final regional = <String, Map<String, String>>{};
  for (final q in qualifiers) {
    final locale = qualifierParts(q)['locale'];
    if (locale is! String || out[q]!.isNotEmpty) continue;
    final (lang, _, region) = localeParts(locale);
    if (region != null) {
      regional.putIfAbsent(languageKey(lang), () => {})[q] = region;
    }
  }
  for (final dirs in regional.values) {
    if (dirs.values.toSet().length > 1) {
      for (final q in dirs.keys) {
        out[q]!.add('region fallback');
      }
    }
  }
  return {
    for (final e in out.entries)
      if (e.value.isNotEmpty) e.key: e.value,
  };
}

/// The device configuration that [qualifier] describes, on a device that
/// runs [api]. A device is always in day or night mode, so an unspecified
/// mode means `notnight`, and always has a screen size, so an unspecified
/// size means `normal`.
Config deviceConfig(String qualifier, [int api = deviceApi]) {
  final config = qualifierParts(qualifier);
  config['version'] = api;
  config.putIfAbsent('night', () => 'notnight');
  config.putIfAbsent('size', () => normalSize);
  return config;
}

/// Makes a generated configuration physically possible. A device's current
/// width and height are never below its smallest width, so where the
/// supplied resources use `w`/`h` qualifiers they are raised to `sw`.
Config normalizeConfig(Config config, Set<String> kinds) {
  final sw = config['sw'];
  if (!_isThreshold(sw)) return config;
  final out = Config.of(config);
  for (final k in const ['w', 'h']) {
    if (kinds.contains(k)) {
      final have = out[k] ?? sw!;
      out[k] = _greater(have, sw!) ? have : sw;
    }
  }
  return out;
}

/// Renders a device configuration as a resource directory name (version
/// omitted).
String configName(Config config) {
  final tokens = <String>[];
  for (final kind in precedence) {
    if (kind == 'version' ||
        !config.containsKey(kind) ||
        (kind == 'night' && config[kind] == 'notnight') ||
        (kind == 'size' && config[kind] == normalSize)) {
      continue;
    }
    final value = config[kind]!;
    if (kind == 'sw' || kind == 'w' || kind == 'h') {
      tokens.add('$kind${value}dp');
    } else if (kind == 'size') {
      tokens.add(screenSizeNames[value]!);
    } else if (kind == 'locale') {
      tokens.add(localeQualifier(value as String));
    } else {
      tokens.add('$value');
    }
  }
  tokens.addAll([
    for (final e in config.entries)
      if (e.key.startsWith('unknown:')) '${e.value}',
  ]);
  return ['values', ...tokens].join('-');
}

bool _matches(Config directory, Config config) {
  for (final MapEntry(key: kind, value: value) in directory.entries) {
    if (thresholdKinds.contains(kind)) {
      final have = config[kind];
      if (!_isThreshold(have) || _greater(value, have!)) return false;
    } else if (kind == 'locale') {
      final want = config['locale'];
      if (want is! String) return false;
      final (lang, script, region) = localeParts(value as String);
      final (wLang, wScript, wRegion) = localeParts(want);
      // A part the directory leaves out matches any device value.
      if (!sameLanguage(lang, wLang) ||
          (script != null && script != wScript) ||
          (region != null && region != wRegion)) {
        return false;
      }
    } else if (config[kind] != value) {
      return false;
    }
  }
  return true;
}

int _specificity(Config d) {
  final (_, script, region) = localeParts(d['locale']! as String);
  return (script != null ? 1 : 0) + (region != null ? 1 : 0);
}

int _max(Iterable<int> values) => values.reduce((a, b) => a > b ? a : b);

/// Android's best-matching resource directory among [qualifiers].
String? bestMatch(Iterable<String> qualifiers, Config config) {
  var candidates = [
    for (final q in qualifiers) (q, qualifierParts(q)),
  ].where((c) => _matches(c.$2, config)).toList();
  for (final kind in precedence) {
    if (!candidates.any((c) => c.$2.containsKey(kind))) continue;
    var withKind = candidates.where((c) => c.$2.containsKey(kind)).toList();
    if (kind == 'size') {
      // Unlike other qualifiers, an unqualified size is not eliminated: it
      // counts as `normal` on a device that is at least `normal`. On a tie
      // the explicit size wins (values-normal over values).
      final device = (config['size'] ?? normalSize) as int;
      final unset = device >= normalSize ? normalSize : 0;
      final sizes = [
        for (final c in candidates) (c, (c.$2['size'] ?? unset) as int),
      ];
      final top = _max(sizes.map((s) => s.$2));
      final atTop = [
        for (final s in sizes)
          if (s.$2 == top) s.$1,
      ];
      final explicit = atTop.where((c) => c.$2.containsKey('size')).toList();
      withKind = explicit.isNotEmpty ? explicit : atTop;
    } else if (thresholdKinds.contains(kind)) {
      final top = withKind.map((c) => c.$2[kind]!).reduce((a, b) => _greater(a, b) ? a : b);
      withKind = withKind.where((c) => c.$2[kind] == top).toList();
    } else if (kind == 'locale') {
      // All remaining locales match. The most specific locale wins; among
      // equally specific ones of equivalent languages, the device's own code
      // wins last (isLocaleBetterThan in AOSP).
      final top = _max(withKind.map((c) => _specificity(c.$2)));
      withKind = withKind.where((c) => _specificity(c.$2) == top).toList();
      final want = localeParts('${config['locale'] ?? 'None'}').$1;
      final exact = withKind.where((c) => localeParts(c.$2['locale']! as String).$1 == want).toList();
      if (exact.isNotEmpty) withKind = exact;
    }
    candidates = withKind;
  }
  return candidates.isEmpty ? null : candidates.first.$1;
}

/// Android rule: an explicit `parent` attribute wins; otherwise a dotted
/// name (`NormalTheme.Video`) inherits from its prefix (`NormalTheme`).
String? implicitParent(Style style) {
  final parent = style.parent;
  if (parent != null) {
    if (parent.startsWith('@android:') || parent.startsWith('android:')) {
      return null; // framework style: not in the app's resources
    }
    return parent.startsWith('@style/') ? parent.substring(7) : parent;
  }
  final dot = style.name.lastIndexOf('.');
  return dot >= 0 ? style.name.substring(0, dot) : null;
}

class OptOutResolution {
  OptOutResolution({
    required this.value,
    required this.clue,
    required this.source,
    required this.chain,
    this.missingParent,
    this.unresolvedValue,
    this.styles = const [],
  });

  /// True or false if some style in the chain sets the item.
  final bool? value;

  /// Where the deciding item is.
  final Clue? clue;

  /// The name of the style that sets it.
  final String? source;

  /// The styles visited, starting with the requested one.
  final List<String> chain;

  /// A local parent that was not provided.
  final String? missingParent;

  /// The deciding item is not a literal (for example `@bool/x`), so its
  /// value is unknown. It still stops inheritance, as in Android.
  final String? unresolvedValue;

  /// The resolved styles, in chain order.
  final List<Style> styles;

  Map<String, Object?> toJson() => {
        'chain': chain,
        'clue': clue?.toJson(),
        'missing_parent': missingParent,
        'source': source,
        'styles': [for (final s in styles) s.toJson()],
        'unresolved_value': unresolvedValue,
        'value': value,
      };
}

/// Follows the style's parents until one sets the opt-out item, on the
/// device that [qualifier] describes (such as `values`, `values-night`, or
/// `values-zh-night`) running [api]. Each style in the chain, parents
/// included, is taken from its own best-matching resource directory, as
/// Android does. Returns null if the requested style itself is not provided.
OptOutResolution? resolveOptOut(
  List<Style> styles,
  String name,
  String qualifier, [
  int api = deviceApi,
]) =>
    resolveOptOutFor(styles, name, deviceConfig(qualifier, api));

/// [resolveOptOut] for a complete device configuration.
OptOutResolution? resolveOptOutFor(
  List<Style> styles,
  String name,
  Config config,
) {
  Style? find(String n) {
    final defined = {
      for (final s in styles)
        if (s.name == n) s.qualifier,
    };
    final q = bestMatch(defined, config);
    return styles.where((s) => s.name == n && s.qualifier == q).firstOrNull;
  }

  final chain = <String>[];
  final resolved = <Style>[];
  String? current = name;
  while (current != null && current.isNotEmpty && !chain.contains(current)) {
    final style = find(current);
    if (style == null) {
      if (chain.isEmpty) return null;
      return OptOutResolution(
        value: null,
        clue: null,
        source: null,
        chain: chain,
        missingParent: current,
        styles: resolved,
      );
    }
    chain.add(current);
    resolved.add(style);
    if (style.optOut != null) {
      return OptOutResolution(
        value: style.optOutValue,
        clue: style.optOut,
        source: style.name,
        chain: chain,
        unresolvedValue: style.optOutValue != null ? null : style.optOutRaw,
        styles: resolved,
      );
    }
    current = implicitParent(style);
  }
  return OptOutResolution(
    value: null,
    clue: null,
    source: null,
    chain: chain,
    styles: resolved,
  );
}
