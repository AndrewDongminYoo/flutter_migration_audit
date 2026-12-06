# Usage website

The website presents the package's two commands and three migration cases in English and Korean.
`content.json` owns the localized summaries, and `index.html` is the shared template.
`tool/build_site.dart` embeds the existing reports from `test/goldens/` and copies the two device comparisons from `docs/images/device-check/`.
Keep the summaries consistent with the package README when supported behavior changes.

```sh
dart run tool/build_site.dart
dart test test/tool/build_site_test.dart
python3 -m http.server 4173 --directory _site
```

Open `/en/` or `/ko/` on the local server.
The builder accepts an optional output directory.
The output is excluded from Git and the published Dart package.
Fonts load from Google Fonts, with system fallbacks when offline.
The page has no analytics, account system, or server-side app upload.
Without JavaScript, all three cases remain readable and commands can be selected manually.

`.github/workflows/pages.yml` checks pull requests, uploads `_site`, and deploys only the default repository's `main` branch through the `github-pages` environment.
Set the repository's Pages publishing source to GitHub Actions before the first deployment.
The intended public root is <https://andrewdongminyoo.github.io/flutter_migration_audit/>.
Use the language routes for direct links.
Check both routes and case selection after deployment, since local checks do not prove the host configuration.
