---
title: Design System (Vocabulary, Catalog, Snapshots)
type: concept
updated: 2026-12-31
sources:
  - apps/windows/Core/DesignTokens.cs
  - apps/windows/Core/AppearanceMode.cs
  - apps/windows/Core/DesignMetrics.cs
  - apps/windows/Core.Tests/DesktopDesignTests.cs
  - apps/windows/App/Services/ThemeService.cs
  - apps/windows/App/Services/AppSettings.cs
  - apps/windows/App/Views/SettingsView.xaml
  - docs/adr/0025-macos-svg-icons.md
  - design/icons/README.md
  - docs/adr/0021-macos-prototype-colors.md
  - core/Sources/YoruMimizukuKit/DesignTokens.swift
  - core/Sources/YoruMimizukuKit/AppearanceMode.swift
  - core/Sources/YoruMimizukuKit/DesignMetrics.swift
  - docs/adr/0016-design-catalog.md
---

# Design System (Vocabulary, Catalog, Snapshots)

This page documents the shared vocabulary for discussing layout ("PostRow の `actionBarTopGap`"), the DEBUG-only in-app design catalog used to eyeball components, and the snapshot-test setup that catches unintended visual regressions. It exists because spacing used to be scattered magic numbers with no common name, and there was no way to render a component in isolation outside the live timeline (`0016-design-catalog.md` §背景と問題). See [[architecture]] for the surrounding module layout.

## Colors (macOS)

