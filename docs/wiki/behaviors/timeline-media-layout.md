---
title: Timeline Media Layout (Tall-Image Crop and Wide-Column Reflow)
type: behavior
updated: 2026-12-22
sources:
  - docs/adr/0023-macos-prototype-rows.md
  - apps/macos/Views/TimelineRowView.swift
  - apps/macos/Views/ConversationView.swift
  - docs/adr/0011-timeline-image-reflow.md
  - docs/adr/0012-ipados-parity.md
  - core/Sources/YoruMimizukuKit/TimelineLayout.swift
  - apps/macos/Views/PostRowView.swift
  - apps/macos/Views/FeedView.swift
  - apps/ipados/Views/PostRowView.swift
  - apps/ipados/Views/TimelineListView.swift
  - apps/windows/Core/TimelineLayout.cs
  - apps/windows/App/Views/FeedView.xaml
  - apps/windows/App/Views/FeedView.xaml.cs
  - apps/macos/Views/PostImageStrip.swift
  - apps/windows/Core/PostDisplay.cs
  - apps/windows/App/Views/PostImageStrip.cs
  - apps/windows/App/MainWindow.Images.cs
features:
  - name: Image-only posts in one row with +N
    macos: full
    windows: full
    ios: planned
    android: planned
  - name: Tall-image crop (5:4 cap with top-anchor and "全体表示" hint)
    macos: full
    windows: full
    ios: full
    android: planned
    note: "The 5:4 crop and TimelineLayout helpers live in YoruMimizukuKit for macOS and iPadOS (PostRowView singleImage, tallCropHint overlay) and are ported to the Windows C# core (Core/TimelineLayout.cs), which FeedView uses with the image aspect ratio carried in PostImageDto ([[windows]], [[ipados]])."
  - name: Wide-column reflow (body left / media right at ≥ 680 pt)
    macos: full
    windows: full
    ios: full
    android: planned
    note: "Reflow follows the width the row's content region gets: macOS decides inside the row's layout pass, iPadOS from TimelineListView's scene width, and Windows from the row grid's SizeChanged in FeedView ([[windows]], [[ipados]])."
---

# Timeline Media Layout (Tall-Image Crop and Wide-Column Reflow)

This page documents two related layout improvements to the timeline post row landed in the `feature/timeline-image-reflow` branch: a height cap for tall single images, and a two-column reflow that activates when the feed column is wide enough. Both are described in `0011-timeline-image-reflow.md`.

## macOS lists since 2026-11-20

On macOS the timeline lists no longer lay out full media: following the desktop prototype, a list row (`TimelineRowView`) shows up to four 64×44 thumbnails (since 2026-12-11 to the right of the text, two to a row, so a post with media takes no more height than its text needs) (an ALT badge when the image has alt text, a play mark on video; since 2026-12-10 clicking the video thumbnail opens the post and plays the video in the detail pane, see [[timeline-streaming]]) and hides sensitive media behind a warn-colored tag; full images, link cards and quoted posts are read in the detail pane, which follows the selected row. Since 2026-12-21 a post of images alone (no text beyond whitespace, video, quote or link card; `PostDisplay.isImageOnly`) without a sensitive-media label lays them under the author's name instead, up to four in one row of equal widths (8pt corners, 128 / 120 / 116 / 100pt tall for one to four), with the actions below; this applies wherever `FeedView` lists posts, the author page included. Since 2026-12-08 a post with more than four images, such as a gallery ([[timeline-streaming]]), shows "+N" for the rest over the fourth thumbnail, and that thumbnail's accessibility label adds 「ほか N 枚」. Clicking any thumbnail hands every image to the lightbox, and the detail pane shows every image (`apps/macos/Views/TimelineRowView.swift`, `apps/macos/Views/ConversationView.swift`). Windows uses the same strip for image-only posts. With text it keeps its full grid and wide-column reflow. iPadOS keeps its full grid in both cases. The reflow described below applies to `PostRowView`, which on macOS now draws only the composer's preview of the post being replied to or quoted and the design catalog; the detail pane's conversation is `ConversationView`, which lays a post's images out in its own grid ([[app-shell]], `docs/adr/0023-macos-prototype-rows.md`).

## Problem

Before this feature, a single attached image was rendered at its natural aspect ratio, clamped only to the range [0.7, 5.0] (width / height). A portrait image (ratio below 0.7) could therefore produce a display height of up to `width / 0.7 ≈ 1.43 × width`, reaching ~628 pt on the comfortable-density column. Posts with tall images occupied disproportionate vertical space and made the timeline feel stretched (`0011-timeline-image-reflow.md` §背景と問題).

Separately, the feed column lacked a maximum width. Widening the window caused body text to reflow edge-to-edge while images remained left-aligned at their fixed width — the extra horizontal space was wasted.

## Tall-Image Crop (All Column Widths)

Single images are now capped at a **5:4 aspect ratio** (height ≤ 1.25 × width), which corresponds to a minimum `ratio` of `0.8` (width/height). Images wider than 5:4 display at their natural ratio, unchanged. The panorama upper cap of `5.0` is also unchanged.

When the natural ratio is below `0.8`, the image is clipped to the 5:4 box using a top-anchored `scaledToFill` layout (`.overlay(alignment: .top)` on a `Color.clear` aspect-ratio frame, then `.clipped()`). A bottom gradient overlay — a `LinearGradient` from `.clear` to `.black.opacity(0.5)` — combined with an `arrow.up.left.and.arrow.down.right` icon and "全体表示" label (`tallCropHint`) signals that the image continues below. The hint is shown **only when a crop actually occurred** (`TimelineLayout.isTallCropped`), so images that fit within 5:4 show no overlay (`0011-timeline-image-reflow.md` §A). Tapping the image opens the lightbox (`openLightbox(at:)`), which always shows the full uncropped image.

