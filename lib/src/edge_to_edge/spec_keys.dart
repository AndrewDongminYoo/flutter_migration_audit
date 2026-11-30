/// The spec keys that the edge-to-edge rules can request.
///
/// This file does not import the generated evidence file, so the evidence
/// generator (`tool/extract_evidence.dart`) can read the keys when that file
/// is missing or broken.
library;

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

/// Every spec key the rules for an upgrade to [release] can request.
List<String> allSpecs(Release release) {
  if (release.defaultTargetSdk > edgeToEdgeApi) {
    return [...E.all, ...A16.all, for (final m in uiModes) modeIgnoredSpec(m)];
  }
  return [...E.all, for (final m in uiModes) modeSpec(m)];
}
