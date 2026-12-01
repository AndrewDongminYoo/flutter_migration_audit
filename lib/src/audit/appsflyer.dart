import 'finding.dart';
import 'podfile_rules.dart' show compareVersions;
import 'pubspec_lock.dart';

const appsFlyerPurchaseConnectorGlobal = 'AppsFlyerPurchaseConnector';
const appsFlyerStrictModeGlobal = 'AppsFlyerStrictMode';

// These tagged versions have the same podspec and Package.swift as the pub.dev
// archives. The Strict global first appears in a stable podspec in 7.0.2+2.
const _purchaseConnectorVerified = {'6.18.1', '7.0.2', '7.0.2+1', '7.0.2+2', '7.0.4'};
const _strictModeVerified = {'7.0.2+2', '7.0.4'};

// The stable pub.dev archives through 6.18.0 have no iOS Package.swift.
// A prerelease or an unverified build of the boundary version needs checking.
final _stableVersion = RegExp(r'^\d+\.\d+\.\d+(?:\+\d+)?$');

/// The iOS finding for a literal assignment to either AppsFlyer global.
/// [enabled] is null when the effective Strict setting is unclear.
Finding appsFlyerFinding({
  required String file,
  required List<int> lines,
  required LockedPackage lock,
  required bool strictMode,
  required bool? enabled,
}) {
  final feature = strictMode ? 'Strict mode' : 'Purchase Connector';
  final global = strictMode ? appsFlyerStrictModeGlobal : appsFlyerPurchaseConnectorGlobal;
  final rule = strictMode ? 'podfile-appsflyer-strict-mode' : 'podfile-appsflyer-purchase-connector';
  final spmSource = strictMode ? 'appsflyer-strict-cocoapods-only' : 'appsflyer-connector-cocoapods-only';
  final podspecSource = strictMode ? 'appsflyer-strict-podspec' : 'appsflyer-connector-podspec';
  final title = 'Podfile configures AppsFlyer $feature';

  Finding needsCheck(String detail) => Finding(
        rule: rule,
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: title,
        detail: detail,
        verification: 'Check the locked appsflyer_sdk release and source in pubspec.lock. Inspect its podspec for '
            '\$$global and its iOS Package.swift for $feature support.',
        sources: [podspecSource, spmSource],
      );

  final version = lock.version;
  if (version == null) {
    return needsCheck(lock.lockUnreadable
        ? 'The tool cannot read pubspec.lock.'
        : lock.lockFound
            ? 'pubspec.lock lists no appsflyer_sdk version.'
            : 'There is no pubspec.lock.');
  }
  if (!lock.fromPubDev) {
    final origin = lock.origin;
    return needsCheck('pubspec.lock takes appsflyer_sdk $version from $origin. Its integration can differ '
        'from the pub.dev release.');
  }
  if (version == '6.18.0' ||
      (_stableVersion.hasMatch(version) && compareVersions(version.split('+').first, '6.18.0') < 0)) {
    return Finding(
      rule: rule,
      file: file,
      lines: lines,
      verdict: Verdict.notAffected,
      title: title,
      detail: 'appsflyer_sdk $version has no iOS Package.swift. Flutter falls back to CocoaPods for this plugin, '
          'so any setting supported by its podspec still comes from the Podfile.',
      verification: 'Keep the Podfile and confirm that Podfile.lock still lists appsflyer_sdk. '
          'Check that its podspec reads \$$global for $feature.',
      sources: const ['cocoapods-fallback'],
    );
  }
  final verified = strictMode ? _strictModeVerified : _purchaseConnectorVerified;
  if (!verified.contains(version)) {
    return needsCheck('The rule has no verified \$$global migration behavior for appsflyer_sdk $version.');
  }
  if (enabled == null) {
    return needsCheck('Other references to \$$global make the effective Strict setting unclear.');
  }
  if (!enabled) {
    return Finding(
      rule: rule,
      file: file,
      lines: lines,
      verdict: Verdict.notAffected,
      title: title,
      detail: 'Strict mode stays off when \$$global is false or nil. Swift Package Manager uses the Regular SDK.',
      verification: 'Check that both builds link the Regular AppsFlyer SDK.',
      sources: [podspecSource, spmSource],
    );
  }

  final optIn = strictMode ? 'when \$$global is truthy' : 'whenever \$$global is defined, including false or nil';
  final effect = strictMode
      ? 'Swift Package Manager links the Regular AppsFlyer SDK, so the app loses the Strict SDK variant.'
      : 'Swift Package Manager omits the native Purchase Connector. Calling its API can throw MissingPluginException.';
  final verification = strictMode
      ? 'After building with CocoaPods, check that Podfile.lock lists AppsFlyerFramework/Strict.'
      : 'After building with CocoaPods, check that Podfile.lock lists appsflyer_sdk/PurchaseConnector and '
          'exercise the Purchase Connector API.';
  const keepCocoaPods = 'keep ios/Podfile and set flutter.config.enable-swift-package-manager to false in '
      'pubspec.yaml. This setting uses CocoaPods for all Flutter plugin dependencies in the app.';
  const checkCombination = 'If you also enable Purchase Connector, confirm with AppsFlyer Support that your '
      'versions can be used together. CocoaPods may otherwise report duplicate frameworks.';
  return Finding(
    rule: rule,
    file: file,
    lines: lines,
    verdict: Verdict.affected,
    title: title,
    detail: 'In appsflyer_sdk $version, the CocoaPods podspec enables $feature $optIn. $effect',
    action: 'To keep $feature, $keepCocoaPods ${strictMode ? checkCombination : ''}'.trimRight(),
    verification: verification,
    sources: [
      podspecSource,
      spmSource,
      if (strictMode) 'appsflyer-strict-connector-conflict',
      'swiftpm-disable-for-project'
    ],
  );
}
