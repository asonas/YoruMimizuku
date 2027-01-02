---
title: Composing Posts
type: behavior
updated: 2027-01-02
sources:
  - https://raw.githubusercontent.com/bluesky-social/atproto/main/packages/api/lexicons/app/bsky/feed/post.json
  - https://raw.githubusercontent.com/bluesky-social/atproto/main/packages/api/lexicons/app/bsky/embed/images.json
  - https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/embed/video.json
  - https://atproto.com/specs/tid
  - https://raw.githubusercontent.com/bluesky-social/atproto/main/lexicons/com/atproto/repo/createRecord.json
  - https://raw.githubusercontent.com/bluesky-social/atproto/main/lexicons/com/atproto/repo/getRecord.json
  - apps/windows/App/MainWindow.Composer.cs
  - apps/windows/App/MainWindow.xaml.cs
  - apps/windows/Core/DraftStore.cs
  - apps/windows/Core/Accounts/DpapiFileStorage.cs
  - apps/windows/Core/PostDisplay.cs
  - apps/windows/Core/RepoRecords.cs
  - apps/windows/Core.Tests/DraftStoreTests.cs
  - apps/windows/Core.Tests/PostServiceTests.cs
  - apps/windows/Interop/CoreAccountClient.cs
  - apps/windows/Interop.Tests/ComposerTests.cs
  - docs/adr/0005-compose-post.md
  - https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/feed/defs.json
  - docs/adr/0008-ipados.md
  - docs/adr/0013-compose-image-paste-drop.md
  - docs/adr/0014-compose-video-upload.md
  - docs/adr/0028-macos-drafts.md
  - docs/adr/0030-retry-unsaved-renewals.md
  - apps/macos/Compose/LiveComposer.swift
  - core/Sources/YoruMimizukuKit/ComposerViewModel.swift
  - core/Sources/YoruMimizukuKit/Drafts/DraftFileStore.swift
  - core/Sources/YoruMimizukuKit/Drafts/ComposerDraft.swift
  - core/Sources/YoruMimizukuKit/Drafts/AccountDrafts.swift
  - core/Sources/BlueskyCore/XRPC/VideoUploadService.swift
  - core/Sources/BlueskyCore/XRPC/PostService.swift
  - apps/macos/Views/ComposerView.swift
  - apps/macos/Views/DraftsPopover.swift
  - apps/macos/QuitGuard.swift
  - apps/macos/AppDelegate.swift
  - apps/macos/Views/ComposerTextView.swift
  - apps/macos/Media/ImageEncoder.swift
  - apps/macos/Media/ComposerMediaIntake.swift
  - apps/macos/Media/VideoAttachment.swift
  - apps/ipados/Media/VideoAttachment.swift
  - apps/windows/App/ViewModels/ComposerViewModel.cs
  - apps/windows/App/Views/ComposerPane.xaml
  - apps/windows/App/Views/ComposerPane.xaml.cs
  - apps/windows/App/Services/VideoAttachment.cs
  - apps/windows/Core/VideoUploadService.cs
  - apps/windows/Core/PostService.cs
features:
  - name: Post / reply / quote (facets, mention resolution)
    macos: full
    windows: differs
    ios: full
    android: planned
    note: "Windows pins the sender and target in a right-pane editor so readers can keep browsing. macOS and iPadOS use a sheet (MainWindow.Composer.cs, [[app-shell]])."
  - name: Image attachment (up to 4, alt text)
    macos: full
    windows: full
    ios: full
    android: planned
    note: "Windows now exposes a per-image alt-text editor with a remove button and WIC downsampling/JPEG re-encode before upload; iPadOS uses PhotosPicker with alt-text fields and JPEG re-encoding ([[ipados]], [[windows]])."
  - name: Video attachment (one, alt text, exclusive with images)
    macos: full
    windows: differs
    ios: full
    android: planned
    note: "macOS (fileImporter), iPadOS (PhotosPicker) and Windows (FileOpenPicker) attach one video with a poster thumbnail and alt text; upload runs getServiceAuth → video service uploadVideo → getJobStatus poll → app.bsky.embed.video. Windows shows one combined upload/processing status instead of per-phase text, because the C# PostService runs the whole upload as one awaited call with no progress callback ([[windows]])."
  - name: Draft discard confirmation
    macos: full
    windows: full
    ios: differs
    android: planned
    note: "macOS and Windows save on close and confirm only an explicit discard. iPadOS keeps no drafts, so its sheet confirms cancellation of unsaved work (`0028-macos-drafts.md`, [[ipados]])."
  - name: Per-account drafts on the device
    macos: differs
    windows: full
    ios: none
    android: planned
    note: "macOS lists drafts in a popover beside the sidebar row, the user's choice, and does not encrypt them; Windows lists them in a menu at its 下書き button and encrypts them with DPAPI (`0028-macos-drafts.md`). iPadOS is out of that change's scope and keeps the composer in memory ([[ipados]])."
  - name: Interrupted post recovery
    macos: none
    windows: full
    ios: none
    android: planned
    note: "Only Windows keeps an interrupted post's record key and checks the server before sending again. ADR 0028 leaves this out on macOS (`0028-macos-drafts.md`, DraftStore.cs, [[windows]])."
