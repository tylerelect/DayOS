# Custom theme colors (web and native)

Settings → Theme color includes Red, Orange, Yellow, Green, Blue, Indigo, Violet, the existing Ocean/Slate/Midnight/Frost palettes, a system color picker, six-digit hex entry, preview, and reset to Ocean. Accepts any opaque sRGB color, including black and white. Changes apply immediately. Native settings use `@AppStorage` and web settings use `localStorage`; preferences are per device/browser and are not synchronized with planner data. Existing browser preset IDs remain valid. Ocean is the initial native default. No new icons or external dependencies were needed.

Web action buttons and active navigation use the chosen fill, with black/white text selected by relative luminance; hover colors move toward the opposite of the text color. Native SwiftUI controls use a contrast-adjusted tint based on appearance; the primary recurrence Save button uses the exact selected fill with contrasting text. Native plain content rows keep their normal content appearance. Calendar categories and semantic destructive/warning colors are preserved. The color picker and hex draft are not recreated on background record sync. Browser storage failure is shown in Settings. Only validated six-digit RGB colors are assigned through individual CSSOM properties, with no HTML/CSS injection or CSP changes.

## Verification

- Swift 6.2.1 portable core: 49 tests passed (two new theme tests covering presets, strict hex parsing, and contrast against reference light/dark surfaces).
- All Node regression suites and Swift source parsing passed.
- Synthetic Chromium planner suite passed, including all 11 presets in light/dark, custom white/black, invalid hex, draft retention through a sync revision, reset, and prior planner regressions.
- `tests/theme_csp_smoke.py` is included for an HTTPS-origin CSP/reload check; this environment blocked Chromium navigation even with synthetic route interception (`ERR_BLOCKED_BY_ADMINISTRATOR`). The test was not verified here. Run it on the development machine with Playwright/Chromium. The Node preference suite separately verified reload persistence and blocked storage.
- Apple SDK builds, native color picker behavior, actual tab tint/appearance, persisted color after native relaunch, accessibility, and live browser/TLS verification require the operator's Mac/iPhone and server. Backend Go source is unchanged; Go tests/race/scans were not rerun for this appearance-only patch.

## Acceptance on devices

1. Open Settings → Theme color on web, iPhone, iPad, and Mac. Select every preset; check regular actions, navigation, and recurrence Save in both appearances. Choose arbitrary colors in the picker and enter hex values. Check yellow, white, black, and invalid input.
2. Relaunch/reload; confirm the selected color remains. Switch tabs without losing review state. Verify destructive action styling, calendar category colors, and accessibility labels.
3. On web, test under the deployed HTTPS CSP; run `python3 tests/theme_csp_smoke.py` in an environment that permits synthetic HTTPS navigation. Verify no CSP violations.
4. Deploy web changes through the existing daily updater after pushing the reviewed code; regenerate/build native projects in Xcode. No database migration, credentials, or cron changes required.

## Native grouped-surface contrast fix

`ThemeColor.readableTint(dark:)` now requires at least 5.5:1 contrast against all reference backgrounds: black, #1C1C1E and #2C2C2E in dark appearance; white, #F2F2F7 and #E5E5EA in light appearance. The original fill and stored preference are unchanged. The first passing foreground tint is retained. For a black selection, the dark tint changes from #858585 (3.78:1 on #2C2C2E) to #A3A3A3 (5.52:1). These are computed reference colors, not measurements of rendered Apple controls.

The new black-on-grouped-card regression failed before the fix and passed afterward. All 50 Swift core tests passed using Swift 6.2.1 on Linux; the existing RGB grid test now checks all six surfaces for 216 representative colors. Native controls on actual iPhone, iPad and Mac backgrounds (including system materials and accessibility settings) still require Xcode/device acceptance. No web, backend, sync, or preference storage changes; their tests were not rerun for this isolated native patch.
