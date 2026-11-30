// Frozen data. The Python evidence extractor, removed in #76, wrote this
// file from the docs corpus that data/manifest/ pins. No generator writes it
// yet, so the file is kept by hand: do not change a quote, a URL, or a
// revision without the pinned source. Supporting a new Flutter release needs
// the Dart evidence generator (tool/extract_evidence.dart, in progress) first.

import '../edge_to_edge/doc_evidence.dart';

/// Evidence for each spec, by target docs snapshot and spec key.
const edgeToEdgeEvidence = <String, Map<String, DocEvidence>>{
  'flutter-3.27': {
    'target_default': DocEvidence(
      specKey: 'target_default',
      quote:
          'Prior to Flutter 3.27, Flutter apps target Android 14 by default and won\'t opt into edge-to-edge mode automatically, but your app _will_ be impacted when you choose to target Android 15. If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android 15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'target_explicit': DocEvidence(
      specKey: 'target_explicit',
      quote:
          'Prior to Flutter 3.27, Flutter apps target Android 14 by default and won\'t opt into edge-to-edge mode automatically, but your app _will_ be impacted when you choose to target Android 15. If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android 15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'edge_default': DocEvidence(
      specKey: 'edge_default',
      quote:
          'If your Flutter app targets Android SDK version 15 or later, your app automatically displays in edge-to-edge mode, as documented on the `SystemUiMode` API page. To maintain non-edge-to-edge app behavior (including an unset `SystemUiMode`), follow the steps in migration guide.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Summary',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'unset_mode': DocEvidence(
      specKey: 'unset_mode',
      quote:
          'If your Flutter app targets Android SDK version 15 or later, your app automatically displays in edge-to-edge mode, as documented on the `SystemUiMode` API page. To maintain non-edge-to-edge app behavior (including an unset `SystemUiMode`), follow the steps in migration guide.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Summary',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'already_migrated': DocEvidence(
      specKey: 'already_migrated',
      quote:
          'If your app explicitly sets `SystemUiMode.edgeToEdge` to run in edge-to-edge mode by calling `SystemChrome.setEnabledSystemUIMode`, then your app is already migrated. Apps needing more time to migrate to edge-to-edge mode must use the following steps to opt out on devices running Android SDK 15+.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'opt_out_works': DocEvidence(
      specKey: 'opt_out_works',
      quote:
          'This modified style opts your app out of edge-to-edge for apps targeting Android SDK 15+. So now you\'re done!',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'opt_out_parent': DocEvidence(
      specKey: 'opt_out_parent',
      quote:
          'To opt out of edge-to-edge on SDK 15, specify the new style attribute in each activity that requires it. If you have a parent style that child styles need to opt out of, you can modify the parent only. In the following example, update the style configuration generated from `flutter create`.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'opt_out_temporary': DocEvidence(
      specKey: 'opt_out_temporary',
      quote:
          '1. Android plans for the workaround detailed here to be temporary. 2. Flutter plans to align with Android (and iOS) to support edge-to-edge by default within the year, so **migrate to edge-to-edge mode before the operating system removes the ability to opt out**.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'launch_switch': DocEvidence(
      specKey: 'launch_switch',
      quote:
          'In addition, `styles.xml` defines a _normal theme_ to be applied to `FlutterActivity` after the launch screen is gone. The normal theme background only shows for a very brief moment after the splash screen disappears, and during orientation change and `Activity` restoration. Therefore, it\'s recommended that the normal theme use a solid background color that looks similar to the primary background color of the Flutter UI.',
      title: 'Adding a splash screen to your Android app',
      heading: 'Initializing the app',
      url: 'https://docs.flutter.dev/platform-integration/android/splash-screen',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/platform-integration/android/splash-screen.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'opt_out_night': DocEvidence(
      specKey: 'opt_out_night',
      quote:
          'Make sure to apply the same change in the night mode styles file as well: `your_app/android/app/src/main/res/values-night/styles.xml`.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/a0b75bedb9557c5b71c81d8482a3073c05a0b7f3/sites/docs/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'latest',
      revision: 'a0b75bedb9557c5b71c81d8482a3073c05a0b7f3',
      laterCorrection: true,
    ),
    'edge_api': DocEvidence(
      specKey: 'edge_api',
      quote: 'Fullscreen display with status and navigation elements rendered over the application.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.edgeToEdge',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
    'safe_area': DocEvidence(
      specKey: 'safe_area',
      quote:
          'When running your app on the latest devices, you might encounter bits of the UI being blocked by cutouts on the device\'s screen. You can fix this with the `SafeArea` widget, which insets its child widget to avoid intrusions (like notches and camera cutouts), as well as operating system UI (such as the status bar on Android), or by rounded corners of the physical display.',
      title: 'SafeArea & MediaQuery',
      heading: 'SafeArea',
      url: 'https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/ui/adaptive-responsive/safearea-mediaquery.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'safe_area_scaffold': DocEvidence(
      specKey: 'safe_area_scaffold',
      quote:
          'It\'s generally recommended to wrap the body of a `Scaffold` widget in `SafeArea` as a good place to start, but you don\'t always need to put it this high in the `Widget` tree.',
      title: 'SafeArea & MediaQuery',
      heading: 'SafeArea',
      url: 'https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery',
      pinned:
          'https://github.com/flutter/website/blob/d69db60f9945655fa06fcaac573478ff6088003e/src/content/ui/adaptive-responsive/safearea-mediaquery.md',
      snapshotId: 'flutter-3.27',
      revision: 'd69db60f9945655fa06fcaac573478ff6088003e',
      laterCorrection: false,
    ),
    'app_bar_primary': DocEvidence(
      specKey: 'app_bar_primary',
      quote:
          'If true, the app bar\'s toolbar elements and [bottom] widget will be padded on top by the height of the system status bar. The layout of the [flexibleSpace] is not affected by the [primary] property.',
      title: 'AppBar class',
      heading: 'AppBar.primary',
      url: 'https://api.flutter.dev/flutter/material/AppBar.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/material/app_bar.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
    'mode_leanBack': DocEvidence(
      specKey: 'mode_leanBack',
      quote:
          'Available starting at Android SDK 4.1 (API 16). Earlier versions of Android will not be affected by this setting. However, if your app targets Android SDK 15 (API 35) or later (Flutter does this by default), then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.leanBack',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
    'mode_immersive': DocEvidence(
      specKey: 'mode_immersive',
      quote:
          'Available starting at Android SDK 4.4 (API 19). Earlier versions of Android will not be affected by this setting. However, if your app targets Android SDK 15 (API 35) or later (Flutter does this by default), then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.immersive',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
    'mode_immersiveSticky': DocEvidence(
      specKey: 'mode_immersiveSticky',
      quote:
          'Available starting at Android SDK 4.4 (API 19). Earlier versions of Android will not be affected by this setting. However, if your app targets Android SDK 15 (API 35) or later (Flutter does this by default), then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.immersiveSticky',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
    'mode_manual': DocEvidence(
      specKey: 'mode_manual',
      quote:
          'If your app targets Android SDK 15 (API 35) or later, then you must migrate using the instructions in https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge to use this mode.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.manual',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/8495dee1fd4aacbe9de707e7581203232f591b2f/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.27',
      revision: '3.27.0',
      laterCorrection: false,
    ),
  },
  'flutter-3.35': {
    'target_default': DocEvidence(
      specKey: 'target_default',
      quote:
          'Prior to Flutter 3.27, Flutter apps target Android 14 by default and won\'t opt into edge-to-edge mode automatically, but your app _will_ be impacted when you choose to target Android 15. If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android 15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'target_explicit': DocEvidence(
      specKey: 'target_explicit',
      quote:
          'Prior to Flutter 3.27, Flutter apps target Android 14 by default and won\'t opt into edge-to-edge mode automatically, but your app _will_ be impacted when you choose to target Android 15. If your app targets `flutter.targetSdkVersion` (as it does by default), then it targets Android 15 starting with Flutter version 3.27, automatically opting your app in to edge-to-edge.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'edge_default': DocEvidence(
      specKey: 'edge_default',
      quote:
          'If your Flutter app targets Android SDK version 15, your app automatically displays in edge-to-edge mode, as documented on the `SystemUiMode` API page. To maintain non-edge-to-edge app behavior (including an unset `SystemUiMode`), follow the steps in migration guide.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Summary',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'unset_mode': DocEvidence(
      specKey: 'unset_mode',
      quote:
          'If your Flutter app targets Android SDK version 15, your app automatically displays in edge-to-edge mode, as documented on the `SystemUiMode` API page. To maintain non-edge-to-edge app behavior (including an unset `SystemUiMode`), follow the steps in migration guide.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Summary',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'already_migrated': DocEvidence(
      specKey: 'already_migrated',
      quote:
          'If your app explicitly sets `SystemUiMode.edgeToEdge` to run in edge-to-edge mode by calling `SystemChrome.setEnabledSystemUIMode`, then your app is already migrated. Apps needing more time to migrate to edge-to-edge mode must use the following steps to opt out on devices running Android SDK 15.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'opt_out_works': DocEvidence(
      specKey: 'opt_out_works',
      quote:
          'This modified style opts your app out of edge-to-edge for apps targeting Android SDK 15. So now you\'re done!',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'opt_out_parent': DocEvidence(
      specKey: 'opt_out_parent',
      quote:
          'To opt out of edge-to-edge on SDK 15, specify the new style attribute in each activity that requires it. If you have a parent style that child styles need to opt out of, you can modify the parent only. In the following example, update the style configuration generated from `flutter create`.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'opt_out_temporary': DocEvidence(
      specKey: 'opt_out_temporary',
      quote:
          '1. Android plans for the workaround detailed here to be temporary. 2. Flutter plans to align with Android (and iOS) to support edge-to-edge by default within the year, so **migrate to edge-to-edge mode before the operating system removes the ability to opt out**.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Context',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'launch_switch': DocEvidence(
      specKey: 'launch_switch',
      quote:
          'In addition, `styles.xml` defines a _normal theme_ to be applied to `FlutterActivity` after the launch screen is gone. The normal theme background only shows for a very brief moment after the splash screen disappears, and during orientation change and `Activity` restoration. Therefore, it\'s recommended that the normal theme use a solid background color that looks similar to the primary background color of the Flutter UI.',
      title: 'Adding a splash screen to your Android app',
      heading: 'Initializing the app',
      url: 'https://docs.flutter.dev/platform-integration/android/splash-screen',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/platform-integration/android/splash-screen.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'opt_out_night': DocEvidence(
      specKey: 'opt_out_night',
      quote:
          'Make sure to apply the same change in the night mode styles file as well: `your_app/android/app/src/main/res/values-night/styles.xml`.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Migration guide',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/a0b75bedb9557c5b71c81d8482a3073c05a0b7f3/sites/docs/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'latest',
      revision: 'a0b75bedb9557c5b71c81d8482a3073c05a0b7f3',
      laterCorrection: true,
    ),
    'edge_api': DocEvidence(
      specKey: 'edge_api',
      quote: 'Fullscreen display with status and navigation elements rendered over the application.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.edgeToEdge',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'safe_area': DocEvidence(
      specKey: 'safe_area',
      quote:
          'When running your app on the latest devices, you might encounter bits of the UI being blocked by cutouts on the device\'s screen. You can fix this with the `SafeArea` widget, which insets its child widget to avoid intrusions (like notches and camera cutouts), as well as operating system UI (such as the status bar on Android), or by rounded corners of the physical display.',
      title: 'SafeArea & MediaQuery',
      heading: 'SafeArea',
      url: 'https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/ui/adaptive-responsive/safearea-mediaquery.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'safe_area_scaffold': DocEvidence(
      specKey: 'safe_area_scaffold',
      quote:
          'It\'s generally recommended to wrap the body of a `Scaffold` widget in `SafeArea` as a good place to start, but you don\'t always need to put it this high in the `Widget` tree.',
      title: 'SafeArea & MediaQuery',
      heading: 'SafeArea',
      url: 'https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/ui/adaptive-responsive/safearea-mediaquery.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'app_bar_primary': DocEvidence(
      specKey: 'app_bar_primary',
      quote:
          'If true, the app bar\'s toolbar elements and [bottom] widget will be padded on top by the height of the system status bar. The layout of the [flexibleSpace] is not affected by the [primary] property.',
      title: 'AppBar class',
      heading: 'AppBar.primary',
      url: 'https://api.flutter.dev/flutter/material/AppBar.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/material/app_bar.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'target_default_36': DocEvidence(
      specKey: 'target_default_36',
      quote: '[Android 16] Bumping Framework Default TargetSdk to 36 by @jesswrd in 168577',
      title: 'Flutter 3.35.0 release notes',
      heading: 'Android',
      url: 'https://docs.flutter.dev/release/release-notes/release-notes-3.35.0',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/release-notes/release-notes-3.35.0.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'opt_out_ignored': DocEvidence(
      specKey: 'opt_out_ignored',
      quote:
          ':::note If your Flutter app targets Android SDK version 16 or later, your app automatically displays in edge-to-edge mode, and you cannot opt-out. To learn more about this change, check out the Android 16 release notes. :::',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Summary',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/ae1d177e3276748e7e81dff93e76f91ba01ab16e/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'flutter-3.35',
      revision: 'ae1d177e3276748e7e81dff93e76f91ba01ab16e',
      laterCorrection: false,
    ),
    'modes_no_opt_out': DocEvidence(
      specKey: 'modes_no_opt_out',
      quote:
          'If your app targets Android SDK 16 (API 36) or later, then your Flutter app uses [SystemUiMode.edgeToEdge] by default on Android and setting any of the other [SystemUiMode]s will NOT work. There is no way to opt out of [SystemUiMode.edgeToEdge].',
      title: 'SystemChrome class',
      heading: 'SystemChrome.setEnabledSystemUIMode',
      url: 'https://api.flutter.dev/flutter/services/SystemChrome.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'overlay_color_api36': DocEvidence(
      specKey: 'overlay_color_api36',
      quote:
          'If your app targets Android SDK 16 (API 36) or later, then your Flutter app uses [SystemUiMode.edgeToEdge] by default on Android, and there is no way to opt out. This means [SystemUiOverlayStyle.statusBarColor] and [SystemUiOverlayStyle.systemNavigationBarColor] will not work.',
      title: 'SystemChrome class',
      heading: 'SystemChrome.setSystemUIOverlayStyle',
      url: 'https://api.flutter.dev/flutter/services/SystemChrome.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'opt_out_crash': DocEvidence(
      specKey: 'opt_out_crash',
      quote:
          'Using the mechanism to opt out of edge-to-edge on Android 16 or later might cause your app to crash, but you can avoid this by using version-specific resources; for details, visit the migration guide.',
      title: 'Set default of `SystemUiMode` to edge-to-edge',
      heading: 'Android 16 (or later)',
      url: 'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
      pinned:
          'https://github.com/flutter/website/blob/a0b75bedb9557c5b71c81d8482a3073c05a0b7f3/sites/docs/src/content/release/breaking-changes/default-systemuimode-edge-to-edge.md',
      snapshotId: 'latest',
      revision: 'a0b75bedb9557c5b71c81d8482a3073c05a0b7f3',
      laterCorrection: true,
    ),
    'mode_ignored_leanBack': DocEvidence(
      specKey: 'mode_ignored_leanBack',
      quote: 'If your app targets Android SDK 16 (API 36) or later, then the Android system will ignore this value.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.leanBack',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'mode_ignored_immersive': DocEvidence(
      specKey: 'mode_ignored_immersive',
      quote: 'If your app targets Android SDK 16 (API 36) or later, then the Android system will ignore this value.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.immersive',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'mode_ignored_immersiveSticky': DocEvidence(
      specKey: 'mode_ignored_immersiveSticky',
      quote: 'If your app targets Android SDK 16 (API 36) or later, then the Android system will ignore this value.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.immersiveSticky',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
    'mode_ignored_manual': DocEvidence(
      specKey: 'mode_ignored_manual',
      quote: 'If your app targets Android SDK 16 (API 36) or later, then the Android system will ignore this value.',
      title: 'SystemUiMode enum',
      heading: 'SystemUiMode.manual',
      url: 'https://api.flutter.dev/flutter/services/SystemUiMode.html',
      pinned:
          'https://github.com/flutter/flutter/blob/b8962555571d8c170cff8e76023ea7bf60e5ec4b/packages/flutter/lib/src/services/system_chrome.dart',
      snapshotId: 'flutter-3.35',
      revision: '3.35.0',
      laterCorrection: false,
    ),
  },
};

/// Spec keys with no evidence in the docs, by target docs snapshot.
const edgeToEdgeNoEvidence = <String, List<String>>{
  'flutter-3.27': ['overlay_color_edge', 'mode_edgeToEdge'],
  'flutter-3.35': ['overlay_color_edge', 'mode_ignored_edgeToEdge'],
};