---

# Composing Posts

The app posts to Bluesky. In addition to body text, it supports RichText posts with URLs (link facets), hashtags (tag facets), and mentions (mention facets), plus image posts (up to 4, each with alt text). Both top-level posts and replies are supported, and any post can be **quoted** (a record embed). Facets follow `app.bsky.richtext.facet` and express ranges with **UTF-8 byte offsets**. The detection logic is a Swift reimplementation of tempest's proven algorithm (`lib/tempest/post.rb`) (`0005-compose-post.md`).

## Scope

Included: top-level posts (`createRecord` / `app.bsky.feed.post`), replies (carrying the conversation root and parent refs), quote posts (`app.bsky.embed.record`, or `app.bsky.embed.recordWithMedia` when images accompany the quote), automatic facet detection (link / tag / mention), image posts (`uploadBlob` → `app.bsky.embed.images`), **video posts** (one video, exclusive with images, → `app.bsky.embed.video`), a 300-grapheme limit with a remaining counter, and submit-state management.

Excluded: external embeds (OGP link cards) on the *write* side — a posted URL becomes a link facet, not an `app.bsky.embed.external` record (the display side does render link cards; see [[timeline-streaming]]) — plus client-side video transcoding (the original bytes are sent as-is) and strict client-side video limit checks (`getUploadLimits`), video captions, scheduling / threads, post editing, and a `langs` UI input. YoruMimizuku does not support editing a post. The current `app.bsky.feed.defs` lexicon gives `postView` an `editedAt` timestamp for an edited post; neither core reads it, so the app shows no edited mark either ([app.bsky.feed.defs](https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/feed/defs.json)).

> Note: the design spec originally listed quote posts as out of scope (`0005-compose-post.md` §"含まないもの"). They have since been implemented in the core and both front ends, so this page documents the shipped behavior; the spec text predates that change.

## Module responsibility boundaries

- `FacetDetector` (`BlueskyCore/RichText`, pure): takes a string and returns link / tag as completed facets, and mentions as candidates (the `@handle` byte range + the handle string). Network-independent and unit-tested.
- `PostService` (`BlueskyCore/XRPC`, network): resolves candidate mention handles to DIDs via `getProfile` and converts only the resolved ones into mention facets. Combines with link/tag, sorts by byte start, assembles the record, and sends. If images exist, it `uploadBlob`s first. A quote target becomes a `StrongRef` (uri + cid) in the record's embed slot: `app.bsky.embed.record` alone, or `app.bsky.embed.recordWithMedia` when images are also attached (`PostWrite.swift` `PostEmbedWrite`).
- `ComposerViewModel` (`YoruMimizukuKit`, VM): input state, character count, and submit-ability only. It holds no facet detection or networking and delegates to `PostSubmitting`. It optionally carries a `quotedPost`; a quote with no body text is still submittable (quoting alone is valid). At submission it trims trailing whitespace and blank lines from the body (interior line breaks are preserved) so a draft ending in stray newlines is never published verbatim (`ComposerViewModel.swift` `trimmingTrailingWhitespace(of:)`).
- `LiveComposer` (`apps/macos/Compose`, wiring): assembles the sender / metadataResolver via `LiveServiceContext`, and calls `PostService`. On macOS it does not save refreshed tokens: the accounts did that at the renewal, or keep retrying ([[oauth-flow]]).

## Facet detection (key points)

