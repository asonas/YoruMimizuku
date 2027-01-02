---
status: accepted
---

# Renewed Tokens the Keychain Refuses Are Retried

- Date: 2027-01-02
- Target: `core/Sources/BlueskyCore` (`UnsavedRenewals`, accounts), `core/Sources/PlatformApple` (`SessionGuard`), `apps/macos` (`LiveComposer`, `AppDelegate`); the app code of `apps/ipados` and `apps/windows` unchanged
- Builds on: `0028-macos-drafts.md`, `0029-hold-token-renewals.md`

Sending a post can include a renewal. When the Keychain refused the new tokens,
macOS showed a post that the server had accepted as failed and kept its draft,
so sending it again published it twice. The tokens were lost as well: once the
access token expired too, every request failed, and the next launch had to ask
for a sign-in.

## Decisions

- **The server's answer alone decides whether a post was sent.** The composer no
  longer saves tokens. The gate has dealt with them at the renewal, before the
  post is sent again (`0029`), so nothing stands between the server's answer and
  closing the editor. An answer that never arrives still counts as a failure.
- **Tokens the Keychain refused stay in memory and are tried again**: every 30
  seconds, before sleep, after the wake, when the app comes to the front, and
  before quitting. A retry only writes the same Keychain item in the same way.
  Renewing again instead would send a used token. A Keychain that asks for a
  password asks on every try, so the interval is not shorter, and coming back
  from that prompt does not count as coming to the front: cancelling it would
  otherwise bring it up again at once.
- **Meanwhile the app works with the kept tokens.** Reading an account returns
  them in place of the used ones, so timelines and posts go on even after the
  access token has expired.
- **A retry writes only over the tokens it replaces.** It compares with the
  stored record first. A later renewal or sign-in is not overwritten, and a
  removed account does not come back.
- **Logging out forgets the kept tokens, even if the Keychain refuses to delete
  the record.** The record left behind still looks like the one to update, so
  the account is marked as logged out until the next sign-in.
- **Reading never waits for a write.** A Keychain write may not return while the
  system asks for a password. Showing and switching accounts take no lock that a
  token write holds. The limits of `0029` before sleep and quitting include the
  retry.
- **The tokens are kept in memory only.** A file would survive quitting, but it
  would hold tokens outside the Keychain.

## Not covered

If the app quits, crashes or is force-quit while the Keychain still refuses, the
next launch asks for a sign-in.

Logging out or signing in while a Keychain write does not return waits for that
write.

iPadOS shares the core, so it keeps the tokens and retries every 30 seconds
while it runs, but not when it goes to the background or returns. Its composer
still reports renewed tokens itself, so a post that needed a renewal is shown as
failed if the account is logged out in another window meanwhile. Windows does not
retry.
