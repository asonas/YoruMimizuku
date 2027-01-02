---
title: Authentication (OAuth + DPoP)
type: behavior
updated: 2027-01-02
sources:
  - apps/windows/App/MainWindow.Composer.cs
  - apps/windows/App/ViewModels/ComposerViewModel.cs
  - core/Sources/BlueskyCore/OAuth/OAuthCallback.swift
  - core/Sources/BlueskyCore/Account/AccountManager.swift
  - docs/adr/0002-overall-design.md
  - docs/adr/0008-ipados.md
  - docs/adr/0018-session-reauth.md
  - docs/adr/0029-hold-token-renewals.md
  - docs/adr/0030-retry-unsaved-renewals.md
  - core/Sources/BlueskyCore/Account/UnsavedRenewals.swift
  - core/Sources/BlueskyCore/OAuth/RefreshGate.swift
  - core/Sources/BlueskyCore/OAuth/SessionExpiry.swift
  - core/Sources/BlueskyCore/OAuth/SessionRefresher.swift
  - core/Sources/PlatformApple/GuardedAccounts.swift
  - core/Sources/PlatformApple/SessionGuard.swift
  - core/Sources/PlatformApple/SessionLog.swift
  - apps/windows/Core/Accounts/AccountState.cs
  - core/Sources/YoruMimizukuKit/SessionReauth.swift
  - apps/windows/App/MainWindow.xaml.cs
  - apps/windows/Interop/CoreClient.cs
features:
  - name: OAuth login (PKCE + DPoP)
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Browser authorization
    macos: full
    windows: differs
    ios: differs
    android: planned
    note: "macOS and iPadOS both use ASWebAuthenticationSession, but iPadOS anchors presentation to a foreground UIWindowScene; Windows has no ASWebAuthenticationSession, so it embeds WebView2 for the two-step login (`0027-windows-csharp-core.md` §3) ([[ipados]], [[windows]])."
  - name: Token refresh & session recovery
    macos: full
    windows: differs
    ios: full
    android: planned
    note: "While composing, Windows requires the original DID to resume so re-authentication cannot redirect a draft (MainWindow.xaml.cs, [[compose-post]]). Windows does not yet hold renewals around sleep and quitting, retry a save that failed, or log why a session ended."
---

# Authentication (OAuth + DPoP)

YoruMimizuku authenticates with Bluesky OAuth (PKCE + DPoP). App passwords are not used. OAuth is a public client (`token_endpoint_auth_method: none`), so there is no client secret. DPoP private keys and OAuth tokens are all stored in the Keychain and must never be written to the repository or logs (`0002-overall-design.md` §5, AGENTS.md "Publishing Policy").

## client-metadata.json

A native OAuth client must publish a single static JSON at an HTTPS `client_id`. YoruMimizuku hosts it on `ason.as` (`https://ason.as/yorumimizuku/client-metadata.json`). The redirect uses the custom scheme `as.ason:/callback`, opened via `ASWebAuthenticationSession`. The v1 scope is `atproto transition:generic` (general read/write); the plan is to narrow it once granular scopes are available (§5.1, §5.4). The public metadata copy lives in the repo at `docs/client-metadata.json`.

## Login flow