Everything uses UTF-8 byte offsets (`byteStart` / `byteEnd`), symmetric with the display-side `RichText.segments`.

- **link**: a run starting with `https?://` up to whitespace. Trailing punctuation / closing brackets are excluded from the link range (matching the official `@atproto/api`; tempest does no trailing handling, so this improves on it to match official behavior).
- **tag**: accepts both half-width `#` and full-width `＃`. Must follow text start or whitespace. Digits-only (`#123`) is ignored. Trailing punctuation is stripped; a grapheme length over 64 is ignored. The `tag` value drops the leading `#`.
- **mention**: an `@` following text start, whitespace, `(`, or `[`, then a domain-form handle. `FacetDetector` returns candidates only; DID resolution is done by `PostService` via `getProfile`. On resolution failure the text stays plain (no facet added).
- **combination**: link / tag / mention are sorted by ascending `byteStart` into `record.facets`. If empty, the field is omitted.

## Data flow and the common pattern

On Apple platforms submission goes `ComposerViewModel.submit()` → `PostSubmitting.submit(_:)` → `LiveComposer` → `PostService.createPost(...)`. If images exist, each is `uploadBlob`ed (over DPoP) to obtain a `BlobRef`, then facets are assembled and `createRecord` is sent. On `401` (other than a nonce challenge) it refreshes and retries once. This 401 retry is the same common pattern as [[oauth-flow]].

On macOS the server's answer alone decides whether a post was sent. Once it accepts the post, the editor closes and the draft is deleted, even if renewed tokens could not be saved or the account was logged out in another window meanwhile (`0030-retry-unsaved-renewals.md`). A post without an answer still counts as failed and keeps its text, although it may have been published; [[windows]] checks the server instead (see "Interrupted writes").

