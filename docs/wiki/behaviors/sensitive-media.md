---
title: Sensitive Media Blur
type: behavior
updated: 2026-12-21
sources:
  - docs/adr/0002-overall-design.md
  - docs/adr/0012-ipados-parity.md
  - core/Sources/BlueskyCore/Models/Timeline.swift
  - core/Sources/YoruMimizukuKit/PostDisplay.swift
  - core/Sources/YoruMimizukuKit/PostDisplay+Mapping.swift
  - apps/macos/Views/PostRowView.swift
  - apps/ipados/Views/PostRowView.swift
  - apps/windows/App/Views/FeedView.xaml.cs
  - apps/windows/App/Views/ConversationView.xaml.cs
  - apps/windows/App/Views/AuthorView.xaml.cs
  - apps/windows/App/MainWindow.Images.cs
  - core/Sources/YoruMimizukuKit/NotificationGroup.swift
  - apps/macos/Views/QuoteCardView.swift
  - apps/ipados/Views/QuoteCardView.swift
  - apps/windows/Core/PostDisplay.cs
  - apps/windows/Core/NotificationSubjects.cs
  - apps/ipados/Views/RootView.swift
features:
  - name: Sensitive media blur (content labels)
    macos: full
    windows: differs
    ios: full
    android: planned
    note: "macOS and iPadOS blur media on posts carrying an adult (porn/sexual/nudity) or graphic (graphic-media/gore) label behind a tap-to-reveal curtain (the shared MediaWarning + a Gaussian blur in PostRowView). Windows gates the same media but covers it with an opaque tap-to-reveal curtain rather than a Gaussian blur, since WinUI has no cheap subtree blur — equivalent gating, different look ([[windows]], [[ipados]])."
---

# Sensitive Media Blur

A post can carry content labels that mark its media as adult or graphic. macOS honors these by blurring the post's images and video poster behind a "閲覧注意" curtain until the viewer taps to reveal it. This is the minimal moderation behavior shipped for v1.0.0; the spec's fuller moderation work (per-user label preferences, account-level labels, hiding whole posts) stays deferred (`0002-overall-design.md` §13, §14; plan `2026-06-11-yorumimizuku-v1.0.0-roadmap` (git history) §D).

## Where labels come from

The AppView surfaces two kinds of label on a post view's `labels` array (`com.atproto.label.defs#label`): the author's **self-labels** (declared on the `app.bsky.feed.post` record, re-emitted with the author DID as `src`) and **labeler labels** applied by moderation services. Both arrive on `PostView.labels` without the client subscribing to anything, so the default Bluesky moderation labeler and any self-declared adult flag are both visible. Each label carries a `val`, an optional `src`, and an optional `neg` that retracts a previously applied value (`Timeline.swift`, `Label`).

## How the warning is derived

`MediaWarning.from(labels:)` maps the labels to a display-layer warning (`PostDisplay.swift`). A value still in force (one whose `neg` is not true) is matched against two fixed sets:

- **adult** — `porn`, `sexual`, `nudity`
- **graphic** — `graphic-media`, and the legacy `gore`

If any adult value is in force the post is `.adult`; otherwise any graphic value makes it `.graphic`; otherwise the warning is nil. Adult takes precedence when both apply. The result is stored on `PostDisplay.mediaWarning` during feed/thread mapping (`PostDisplay+Mapping.swift`), so every surface that renders a `PostDisplay` (timeline, author tab, conversation) carries the same warning.

## The blur curtain (macOS)

When `mediaWarning` is non-nil and the viewer has not revealed the post, `PostRowView` blurs the combined image grid and video poster, clips it to a rounded rectangle, and overlays an `eye.slash` curtain labelled 閲覧注意 (センシティブ for `.adult`, 過激なメディア for `.graphic`) with a "タップで表示" hint. While blurred the media's own gestures (lightbox, open-video) are disabled so the first tap only reveals; after revealing, taps behave normally. The reveal is per-row local state, so a row that scrolls out of the recycled `List` and back re-blurs by default (`PostRowView.swift`).

