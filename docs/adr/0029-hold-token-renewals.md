---
status: accepted
---

# Token Renewals Are Held Around Sleep and Quitting

- Date: 2027-01-01
- Target: `core/Sources/BlueskyCore` (`RefreshGate`, accounts), `core/Sources/PlatformApple`, `apps/macos`, `apps/ipados`; `apps/windows` unchanged
- Builds on: `0002-overall-design.md` §5, `0018-session-reauth.md`

Signing in again was needed days before the 14 days the server allows a public
client. `0018` assumed that only a long sleep ends a session and that the
refresh code was sound. It missed one case: a refresh token works once, and the
authorization server deletes the whole session when a used one comes back. If
the app sends a token and never stores the answer, the next renewal does exactly
that. Quitting during a renewal, and sleep cutting its connection, both lose the
answer. A sleeping Mac also wakes in the dark for a few seconds at a time, and
the pollers used to start renewals then.

## Decisions

- **No token request starts between the notice and the return.** Will-sleep,
  will-terminate and did-enter-background put a hold on `RefreshGate`. Callers
  wait, and continue after the wake or the return to the foreground. Failing
  them instead would show errors for something that fixes itself.
- **A request already out gets a limited time to be answered and saved**:
  10 seconds before sleep, 5 before quitting, 20 in the background on iPadOS.
  Quitting has the shortest limit because someone is waiting for it. macOS
  allows 30 seconds before sleep.
- **The sleep handler blocks.** macOS delays sleep only while an observer has
  not returned. The gate's holds are behind a lock instead of the actor for this
  reason, and saving never needs the main thread.
- **Quitting waits before the drafts are saved**, in
  `applicationShouldTerminate`, with the windows still working. Saving the
  drafts stays the last thing before the reply (`0028-macos-drafts.md`), so text
  typed during the wait is kept. Blocking in `willTerminate` instead would throw
  that text away; it remains only as the backstop for a request that starts at
  the last moment. Choosing to keep editing releases the hold. A post that needs
  a renewal waits meanwhile, but saving the drafts does not wait for a post that
  has not been sent, and its draft stays.
- **The server's metadata is fetched again after a hold.** The token is sent
  only right after that fetch succeeded, so a wake without a network fails
  before the token leaves. The fetch before a renewal ignores the URL cache:
  bsky.social lets the document be cached for 5 minutes, and a cached copy says
  nothing about the network.
- **A used refresh token is never sent**, even after its result has left the
  cache. The request fails, and the next one reads the stored token.
- **The log names the reason.** The server tells a session that reached its
  limit from one ended by a used token, and the app now logs which, with the
  number of days since the sign-in. It logs its own names for the reasons, never
  the server's text. Pollers keep retrying a dead token, so only the first
  refusal of a token is logged: the later ones all say that the token is
  unknown.
- **`signedInAt` is an optional field of the stored account.** 2.6.0 ignores it
  and drops it when it saves, and a record without it reads as an unknown date.
- **The apps make their accounts through `GuardedAccounts`**, which also makes
  the guard and the log. An app that forgot to connect them would lose all of
  the above without an error, and no test builds an app's entry point.

## Not covered

If the server answers and the connection fails before the answer arrives, the
app cannot tell that from a request that never arrived. It sends the same token
again, and the session ends. Waiting does not help: unlike app password
sessions, OAuth sessions have no grace period for a used token. The same holds
when a limit above passes, the app crashes or is force-quit, or the app ends
while the Keychain still refuses to save (`0030-retry-unsaved-renewals.md`). Two
copies of the app running at once do not know about each other's renewals.

If macOS says that it will sleep and then sends neither the wake notice nor the
one that the screens woke, loads and posts that need a renewal wait until the
next wake that it does announce, or until the app is restarted. There is no
error and no log entry. Quitting still works. A time limit on the hold would
let a renewal start in a dark wake.

Windows neither waits for a renewal when it quits nor holds renewals around
sleep, and does not log the reason.