For replies, the Apple client resolves the parent URI before sending via `getRecord` to fill `reply.root` / `reply.parent`. If the parent is itself a reply, its `reply.root` is inherited; if top-level, the parent becomes the root (matching tempest's `fetch_reply_refs`).

## Image upload

Up to 4. Each image is sent to `uploadBlob` as binary with its image MIME, yielding a `BlobRef` (`{ $type: "blob", ref: { $link: <cid> }, mimeType, size }`). Resizing / re-encoding / the 1 MB cap is handled app-side (downscaling on the macOS side if needed, considering the existing `ImageDownsampler`); the core only receives bytes and MIME.

On [[macos]], `ImageEncoder.encodeForUpload` accepts the AT Protocol image formats. PNG, JPEG, GIF, and WebP that already fit under the ~1 MB cap pass through untouched (so an animated GIF keeps its animation and a WebP keeps its encoding); anything larger, or in another format such as HEIC, is downscaled and re-encoded as JPEG. The composer takes attachments four ways, all normalized through the same encoder: the photo button (`fileImporter` for png/jpeg/gif/webp/heic), drag-and-drop onto the sheet outside the editor (`VStack.onDrop`), **drag-and-drop onto the body editor**, and **paste (Cmd+V)**. The body is a custom `AttachingTextView` (an `NSViewRepresentable` wrapping `NSTextView`) rather than `TextEditor`, because `TextEditor`'s own `NSTextView` consumes drops and pastes itself and would insert the file path as text. `AttachingTextView.paste(_:)` / `performDragOperation(_:)` divert image file URLs and raw image data (screenshots, browser copies) to the attach path and fall through to default behavior for plain text; `ComposerMediaIntake` turns a pasteboard snapshot into encoded attachments, preferring file URLs over raw data so a Finder item keeps its original bytes (`apps/macos/Media/ComposerMediaIntake.swift`, `apps/macos/Views/ComposerTextView.swift`, `apps/macos/Views/ComposerView.swift`).

On [[windows]], `ComposerPane` uses a `FileOpenPicker` for PNG/JPEG files. It shows thumbnails with per-image ALT fields and runs WIC downsampling / JPEG re-encoding (`ImageProcessing.PrepareAsync`). The editor passes typed `DraftImage` objects to the C# core. Pasting or dropping an image is still unsupported (`0013-compose-image-paste-drop.md`, `apps/windows/App/Views/ComposerPane.xaml.cs`).

On [[ipados]], compose is a sheet backed by the same `ComposerViewModel` and
`LiveComposer`. `PhotosPicker` loads images from the photo library, the app
compresses them to JPEG before upload, and each attachment has an alt-text field
(`apps/ipados/Views/ComposerView.swift`, `apps/ipados/Media/ImageEncoder.swift`).

## Video upload

A post can carry **one** video, which is **mutually exclusive** with images (atproto
allows a single media kind), enforced in `ComposerViewModel` (`canAddVideo` /
`canAddImage` each require the other to be empty). Unlike an image's single
`uploadBlob`, video upload is a multi-step flow against a *different* host with a
**Bearer** service-auth token (not DPoP), implemented in `VideoUploadService` and
`PostService.getServiceAuth` (core):

1. `getServiceAuth` on the user's PDS (DPoP) with `aud = did:web:<PDS host>`,
   `lxm = com.atproto.repo.uploadBlob`, `exp = now + 30m` → a short-lived JWT.
2. `uploadVideo` POSTs the raw bytes to `https://video.bsky.app/xrpc/app.bsky.video.uploadVideo?did=&name=`
   with `Authorization: Bearer <token>` → a job.
3. `pollUntilComplete` polls `app.bsky.video.getJobStatus` until `jobStatus.blob`
   is ready (or the job fails / times out).
4. `createPost` embeds the blob as `app.bsky.embed.video` (`video` + optional
   `aspectRatio` + `alt`), or `app.bsky.embed.recordWithMedia` with the video as
   media when the post also quotes. `LiveComposer` orchestrates steps 1–4 and
   threads refreshed tokens forward (the refresh token is single-use).

The flow is unit-tested with fakes (job-status decode for in-progress / completed /
failed, the polling state machine, the upload request shape, `getServiceAuth` query
building, the `app.bsky.embed.video` encoding); the live upload path is verified
manually with a real account.

On [[macos]] the composer adds a video button (`fileImporter` for `.movie` /
`.mpeg4Movie` / `.quickTimeMovie`); on [[ipados]] a second `PhotosPicker`
(`matching: .videos`). Both use `VideoAttachment` (AVFoundation) to read the pixel
dimensions (for `aspectRatio`) and a poster frame for the thumbnail, and show the
upload/processing phase (`ComposerViewModel.SubmitPhase`) while the post is in
flight (`apps/macos/Media/VideoAttachment.swift`, `apps/ipados/Media/VideoAttachment.swift`,
`core/Sources/BlueskyCore/XRPC/VideoUploadService.swift`).

On [[windows]] the C# core runs the same four steps: `PostService` asks the PDS for
the service-auth token (`aud` = `did:web:<PDS host>`, `lxm` =
`com.atproto.repo.uploadBlob`, 30-minute `exp`) through the account's DPoP client,
and `VideoUploadService` talks to the video service over the bare transport with
the Bearer token, polling every 2 s for up to 90 attempts
(`apps/windows/Core/PostService.cs`, `apps/windows/Core/VideoUploadService.cs`,
`VideoUploadServiceTests`, `PostServiceTests`). `ComposerPane` adds a 動画を追加
button (`FileOpenPicker` for `.mp4` / `.m4v` / `.mov`); `VideoAttachment` reads the
display size from the file's video properties (swapping width and height for a
clip recorded sideways) and the poster comes from the shell thumbnail. No
transcoding, as on macOS. While the post is on its way the pane shows
「動画をアップロード・処理中…」 for the whole upload rather than one line per
phase, since the core call reports no progress.

## UI entry points

macOS and iPadOS show a sheet. Windows uses the right pane. On the home view, `n` (no modifier) opens a new post and a post row's reply button opens a reply. A post row's repost button does not toggle directly: it opens a small menu offering **リポスト** (toggle the repost; "リポストを取り消す" when already reposted) and **引用** (open the composer as a quote of that post). The quote composer shows a read-only preview of the post being quoted. This repost/quote menu is present on both [[macos]] (a popover) and [[windows]] (a `MenuFlyout`). On `uploadBlob` failure the whole post is aborted (no partial send); a mention DID-resolution failure is non-fatal and the post continues with plain text.

## macOS composer follow-ups

The macOS composer shows a compact preview when opened as a reply: avatar, display
name / handle, and the first two lines of the replied-to post. The full parent
`PostDisplay` is held on `ComposerViewModel` for display, while submission still
passes only the parent URI through `PostDraft`. While submitting, the Post button
itself is replaced by a small progress indicator so the sheet does not resize.
`Command-Return` and `Control-Return` submit the draft when `canSubmit` is true
(plan `2026-06-08-macos-compose-notification-followups` (git history), `ComposerViewModel.swift`,
`apps/macos/Views/ComposerView.swift`).