## The cover curtain (Windows)

Windows gates the same labelled media but, lacking a cheap XAML subtree blur,
**covers** the media (image grid + video poster) with an opaque rounded curtain
instead of blurring it. The curtain shows the same 閲覧注意 text
(センシティブ for `.adult`, 過激なメディア for `.graphic`) with a タップで表示 hint and
reveals on tap; it re-covers when the row container is recycled to another post.
The warning rides `PostDisplayDTO.mediaWarning` ("adult"/"graphic"),
mapped by the C# core's `PostDisplay` from the same labels as `MediaWarning.from(labels:)`
(`apps/windows/App/Views/FeedView.xaml.cs`, `PopulateCurtain`). The privacy
outcome matches macOS (media hidden until reveal); only the visual differs
(cover vs blur). A true blur would need a Composition/Win2D effect, deferred.

The conversation in the detail pane shows the anchor's media as macOS does: a
labeled post shows a 閲覧注意 bar with 表示する / 隠す and keeps the images and
video poster hidden until revealed. The state belongs to the conversation page
(`ConversationPage.RevealsMedia`), so the timeline's `s` key and the bar's button
flip the same switch (2026-11-21). The anchor stacks full-width images and their alt text.
A revealed image opens the same window's viewer. A parent or reply with a
warning shows only the warning tag. A covered [[author-tab]] tile opens the
post with the warning still in place. Neither surface exposes a covered
thumbnail, alt text or a direct viewer link (`ConversationView.xaml.cs`,
`AuthorView.xaml.cs`, `MainWindow.Images.cs`).

## Quote cards and notification thumbnails

Media shown outside the post's own row follows the label of the post the media belongs to, not of the post around it (2026-12-08).

- **Quote cards.** A quoted post's labels arrive on the quote's `viewRecord` and are read into `EmbedRecord.labels`, so `QuotedPost.mediaWarning` is derived the same way. A labeled quote card shows no thumbnail or video poster. It names the held-back media in text instead, such as 「閲覧注意（センシティブ）・画像 3 枚」 (`QuotedPost.heldBackMediaSummary`). Tapping the card opens the quoted post, whose own row has the curtain; on iPadOS the card's tap opens nothing before 2026-12-08 and now opens the quoted post's conversation tab (`RootView.openQuote`). VoiceOver reads the same text after the author and body. The macOS, iPadOS and Windows quote cards all do this (`apps/macos/Views/QuoteCardView.swift`, `apps/ipados/Views/QuoteCardView.swift`, `apps/windows/App/Views/FeedView.xaml.cs`). The macOS conversation pane's quote box never showed images, only 「画像 N 枚」 or 「動画あり」; for a labeled quote it now shows the same summary. The macOS timeline row shows a quote as a button with the author's name only, so it has nothing to hold back.
- **Notification thumbnails.** On macOS and iPadOS a like or repost row shows the target post's first image as a small thumbnail. When that post is labeled, the row shows no thumbnail. If the post also has no text and has an image, the snippet reads 「閲覧注意の画像」, so the row is not left blank (`NotificationGroup.withSubject(_:)`). The Windows core drops the thumbnail URL and uses the same text (`apps/windows/Core/NotificationSubjects.cs`); the Windows row shows only the snippet text and never drew the thumbnail.

Before 2026-12-08 both places showed labeled media without a warning. Since then, a label that does not decode is dropped on its own in both cores, so it no longer takes the other labels on the post or quote with it.

## Deferred

The minimal version always blurs the known adult/graphic labels. It does not read the viewer's moderation preferences (`app.bsky.actor.getPreferences`), resolve subscribed labelers, honor a per-label hide/warn/show choice or the global adult-content toggle, hide whole posts, or blur account-level labels (e.g. a labelled avatar). Those belong to the fuller moderation feature deferred past v1.0.0.
