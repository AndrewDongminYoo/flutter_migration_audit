/// The rule for the `$FirebaseAnalyticsWithoutAdIdSupport` global that a
/// `Podfile` sets to build firebase_analytics without the advertising ID.
/// Under Swift Package Manager, the `Package.swift` of firebase_analytics
/// makes this choice from an environment variable of the build instead. This
/// file follows that manifest as of firebase_analytics 13.1.0 (sources
/// `firebase-analytics-*` in tool/sources.yaml).
library;

import 'finding.dart';
import 'pubspec_lock.dart';

/// The `Podfile` global that the podspec of firebase_analytics reads.
const firebaseAnalyticsGlobal = 'FirebaseAnalyticsWithoutAdIdSupport';

const _variable = 'FIREBASE_ANALYTICS_WITHOUT_ADID';

/// The firebase_analytics versions whose `Package.swift` reads the variable as
/// 13.1.0 does and selects `FirebaseAnalyticsCore`. 12.2.0 to 12.4.2 read it
/// too but select another product.
const _verified = {
  '12.4.3',
  '12.4.4',
  '12.4.5',
  '12.4.6',
  '12.5.0',
  '12.6.0',
  '12.6.1',
  '13.0.0',
  '13.0.1',
  '13.1.0',
};

/// The finding for the line or lines at [lines] of the iOS `Podfile` [file]
/// that set `$FirebaseAnalyticsWithoutAdIdSupport`.
Finding firebaseAnalyticsFinding({
  required String file,
  required List<int> lines,
  required LockedPackage lock,
}) {
  const title = 'Podfile builds firebase_analytics without the advertising ID';
  const base = ['firebase-analytics-podspec-global', 'firebase-analytics-spm-environment'];

  Finding needsCheck(String detail) => Finding(
        rule: 'podfile-firebase-analytics',
        file: file,
        lines: lines,
        verdict: Verdict.needsCheck,
        title: title,
        detail: detail,
        verification: 'Find the firebase_analytics version in pubspec.lock. From 12.4.3 to 13.1.0, its Package.swift '
            'builds Analytics without the advertising ID only when the environment variable $_variable is set '
            'during the build.',
        sources: base,
      );

  final version = lock.version;
  if (version == null) {
    return needsCheck(lock.lockUnreadable
        ? 'The tool cannot read pubspec.lock, so it cannot tell which firebase_analytics version reads this global.'
        : lock.lockFound
            ? 'pubspec.lock lists no firebase_analytics, so the tool cannot tell which version reads this global.'
            : 'There is no pubspec.lock, so the tool cannot tell which firebase_analytics version reads this global.');
  }
  if (!lock.fromPubDev) {
    return needsCheck('pubspec.lock takes firebase_analytics $version from ${lock.origin}, not from pub.dev, so its '
        'Package.swift may differ from the release that the rule follows.');
  }
  if (!_verified.contains(version)) {
    return needsCheck('Under Swift Package Manager, the Package.swift of firebase_analytics $version makes this '
        'choice, not the Podfile. The rule follows the Package.swift of 12.4.3 to 13.1.0, which reads the '
        'environment variable $_variable; that of $version may not.');
  }
  return Finding(
    rule: 'podfile-firebase-analytics',
    file: file,
    lines: lines,
    verdict: Verdict.affected,
    title: title,
    detail: 'Under CocoaPods, the podspec of firebase_analytics uses FirebaseAnalytics/Core whenever the Podfile '
        'defines \$$firebaseAnalyticsGlobal, with any value. Under Swift Package Manager, the Podfile no longer '
        'reaches it: the Package.swift of firebase_analytics $version uses FirebaseAnalyticsCore only when the '
        'environment variable $_variable is set during the build, with any value, and FirebaseAnalytics otherwise. '
        'To keep the advertising ID, leave the variable unset. The docs also suggest the environment variables of '
        'the Xcode scheme; the tool has not confirmed that they reach Package.swift, so check builds started from '
        'Xcode as below.',
    action: 'Set $_variable for every build, for example `$_variable=true flutter build ios`, in scripts and CI too.',
    verification: 'After a build, confirm that the app links FirebaseAnalyticsCore and not FirebaseAnalytics, for '
        'example in the package dependencies that Xcode resolved for the build.',
    sources: const [
      ...base,
      'firebase-analytics-xcode-scheme',
      'firebase-analytics-manifest-environment',
      'firebase-analytics-idfa-free',
    ],
  );
}