The editor itself (`ComposerTextView` / `AttachingTextView`) uses the app font
family (Hiragino Sans) at a slightly larger fixed size (15pt) instead of the
smaller raw system body face, so the text being typed reads as clearly as the
rest of the UI, and its text container is flush-left with the rest of the sheet.
While an input method has marked text (for example, during Japanese conversion),
binding-to-view synchronization is deferred until composition finishes. This
keeps AppKit's marked and selection ranges valid while SwiftUI state updates
(`apps/macos/Views/ComposerTextView.swift`).
A `Divider` separates the text-input area (and any reply / quote / image previews)
from the footer controls — the attach button, remaining-character counter, and
Post button (`apps/macos/Views/ComposerView.swift`, `apps/macos/Views/ComposerTextView.swift`).

## Drafts on macOS

Since 2027-01-01 [[macos]] keeps an unsent post on the Mac, per account (`0028-macos-drafts.md`). A draft has content when it holds non-blank text, images, or a video. A reply or quote target alone is not kept, since reopening the composer recreates it (`ComposerViewModel.hasUnsavedContent`).

- **Saving.** The composer saves 450 ms after the last change, and before closing or quitting. Its footer shows 「下書きを保存しました」 only while the saved version equals what is on screen, and 「下書きを保存できませんでした」 after a failure (`ComposerDraft.swift`). The text and the alt text are saved, counted and posted as shown, also after undo and redo and while the input method is still converting; neither saving nor posting interrupts the conversion. macOS shows no inline predictions in these fields, since an unaccepted one would be saved too (`ComposerTextView.swift`, `AltTextField.swift`).
- **Closing.** × and Esc keep the draft and close without asking. Esc during Japanese conversion goes to the input method. If the save fails, the composer stays and asks: 編集を続ける or 保存せずに閉じる. Neither closes while a post is being sent; cancelling a post in flight is not implemented.
- **Quitting** waits for the saves in every window and account. When all succeed it does not ask. When one fails, it asks once: 編集を続ける or 保存せずに終了 (`QuitGuard.swift`). Quitting from the Dock, by log-out or by an update works with the composer open. ⌘Q does not, as before (`AppDelegate.swift`).
- **The list.** 下書き in the sidebar opens a popover with the newest draft first ([[app-shell]]). A draft opens with its text, attachments, alt text, and reply or quote target. One being edited in another window is shown dimmed as 「別のウィンドウで編集中」 and cannot be opened twice.
- **Discarding.** The trash in the list and in the composer asks first: 「下書きを破棄しますか？」. If another window opened or changed the draft meanwhile, it is kept, with the toast 「別のウィンドウで変わったため、破棄しませんでした」.
- **Posting** always goes to the account the draft belongs to, whichever account its window shows by then. The draft is deleted only after the post succeeds; a failed post keeps it. If the text or the attachments change while the post is being sent, the composer stays open with them after it succeeds and says 「投稿しました。送信中に変えた内容は、ここに残っています。」. If the composer is emptied meanwhile and the post fails, what was sent comes back. A post cannot start while the composer is closing. If the post succeeds but the deletion fails, the app says 「投稿済みですが、下書きを削除できませんでした」. A failed save does not block posting, unlike on Windows, because posting ends the need for the draft.
- **Accounts.** Drafts are stored apart from the sign-in, so they survive logging out and an expired session. A window lists only its own account's drafts. After a re-login the open composer's draft is in the list. If it could not be saved, the composer opens again instead (`AccountDrafts.swift`).
- **Files.** `~/Library/Application Support/as.ason.YoruMimizuku/drafts/<DID>/<UUID>/` holds `draft.json` and a copy of each attachment, unencrypted and with no size limit. A draft that cannot be read is counted at the foot of the list with 「Finder で表示」 and never altered. A missing attachment is left out, and the composer says how many were (`DraftFileStore.swift`).

Two limits remain. If the app quits while a post is being sent, the draft stays although the post may exist. The one-line reply field in the detail pane is not saved until it is opened in the composer.

## Draft discard protection on iPadOS