Multi-image grids (two-column, each tile at 140 pt, `cover` crop) are not affected by this change — they already cropped at a fixed height.

## Layout Dimensions and Helper (`TimelineLayout`)

All layout constants and pure computations live in `TimelineLayout` (`core/Sources/YoruMimizukuKit/TimelineLayout.swift`), a platform-neutral `enum` that uses `Double` (not `CGFloat`) so it is shared across macOS and Windows. The macOS `PostRowView` converts to `CGFloat` at each call site.

| Constant | Value | Purpose |
|---|---|---|
| `reflowThreshold` | 680 pt | Region width at which the row switches to two columns |
| `mediaRailWidth` | 300 pt | Fixed width of the right media rail in reflow mode |
| `columnGap` | 16 pt | Spacing between text column and media rail |
| `minSingleImageRatio` | 0.8 | Lower bound on the single-image aspect ratio (5:4) |
| `maxSingleImageRatio` | 5.0 | Upper bound (panorama clamp, unchanged) |

The key functions are: `placement(regionWidth:)` → `.vertical` or `.reflow`; `clampedSingleImageRatio(_:)` → clamped ratio; `isTallCropped(_:)` → whether the crop hint should show. All are covered by `TimelineLayoutTests` in `YoruMimizukuKitTests`. (There is no text-column-width helper: in reflow the body fills the remaining width, so no width math is needed beyond the placement decision.)

## On Windows

[[windows]] ports `TimelineLayout` to its C# core (`apps/windows/Core/TimelineLayout.cs`, `TimelineLayoutTests`, the same cases as the Swift tests) and applies it in `FeedView`. A post with images, only whitespace or no body, and no video, quote or link card bypasses reflow at every width. Any repost and reply context appears above the author line. The image strip sits directly below the name (`FeedView.xaml`, [[timeline-streaming]]). The strip has one to four equal tiles, 128 / 120 / 116 / 100 DIPs high respectively. The fourth tile overlays +N for the remaining images and includes 「ほか N 枚」 in its accessible name. It opens on image four and keeps the rest accessible with the arrow buttons or keys. The same strip appears in conversation replies. The window's viewer also opens from the anchor and profile grid and closes with Escape (`PostImageStrip.cs`, `MainWindow.Images.cs`, [[sensitive-media]]).

For other rows the body and media sit in one grid. On `SizeChanged` the row measures that region and, at 680 or more with media to move (images, a video, or a link card, including the OGP card a bare link will fetch), puts the media column in a 300-wide rail after a 16 gap, otherwise stacks it under the body at up to 440 wide. A single image's height is its width over the clamped ratio (4:3 when the embed reports none), filled top-anchored with an `ImageBrush`; below 5:4 a small 全体表示 badge sits at the bottom right instead of the macOS gradient, and the tap still opens the lightbox. Images are rebuilt only when the post or the media width changes (`apps/windows/App/Views/FeedView.xaml.cs`).

## Wide-Column Reflow (≥ 680 pt Region Width)

When the feed column is wide enough, the post row's content region reflows from a single vertical stack to two adjacent columns (`0011-timeline-image-reflow.md` §B):

- **Left column (text):** author line, body text, quote card, action bar. Fills the remaining width (no cap).
- **Right column (media rail):** single image / image grid, video poster, and link card. Fixed 300 pt, **pinned to the row's right edge**.
- **Gap:** fixed 16 pt between the two columns (`HStack` spacing).

Quote cards stay in the left (text) column in both layouts. The body column grows to fill the region while the media rail stays pinned to the right edge, so no trailing whitespace builds up on the right and the media never strands mid-row. The body's line length therefore grows with the window — accepted deliberately to avoid a right-hand gap (this supersedes the original design, which capped the text column at 620 pt, left-aligned the row, and left blank space on the right; the gap was disliked in a wide window, `0011-timeline-image-reflow.md` §決定事項).

On macOS the decision is made **inside the row's layout pass**, from the width the row is offered. `PostRowView` splits its content into three blocks (author and body, media, quote and action bar) and hands them to `MediaReflowLayout`, a SwiftUI `Layout` that stacks them or moves the media block into the rail depending on `TimelineLayout.placement(regionWidth:)` of the offered width. An unspecified width counts as wide. Earlier, `FeedView` measured the column with `.onGeometryChange`, stored it as `contentWidth` after an 80 ms debounce, and passed it to every row (`0011-timeline-image-reflow.md` §幅の測定方針). In long sessions some rail rows kept the stacked height as a blank gap under the post until the tab was rebuilt; the action that triggers it was not identified. Deciding from the offered width means a row lays out stacked only when it is offered a narrow width (`apps/macos/Views/PostRowView.swift`, `PostRowLayoutTests`). iPadOS still uses the stored `contentWidth` (`apps/ipados/Views/TimelineListView.swift`).

## Edge Cases

- **No `aspectRatio` on an image:** treated as 4:3 (existing fallback), which is wider than 5:4, so no crop is applied and no hint is shown.
- **Sensitive-media blur:** the `mediaSection` component wraps both images and video as before; the blur curtain (see [[sensitive-media]]) applies to the whole `mediaSection` regardless of whether it is in the vertical stack or the right rail.
- **Image grid in the 300 pt rail:** each tile in the two-column grid is approximately (300 − 5) / 2 ≈ 147 pt wide; the 140 pt fixed height is preserved.
- **Posts with no media:** the reflow branch is never taken if `mediaColumn` has nothing to render — the `vertical` path is a plain `VStack` and quote-only or text-only posts are unaffected.