Since 2026-12-20 the macOS window takes its colors from the desktop design (the Elyx project's `night` tokens for light and `dark` tokens for dark; from 2026-11-20 until then, the Lenses prototype): `DesignTokens.light` and `.dark` (`core/Sources/YoruMimizukuKit/DesignTokens.swift`) hold content (white / #111521), chrome and side (#F5F7FC / #181D2C), field, fg (headings), body (post text), fg2/fg3 (secondary), separator, controlBorder (the outline of a button drawn without a fill), hover, selection (the selected post), navSelection (the selected sidebar item), the accent (#345DCE / #98B5FF) with its foreground and tint, link, like, repost, warn, error with its tint, and proto, and `ThemeStore` resolves each per appearance at draw time. `DesignTokensTests` checks that every text token reads at WCAG AA 4.5:1 on content, side, field and both selections, the error text on its tint, and the accent foreground on the accent. Photos are never tinted. The appearance is Settings → 表示 → 外観: システムに合わせる (the default), ライト or ダーク (`AppearanceMode`, stored as `display.appearance` and applied as `NSApp.appearance` before the first window draws); switching it rebuilds no view model, selection or draft. A randoma11y URL replaces only the background/text pair, oriented so the lighter color is the light background and the darker one the dark background; accent and reaction colors stay. The default font is the system font at body 14pt. Debug builds accept `-YMAppearance dark|light`, which wins over the setting (`docs/adr/0021-macos-prototype-colors.md`).

[[windows]] uses the same desktop colors and metrics through its own C# core (`apps/windows/Core/DesignTokens.cs`, `DesignMetrics.cs`). One secondary color covers both fg2 and fg3. `DesktopDesignTests.cs` checks the sRGB values, the same text/surface pairs, randoma11y orientation, the dimensions, the scenery threshold and the stored appearance strings. In 設定 → 表示, 外観 saves `system` (default and unknown-value fallback), `light` or `dark` under `display.appearance` in settings.json. Each window applies the setting to its WinUI root. `ThemeService.cs` binds dialogs to that root and updates brushes in place so text runs and views keep their state. Older Windows builds automatically wrote `FFFFFF|111111` as a custom pair. `AppSettings.cs` treats that exact pair in a pre-appearance settings file as the old default. Other pairs are preserved. Windows deliberately follows system colors in high contrast and hides the decorative ridge for legibility (see [[app-shell]]).

## Naming rule

- **Component name** = the Swift view type name with the trailing `View` dropped (`PostRowView` → "PostRow"). This is the only naming layer for components; no separate design-system vocabulary is invented.
- **Slots** (parts of a component) = the view's existing `private var`/computed-property names, used as-is: `authorLine`, `bodyText`, `mediaSection`, `actionBar`, `staticActionBar`, `quoteSection`, `linkCardSection`, `verticalMedia`, `mediaColumn`.
- **Variant IDs** in the catalog are `"<ComponentName>/<variant-name>"` (e.g. `PostRow/two-images`), defined once as `CatalogVariant` (`core/Sources/YoruMimizukuKit/Catalog/CatalogVariant.swift`) and shared by both platforms' galleries and snapshot tests.
- **Spacing/radius values** are named constants in `DesignMetrics` (`core/Sources/YoruMimizukuKit/DesignMetrics.swift`). The identifier in conversation is the identifier in code — "bump `actionBarTopGap` from 6 to 8" changes one line and both platforms. Naming pattern is `<location><role>`. Only values that are discussed or reused are named; one-off decorative padding is left as a literal (`0016-design-catalog.md` §命名規約).

### DesignMetrics reference

All members of `DesignMetrics`, their values, and where each applies:

| Identifier | Value | Applies to |
|---|---|---|
| `actionBarTopGap` | 6 | Gap above `actionBar`/`staticActionBar` inside `actionBarSection` (PostRow, comfortable density only) |
| `actionBarItemSpacing` | 26 | Horizontal spacing between reply / repost / like / link actions inside `actionBar` and `staticActionBar` |
| `mediaTopGap` | 3 | Gap above inline media (`verticalMedia`), link cards (`linkCardSection`), and quote cards (`quoteSection`) |
| `gridGutter` | 5 | Gutter between tiles in the 2+ image grid (PostRow `imageGrid`) |
| `gridTileHeight` | 140 | Fixed tile height in the 2+ image grid |
| `thumbnailCornerRadius` | 10 | Corner radius of thumbnails, video posters, and media curtains |
| `bodyStackSpacing(_:)` | 2 (`.compact`) / 4 (`.comfortable`) | Vertical spacing of the author/body/media/actions stack, by `DisplayDensity` |
| `mediaMaxWidth(_:)` | 320 (`.compact`) / 440 (`.comfortable`) | Maximum media width in the vertical (non-reflow) layout, by `DisplayDensity` |
| `desktopSidebarWidth` / `desktopTimelineWidth` / `desktopDetailWidth` | 236 / 600 / 428 | Desktop reference column widths (the design's 1264 × 944 window) |
| `desktopAccountBarHeight` | 78 | Desktop sidebar account bar |
| `desktopPostHorizontalPadding` / `desktopAvatarSize` / `desktopAvatarGap` | 24 / 42 / 14 | Side padding, avatar and gap in `TimelineRowView` and Windows `FeedView` |
| `desktopMediaCornerRadius` | 12 | Desktop media and conversation images. The macOS timeline uses 4 for its small thumbnails, while Windows retains full-size media ([[timeline-media-layout]]). |
| `desktopSceneryHeight` | 204 | Sidebar scenery height and the free room it needs (`SidebarScenery`) |
| `minimumTouchTarget` | 44 | Apple HIG minimum tappable area on touch platforms (iPad only; macOS pointer targets are exempt). Small iPad controls (PostRow avatar, sidebar close xmark, notification expand chevron) reach it via an outer `.frame(minWidth:minHeight:)` around the existing glyph-sized frame, added plan `2026-07-24-apple-hig-remediation` (git history) S2 — see [[ipados]] "Tap targets and tap accessibility (S2)" |

`DesignMetrics` lives in `YoruMimizukuKit` (platform-neutral) and is consumed by both `apps/macos/Views/PostRowView.swift` and `apps/ipados/Views/PostRowView.swift`, wrapped in `CGFloat(...)` at each SwiftUI call site since the constants are `Double`. Introducing the enum was a pure rename — it did not change any rendered value (`0016-design-catalog.md` §命名規約).

## Known parity findings

Adopting `DesignMetrics` on both platforms surfaced two drift points between the macOS and iPad `PostRowView` implementations, recorded here so they are not rediscovered (plan `2026-07-03-design-catalog` (git history) Task 2/3).

1. **iPad is missing the external `actionBarTopGap` wrap (open).** On macOS, `actionBarSection` wraps `actionBar`/`staticActionBar` in `.padding(.top, CGFloat(DesignMetrics.actionBarTopGap))` (6pt) before returning it (`apps/macos/Views/PostRowView.swift`). On iPad, `actionBarSection` returns `actionBar`/`staticActionBar` directly with no such wrap (`apps/ipados/Views/PostRowView.swift`). Both platforms' `actionBar`/`staticActionBar` share an *internal* `.padding(.top, 3)` — a raw literal that is deliberately left unnamed since it is symmetric on both platforms. The gap between platforms is the **missing 6pt external wrap on iPad**, not a "3 vs 6" value mismatch. Fixing it changes iPad rendering (and requires an iPad snapshot re-record), so it is deferred to its own follow-up.
2. **macOS `staticActionBar` raw spacing literal (resolved 2026-07-03).** macOS's `staticActionBar` briefly used a raw `HStack(spacing: 26)` while `actionBar` and iPad's `staticActionBar` already used `DesignMetrics.actionBarItemSpacing`; the final review pass of the catalog branch converted it, so all four action-bar HStacks now share the constant. Only the internal `.padding(.top, 3)` literals remain, intentionally (see finding 1).

## The gallery

A DEBUG-only in-app catalog renders the real production views (`PostRowView`, `ActionBar`, `QuoteCardView`, `LinkCardView`, `VideoPosterView`, and — macOS only — `ToastView`) against deterministic fixtures from `CatalogFixtures` (`core/Sources/YoruMimizukuKit/Catalog/CatalogFixtures.swift`). It never duplicates a component's implementation; adding a sample is one `CatalogVariant` case plus one registry line per app (`0016-design-catalog.md` §ギャラリー).

`CatalogVariant` (`core/Sources/YoruMimizukuKit/Catalog/CatalogVariant.swift`) declares 14 variants across 6 components (PostRow ×9, ActionBar, QuoteCard, LinkCard, VideoPoster, Toast). Each variant declares which platforms it applies to; `Toast` is macOS-only (there is no iPad toast UI), so the iPad catalog and its snapshot suite carry 13 variants. `CatalogVariant.metricsUsed` lists the `DesignMetrics` identifiers each sample exercises, shown as a gallery caption.

### Opening the gallery

- **macOS**: menu ヘルプ (Help) → デザインカタログ opens a dedicated `Window` (`apps/macos/YoruMimizukuApp.swift`, `#if DEBUG`). Left sidebar lists component names; the detail pane stacks every variant of the selected component.
- **iPadOS**: the sidebar in `RootView` carries a DEBUG-only row "デザインカタログ" (there is no settings screen to host it in yet — see [[ipados]] known differences) that presents `DesignCatalogView` as a `.sheet` (`apps/ipados/Views/RootView.swift`).

### Toolbar controls

Both galleries inject a throwaway `UserDefaults(suiteName: "as.ason.YoruMimizuku.catalog")`-backed `ThemeStore`/`DisplaySettingsStore` pair, so toggling density or theme in the catalog never touches the real app's settings.

| Control | macOS | iPadOS | Effect |
|---|---|---|---|
| 密度 (density) segmented picker | ✓ | ✓ | Switches `DisplayDensity` (`.compact`/`.comfortable`), driving `bodyStackSpacing`/`mediaMaxWidth` |
| テーマ (theme) menu | ✓ | — | A small set of named randoma11y presets, calling the same `ThemeStore.apply(urlString:)`/`reset()` API `SettingsView`'s 外観 tab uses. Dropped on iPad — three controls already fill the sheet's toolbar at iPad width |
| 幅 (width) slider, 320–900pt | ✓ | ✓ | Sets the column width (macOS: the frame `MediaReflowLayout` is offered; iPadOS: `PostRowView.contentWidth`), crossing the 680pt reflow boundary (`TimelineLayout`) so the vertical ↔ body-left/media-right reflow is visible live |
| 余白注記 (caption) toggle | ✓ | ✓ | Shows/hides the `metricsUsed` caption under each variant's `id` |

## Icons (macOS)

Since 2026-11-20 the macOS app uses no SF Symbols. Its 54 icons are SVGs in `design/icons`: 51 are Lucide's originals copied unchanged from a pinned revision (ISC, with the Feather MIT notice kept in `design/icons/LICENSE-lucide.txt`), `video-plus` is Lucide's `video` with a plus added, `heart-filled` is Lucide's `heart` with its outline filled, and `message-quote`, which Lucide lacks, is drawn to Lucide's conventions. `mise run icons:lint` checks the root attributes, elements, safe zone, names and metadata, and `AppIconTests` checks that every `AppIcon` case loads from the bundle. The app and test bundles copy the folder as `icons`; `AppIcon` names them, `Icon(.x, size:)` draws one (1.25× the former symbol point size; hidden from VoiceOver unless given a `label`, so icon-only buttons name themselves) and `Image.icon(.x)` gives a 16pt image for menus and labels. A reposted post shows its outline in the repost color; a liked post and a like notification show `heart-filled` in the like color (2026-12-08; before then likes used the outline too) (`design/icons/README.md`, `docs/adr/0025-macos-svg-icons.md`).

## Snapshot operations

Each app has its own XCTest target that renders every catalog variant (filtered by `CatalogVariant.platforms`) at a fixed 560pt width and compares it against a recorded reference PNG with `swift-snapshot-testing` (`from: 1.19.6` in `project.yml`; test-target-only dependency, never linked into the shipped app). Version 1.19.6 fixes the perceptual comparison crash on macOS 27 ([upstream fix](https://github.com/pointfreeco/swift-snapshot-testing/pull/1120)).

- **macOS**: `YoruMimizukuTests` (`apps/macosTests/CatalogSnapshotTests.swift`), 28 references since 2026-11-20 (14 light, 14 dark with a `-dark` suffix; the appearance is pinned per pass and the window background drawn) under `apps/macosTests/__Snapshots__/CatalogSnapshotTests/`. The render scale is **pinned to 2x explicitly**: the view is drawn into an `NSBitmapImageRep` whose pixel size is twice the point size, instead of letting the snapshot library follow `NSScreen`. Without the pin the suite is screen-configuration-dependent — the original references were recorded on a 2x display and every PostRow snapshot failed once the main display ran at 1x (caught during the v1.0.0-dev.14 release gate on 2026-07-03).
- **iPadOS**: `YoruMimizukuPadTests` (`apps/ipadosTests/CatalogSnapshotTests.swift`), 13 references (no `toast`) under `apps/ipadosTests/__Snapshots__/CatalogSnapshotTests/`. The record environment is **pinned to the iPad Pro 13-inch (M5) / iOS 26.5 simulator** — iOS renders at the device's display scale, so recording (or re-recording) on any other simulator produces different bitmaps and fails the comparison. This pin is documented in the test file's header comment.

Both suites compare with `.image(perceptualPrecision: 0.98)` at width 560, which absorbs GPU/antialiasing noise while still catching real layout shifts (the motivating case was the 2026-07-03 two-image grid overlap).

The macOS reference environment is macOS 27.0.1 / Xcode 27.0. The hosting view is attached to a temporary window and its drawing transaction is flushed before capture so images and backgrounds are present. Thirteen references were refreshed on 2026-10-08 after visual comparison with the previous references; comparison thresholds and the fixed 2x scale remain unchanged.

**Density coverage gap:** both test files call `CatalogRegistry.view(for:width:)` without passing `density`, so every variant renders at the parameter's default, `.comfortable`
(`apps/{macos,ipados}/Catalog/CatalogRegistry.swift`). `.compact`-density rendering (smaller avatar, tighter spacing) is exercised by the in-app gallery's density picker (manual) but **not** by `CatalogSnapshotTests` — a `.compact`-only regression (e.g. the PostRow avatar's 24pt vs. 42pt touch-target math, plan `2026-07-24-apple-hig-remediation` (git history) S2) has no automated coverage and must be checked by hand or reasoned about from the code.

### Determinism

`RemoteImage` decodes off the main actor and publishes a frame later, so a snapshot taken immediately would capture the loading placeholder. Both test files pre-decode the three bundled sample PNGs (`sample-wide`, `sample-wide2`, `sample-tall`) through `ImageDownsampler`, then hand the decoded `CGImage`s to each view via a DEBUG-only `EnvironmentValues.catalogPreloadedImages` table that `RemoteImage` consults synchronously before starting its own async load (`apps/macos/Media/RemoteImage.swift`, `apps/ipados/Media/RemoteImage.swift`). This replaced an earlier runloop-pumping approach that the plan anticipated might not be reliable enough (plan `2026-07-03-design-catalog` (git history) Task 9 step 2). Each test also resets a throwaway `ThemeStore` to its built-in palette so recorded colors do not depend on any randoma11y state persisted on the machine running the test.

### Running the suites

```bash
xcodebuild test -scheme YoruMimizuku -project YoruMimizuku.xcodeproj \
  -destination 'platform=macOS' -only-testing:YoruMimizukuTests

xcodebuild test -scheme YoruMimizukuPad -project YoruMimizuku.xcodeproj \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
  -only-testing:YoruMimizukuPadTests
```

### Re-recording references

`swift-snapshot-testing`'s record mode is controlled by the `SNAPSHOT_TESTING_RECORD` environment variable (read once at process start into `SnapshotTestingConfiguration.Record`, since neither test file passes an explicit `record:` argument to `assertSnapshot`). Set it to `all` to force every snapshot in the run to overwrite its reference, or `missing` (the default) to only write references that don't exist yet:

```bash
# macOS
SNAPSHOT_TESTING_RECORD=all xcodebuild test -scheme YoruMimizuku \
  -project YoruMimizuku.xcodeproj -destination 'platform=macOS' \
  -only-testing:YoruMimizukuTests

# iPadOS — must run on the pinned simulator above. Note the TEST_RUNNER_ prefix:
# `xcodebuild test` launches the iOS Simulator test process through Xcode's own
# test runner, which does not forward a bare shell env var (confirmed 2026-07-25 —
# `SNAPSHOT_TESTING_RECORD=all` silently no-ops, leaving the stale reference on
# disk with no size/mtime change). `TEST_RUNNER_`-prefixed variables are the
# documented Xcode mechanism for passing env vars through to the hosted test
# process and do work.
TEST_RUNNER_SNAPSHOT_TESTING_RECORD=all xcodebuild test -scheme YoruMimizukuPad \
  -project YoruMimizuku.xcodeproj \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
  -only-testing:YoruMimizukuPadTests
```

After recording, inspect every changed PNG by eye (no spinner/blank-tile placeholders, grids show equal tiles, no clipped text) and review the diff as an ordinary commit — the repository is public, so only publishable fixture text/images are used (`0016-design-catalog.md` §スナップショット運用). Run the suite a few times afterward to confirm the new references are stable before committing.

**When to re-record:**
- A named `DesignMetrics` value or a component's layout intentionally changes.
- A new `CatalogVariant` case is added (only its own reference is missing, so plain `SNAPSHOT_TESTING_RECORD=missing`, i.e. no env var at all, is enough — it will write only the new PNG and still fail-compare every existing one).
- OS/Xcode updates change font rendering or antialiasing enough that the whole suite fails at once; re-record only after visually confirming the new renders are correct, independent of any release.

Do not re-record to "make a failure go away" without first understanding why the pixels changed — a failing snapshot is the visual-regression signal this system exists to produce.