[[ipados]] keeps the composer in memory. Cancel closes at once when there is no content, and otherwise asks 「下書きを破棄しますか？」 with 破棄する and 編集を続ける. Swiping the sheet down is blocked while there is content or a post is being sent, and so is Cancel during a post. Interactive verification is still pending (see [[manual-verification]] P0-4).

## Windows editor and recovery

The Windows desktop design deliberately keeps the timeline available alongside the editor at normal widths. Ctrl+N opens a new post. The sidebar and timeline command bar have no compose button (`MainWindow.xaml`, `FeedView.xaml`). New posts and quotes open in the right pane. Replies open the thread and focus the editor below it. Moving to another post changes the page above the editor. The sender DID, reply root and parent or quoted URI and CID stay with the draft. A reply needs both strong references from the original post. If the root of a reply is missing, the editor refuses to guess it. Opening the same saved draft in a second window brings its editor forward (`MainWindow.Composer.cs`, `PostDisplay.cs`, [[app-shell]]).

The body shows graphemes remaining. Windows checks the [post limits](https://raw.githubusercontent.com/bluesky-social/atproto/main/packages/api/lexicons/app/bsky/feed/post.json) of 300 graphemes and 3,000 UTF-8 bytes before uploading. The [image limit](https://raw.githubusercontent.com/bluesky-social/atproto/main/packages/api/lexicons/app/bsky/embed/images.json) is 2,000,000 bytes per image and the [video limit](https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/embed/video.json) is 300,000,000 bytes. Attaching one kind disables the other until the user removes it. Enter alone never posts. A fresh Ctrl+Enter in the body submits only outside IME conversion. Text and ALT edits reach the model synchronously so closing or submitting in the same input cycle keeps the last edit (`ComposerPane.xaml.cs`, `PostDraft` in `PostService.cs`).

### Device-local drafts

- Windows saves after 450 ms of inactivity and flushes edits before switching editors, switching accounts, signing out or closing. Esc in the body and 下書きを閉じる keep the draft. Only a successful save shows 「下書きを保存しました」. A failed save keeps the editor open, warns before closing and blocks posting. Explicit discard asks for confirmation. While sending, the editor and its window stay open.
- Each DID has a separate encrypted index under `%LOCALAPPDATA%\YoruMimizuku\drafts`. Windows DPAPI protects the body, ALT, targets, pending record and separate copies of attachments for the Windows user. The sidebar reads only the index. Opening a draft loads its media, even if the original file has moved. A restored video shows its filename and ALT. The shell thumbnail is available only when picking the file. Saves check the revision, so a stale window cannot overwrite or discard newer edits. Removing an attachment releases its copy after saving the change. If a file is locked, the encrypted index records it for removal on the next access, including after restart (`DraftStore.cs`, `DpapiFileStorage.cs`, `DraftStoreTests.cs`).
- Signing out keeps drafts on this device, separate from account credentials, so the same DID can recover them after signing in again. The user can discard them before signing out. An expired session must resume with the same DID while an editor is open. Signing in or reconnecting never posts automatically ([[oauth-flow]], `MainWindow.xaml.cs`).

### Interrupted writes

1. Save the draft, prepare media and facets, then save the exact record with a [TID](https://atproto.com/specs/tid) as its [createRecord key](https://raw.githubusercontent.com/bluesky-social/atproto/main/lexicons/com/atproto/repo/createRecord.json). If either save fails, the write does not start. A known connectivity failure before dispatch or a definitive rejection of the initial write leaves an editable draft.
2. A lost response, timeout or ambiguous failure keeps that pending record read-only across launches. 結果を確認 uses [getRecord](https://raw.githubusercontent.com/bluesky-social/atproto/main/lexicons/com/atproto/repo/getRecord.json) on the sender's PDS with the same collection and key. Only a named `RecordNotFound` response permits a separate 同じキーで再送 action. It checks again before sending the identical record. A failed lookup, generic 404 or different record keeps the draft and blocks resending.
3. A successful write must return the intended URI and a CID. A successful lookup also requires matching record content. Only then does the app remove that draft and its media. If cleanup fails, the app reports that the post succeeded. Discarding an unresolved draft explicitly warns that it may already have been posted (`RepoRecords.cs`, `PostService.cs`, `CoreAccountClient.cs`, `ComposerViewModel.cs`, `ComposerTests.cs`).
