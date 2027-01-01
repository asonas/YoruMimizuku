---
status: accepted
---

# macOS Keeps Unsent Posts as Drafts

- Date: 2027-01-01
- Target: `core/Sources/YoruMimizukuKit/Drafts`, `apps/macos` (composer, sidebar, quitting); `apps/ipados` and `apps/windows` unchanged
- Builds on: `0005-compose-post.md`, `0014-compose-video-upload.md`, `0027-windows-csharp-core.md`

An unsent post on macOS lived only in memory: quitting, signing in again or
confirming the close lost it. Windows already kept drafts. macOS now saves them
on the Mac, per account, and lists them from the sidebar.

## Decisions

- **The list opens beside the sidebar row, as a popover.** The user chose it
  over showing the drafts in the middle column, where Windows has them. The
  timeline stays where it was, and the composer is a sheet on macOS anyway.
- **Closing keeps the draft without asking.** ×, Esc and quitting save and
  close. Only discarding asks. The app stops and says so when a save fails,
  because closing then would lose the text. A reply or quote with no text and
  no attachment is not kept: opening the composer again recreates it.
- **One folder per draft**, in
  `~/Library/Application Support/as.ason.YoruMimizuku/drafts/<DID>/<UUID>/`,
  with `draft.json` and a copy of each attachment as its own file. The list
  reads only the JSON, and typing rewrites only the JSON, however large the
  video is. Attachments are written first and `draft.json` last, atomically, so
  the JSON is what commits a save; deleting starts with the JSON for the same
  reason.
- **The reply and quote targets are stored as shown**, with URI and CID, so a
  draft opens offline. Posting still reads the parent record from the server,
  as before.
- **The JSON has `version: 1` and optional fields.** A field added later is
  absent in older files and reads as its default. Kinds and warnings are
  written as their own strings, not as Swift case names. A change that older
  code must not misread raises the version.
- **What cannot be read is left alone.** A broken `draft.json`, a newer
  version, or a draft whose ID or account does not match its folder is counted
  in the list, with a button that shows it in Finder. The app never rewrites or
  deletes it. A missing or truncated attachment is left out, and the composer
  says how many were.
- **No limit on size or number.** Refusing to save would lose the work the
  feature exists to keep. A full disk is a failed save, which the app reports.

## Not encrypted

The files are readable by the Mac user only (folders are `0700`) but not
encrypted, like the saved filters. Windows encrypts its drafts with DPAPI. On
macOS the equivalent is a key in the Keychain; losing it would lose every
draft, and FileVault already covers a stolen Mac. Tokens stay in the Keychain.

## Quitting with the composer open

AppKit ignores `terminate` while a window has a sheet. The quit event handler
ended each sheet first, but SwiftUI attaches its sheet again before the next
run-loop turn, so the app did not quit from the Dock while the composer was
open. The handler now clears `preventsApplicationTerminationWhenModal` on every
window instead, and `applicationShouldTerminate` waits for the saves.

## Not covered

Windows also keeps the record key of an interrupted post and checks the server
before sending again (`docs/wiki/behaviors/compose-post.md`). macOS does not: if
the app quits while a post is being sent, the draft stays, and the post may
already exist.