1. Identity resolution: input handle → DID (`com.atproto.identity.resolveHandle` or DNS / `.well-known`) → resolve the PDS endpoint from the DID document.
2. Authz server discovery: PDS `/.well-known/oauth-protected-resource` → identify the authorization server → fetch `/.well-known/oauth-authorization-server` metadata.
3. PAR (Pushed Authorization Request): POST the PKCE challenge, scope, and DPoP proof; receive a `request_uri`.
4. Browser authorization: open the authorize endpoint via `ASWebAuthenticationSession`; the user approves in the browser.
4b. Callback check: before the code is exchanged, the callback must carry exactly one `state` and one `iss`, equal byte for byte to the request's state and the discovered authorization server's issuer (RFC 9207, against mix-up); an error response is checked the same way before it is reported (`OAuthCallback.verified`, #15).
5. Token exchange: exchange the authorization code with DPoP binding (including nonce retry). Obtain access / refresh tokens and a DPoP nonce. The token response's `sub` must be the DID resolved at the start and its `scope` must include `atproto` (`TokenResponse.verifyLogin`).
6. Storage: store tokens and the DPoP private key per-DID in the Keychain.

(`0002-overall-design.md` §5.2). Each step was built as its own plan: discovery (`oauth-discovery`), PAR + authorize URL (`oauth-par-authz-url`), the PKCE/DPoP sender (`oauth-pkce-dpop-sender`), token exchange (`oauth-token-exchange`), the orchestrator that wires them together (`oauth-client-orchestrator`), the DPoP module (`dpop`), and the app-side login wiring (`login-integration`).

## DPoP essentials

A P-256 key is held in the Keychain (Secure Enclave use is a later decision). Every request carries `Authorization: DPoP <token>` plus a DPoP proof header (`htm` / `htu` / `iat` / `jti` / `ath` = access-token hash / `nonce`). On `401 use_dpop_nonce`, rebuild the proof with the returned `DPoP-Nonce` and retry exactly once. This round trip is centralized in a dedicated wrapper. Refresh is also DPoP-bound (§5.3, the `DPoP` module in §4.3).

This "401 → refresh → retry once" pattern is the common shape reused across XRPC calls; the composer ([[compose-post]]) and the search service ([[filters]]) follow the same convention.

## Token refresh: coalescing and session expiry

atproto refresh tokens are **single-use and rotated** — each `refresh_token` grant returns a new refresh token and immediately invalidates the previous one. Because several views poll independently (home, notifications, and each filter tab every 30s; see [[timeline-streaming]]), two of them hitting a 401 at the same time would both refresh with the same snapshot token, and atproto would reject all but the first with `invalid_grant`. Worse, a consumed token persisted to the Keychain never self-heals, so every later refresh keeps failing and retrying is futile.

Two pieces address this:

- **`RefreshGate` (coalescing).** A shared actor (`core/Sources/BlueskyCore/OAuth/RefreshGate.swift`) keyed by the refresh-token value. Concurrent renewals for the same token collapse into a single network call, and a straggler still holding the now-consumed token reuses the cached result instead of replaying the dead one. One shared instance lives on `AccountManager.refreshGate` and is threaded through every XRPC service (via `LiveServiceContext`), so all tabs coalesce. Failures are not cached, so a genuinely dead token still surfaces its error. A token it has already used is never sent again: once the result has left the cache, the request fails and the next one reads the stored token. Covered by `RefreshGateTests`.
- **Saving renewed tokens (#16).** The account manager's gate saves each renewal the moment it completes, before any waiting request retries, so a request that fails afterwards cannot leave only the used refresh token stored. The gate records every refresh token the server rotated, and `AccountManager.updateTokens(did:session:…)` drops a refresh token already used and tokens signed with another DPoP key than the stored session's (a re-login replaced it), so a request that renewed earlier but reports late cannot bring back an invalidated token. Account adds, removals and token writes share one lock; iPad windows share one manager.
- **`UnsavedRenewals` (a Keychain that refuses).** Tokens that could not be saved stay in memory and are written later, without another renewal (`0030-retry-unsaved-renewals.md`). Reading an account returns them in place of the used ones, so loading and posting go on. The app tries again every 30 seconds while it runs; macOS also tries before sleep, after the wake, when the app comes to the front, and before quitting. A retry writes only if the stored record still holds a token that the kept ones replaced, so it cannot undo a later renewal or sign-in. Logging out forgets the kept tokens and stops every token write for the account until the next sign-in, even if the Keychain refuses to delete the record. A token write that does not return blocks neither reading nor switching accounts.
- **`SessionExpiry` (recovery).** When a refresh fails irrecoverably (`tokenRequestFailed` with `invalid_grant`; see the parsed OAuth error body in `OAuthError`), `SessionExpiry.reportIfExpired` posts a notification. The view models call it from their error paths (load / refresh / scroll / compose). On both macOS and iPad, `RootView` now **keeps** the account instead of dropping it: the pure helper `SessionReauth.onExpiry(currentDID:currentHandle:isPending:)` (`core/Sources/YoruMimizukuKit/SessionReauth.swift`) turns the event into a `ReauthRequest?` (nil if there is no current account, or if a re-auth is already pending — the idempotency guard against repeated poll-driven notifications). `RootView` sets its in-memory re-auth state from that request and auto-presents the existing `LoginView` in a sheet, bound to a dedicated re-auth `LoginViewModel` pre-filled with the expired account's handle, while the stale authenticated UI stays mounted behind the sheet. If the user cancels, the sheet closes but the re-auth state is not cleared, so a persistent `SessionReauthBanner` ("セッションが期限切れです" / "再ログイン") sits above the still-visible timeline as the fallback to re-open the sheet. On success, `AccountManager.add` replaces the same DID's tokens and DPoP key in place, the re-auth state clears, and the authenticated subtree's id (a `SignedInSession`: the DID and `reauthGeneration`) changes to force a fresh mount that reloads with the new tokens. Switching accounts or explicit logout also clears the re-auth state; only logout still deletes the account via `removeAndAdvance` (§ [[accounts]]). Retrying a dead session is futile, so the app routes to re-authentication instead of requiring a from-scratch re-add (`0018-session-reauth.md` §5).

### Session expiry on Windows

[[windows]] keeps the same contract over the C# core. Every account-scoped call goes through `CoreClient.ForAccount(did)`, so a timeline, notification, thread, author-page, post or like call can each find the session dead. When the refresh grant answers `invalid_grant` (`OAuthException.IsSessionExpired`), the call fails with `CoreException.SessionExpired` and `ICoreClient.SessionExpired` is raised with the DID (`apps/windows/Interop/CoreClient.cs`). Each `MainWindow` showing that DID keeps the account, logs `Session expired; prompting re-auth for <did>` (the DID only, never token material), and shows the login view pre-filled with the handle over its shell, which stays loaded. While a re-auth is pending, later expiries are ignored. キャンセル returns to the shell, where an `InfoBar` (「セッションが期限切れです」 / 「再ログイン」) re-opens the login view. A successful sign-in replaces the DID's tokens and DPoP key in place (`AccountManager.CompleteLoginAsync`, which also drops the account's in-memory refresh state) and re-enters the shell, which takes a fresh client and reloads the selected tab. Signing in as a different account adds that account and normally makes it current. Windows deliberately makes an exception while an editor is open. It restores the original DID as current and prompts again so the draft cannot be sent under another identity. Signing in to the original account resumes the existing editor without submitting it (`MainWindow.xaml.cs`, [[compose-post]]). The expired account stays stored and prompts again the next time it is used (`0018-session-reauth.md` §5.4). Windows has no wake hook. After sleep the first poll's 401 drives the refresh, coalesced per account, and an `invalid_grant` there takes the same path (`apps/windows/App/MainWindow.xaml.cs`).

### Renewals around sleep, quitting and the background

The authorization server deletes the whole session when a used refresh token comes back, and OAuth sessions have no grace period. An app that sends a token and never stores the answer is therefore signed out at its next renewal. macOS and iPadOS keep renewals away from the moments that lose answers (`0029-hold-token-renewals.md`, `core/Sources/PlatformApple/SessionGuard.swift`):

| Notice | New token requests | A request already out |
|---|---|---|
| macOS: the Mac will sleep | wait until the wake | gets up to 10 seconds, including the retry of an earlier save; sleep waits for it |
| macOS: the app is quitting | wait; they start only if the user chooses to keep editing | gets up to 5 seconds, including that retry, before the drafts are saved ([[compose-post]]); the windows work until then |
| iPadOS: every window is in the background | wait until the app is in front again | gets up to 20 seconds of background time |

- Requests that need a renewal meanwhile wait instead of failing, and share one renewal afterwards. This also covers a Mac's dark wakes, when the pollers run for a few seconds.
- "Answered" means that the new tokens are in the Keychain.
- After a hold, the authorization server's metadata is fetched again right before the token is sent. A wake without a network therefore fails before the token leaves, and the next request tries again. The fetch before a renewal ignores the URL cache, because bsky.social lets the document be cached for 5 minutes.
- Both apps make their account manager through `GuardedAccounts`, which also makes the guard and the log below, so neither can be left out.
- On macOS every window renews the session of the account it shows as soon as the Mac wakes, because the access token has likely expired. Windows showing the same account share one renewal. iPadOS waits for the first refused request.

If a sleep notice is followed by neither wake notice, whatever needs a renewal waits until the next announced wake or a restart of the app, without an error or a log entry.

What remains: if the server answers and the connection fails before the answer arrives, the app cannot tell that from a request that never arrived. It sends the same token again, and the session ends with the reason `refreshTokenReplayed`. The same happens when a limit above passes, when the app crashes or is force-quit, and when the app ends while the Keychain still refuses to save.

[[windows]] does none of this yet: it neither waits for a renewal when it quits nor holds renewals around sleep (`apps/windows/Core/Accounts/AccountState.cs`).

### Why a session ended

On macOS and iPadOS the unified log, category `Session`, names the reason with the number of whole days since the sign-in (`SessionExpiry.reason`, `SessionLog`):

| Logged | The server said | Meaning |
|---|---|---|
| `sessionExpired` | `Session expired` | the limit counted from the sign-in, which renewals do not extend |
| `refreshTokenExpired` | `Refresh token expired` | too long without a renewal |
| `refreshTokenReplayed` | `Refresh token replayed` | a used token was sent, see above |
| `invalidRefreshToken` | `Invalid refresh token` | the server does not know the token, for example because the session was deleted |
| `other` | anything else | |

Read it with `/usr/bin/log show --info --last 1d --predicate 'subsystem == "as.ason.YoruMimizuku" && category == "Session"'`. macOS keeps these entries for a limited time. Only the first refusal of a token is logged, because every later one says that the token is unknown. The log never contains the server's text, tokens, keys, DIDs or handles. The days are unknown for an account signed in with 2.6.0 or earlier ([[accounts]]). A renewal whose tokens could not be stored is logged once, and once more when they are stored later; failed retries in between are not. `Session expired; prompting re-auth` follows when a window asks for the sign-in (`Session expired while asleep; …` after a wake).

## Multi-account

A successful login is persisted per-DID and managed by `AccountManager`; each window holds its own active account and switching is instant. How accounts are stored, indexed, and switched is covered in [[accounts]].

## Where it lives in the core

The OAuth state machine, DPoP proof generation, and identity resolution live in `core/Sources/BlueskyCore` (`OAuth/` / `DPoP/`); Apple-only implementations such as the Keychain are separated into `PlatformApple` ([[macos]]). Tests avoid the real network and verify against `URLProtocol` stubs / fakes (§11).

On [[ipados]], login uses the same client metadata and redirect URI, but the
browser adapter lives under `apps/ipados/Auth` so it can return a `UIWindow`
presentation anchor for `ASWebAuthenticationSession`
(`0008-ipados.md` §7).
