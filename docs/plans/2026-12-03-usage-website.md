# Usage Website Implementation Plan

> Execute inline in the existing checkout, with one independent review after implementation.

**Goal:** Publish a bilingual usage and case-study website on GitHub Pages.

**Architecture:** Dart builds static HTML from shared templates and localized content in `site/`.
Existing golden reports and device captures supply the examples.
JavaScript progressively enhances case selection and command copying.

**Tech Stack:** Dart standard library, HTML, CSS, and browser JavaScript.

**Spec:** The approved conversation design: installation, three migration cases, real results, and supported scope in Korean and English, using the supplied warm paper/ink/rust visual reference.

## Constraints

- Keep CLI behavior, dependencies, and generated evidence unchanged.
- Use paper `#f2ebdf`, ink `#251f1b`, and rust `#a4472e`.
- Use Playfair Display for English headings and Noto Sans/system Korean fonts for body and Korean headings.
- Keep all content readable without JavaScript.
- Deploy only the generated site through SHA-pinned GitHub Pages Actions.
- Obtain approval of rendered output before deployment; obtain commit approval with the concrete diff.

## Review Focus

- Project-subpath asset and language links must work on Pages.
- Clipboard failure must leave a usable manual copy path.
- All cases must remain readable without JavaScript.
- Mobile text and reports must not overflow the viewport.
- Examples must distinguish recorded device results from documentation claims.

## Task 1: Static site

- [x] Add `tool/build_site.dart`, `site/index.html`, `site/content.json`, `site/style.css`, and `site/site.js`.
- [x] Add builder integration tests in `test/tool/build_site_test.dart`, first observing failure without the builder.
- [x] Generate both language routes and assets, copying existing reports and captures.
- [x] Run `dart test test/tool/build_site_test.dart`, `dart analyze`, and scoped `dart format`.
- [x] Render both languages at mobile and desktop widths; exercise selection, copying, and no-JavaScript content.

## Task 2: Delivery

- [x] Add `.github/workflows/pages.yml` with PR build validation and main-only deployment.
- [x] Exclude website inputs/output from pub packaging and generated output from Git.
- [x] Link the site from both READMEs and document the build command in `site/README.md`.
- [x] Run package tests, `trunk fmt` and `trunk check` on the changed paths, and an independent diff review.
- [ ] Show rendered output and the commit plan for approval.
- [ ] After approval, commit and publish through the repository workflow, then verify the public URL.

## Verification record

On 2026-12-03, all 1,249 Dart tests and static analysis passed.
Scoped formatting and Trunk checks passed.
Browser checks covered both languages, 320px and 390px layouts, clipboard success and denial, case selection, history navigation, and script-blocked content.
The independent review found website-only test packaging, ambiguous SPM validation wording, and empty-fragment history behavior; all three were corrected and checked.
The full publish dry run reported only the expected uncommitted-file warning; a later packaging-only dry run confirmed that all website files and its test were excluded.
Rendered approval and commit approval remain pending before publication.

## 2026-12-04 polish and commit approval

The operator approved retaining the current direction, polishing the interface, and committing the website.
Increase small explanatory text and touch targets, separate hover from selection, remove spacing contributed by hidden cases, and show a readable comparison preview with a link to the full image.
The previous verification record remains historical; repeat affected rendering and repository gates before committing.

The polished pages were checked at 1280px, 390px, and 320px.
Both language pages fit the 320px viewport, selected case panels have no extra top margin, copy buttons measure 44px high, and full comparison links open the original 900×2942 images.
