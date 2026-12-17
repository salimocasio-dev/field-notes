# Call-token server: design page

Written Nov 26 2026 for story `#248` (Epic `#238`, "Danny is safe before outsiders call"). **Revised Dec 17 2026 for story `#1603` (M32, migration epic `#1571`)** so phones can call Danny safely without touching Danny's ElevenLabs lock. No code and no spend in this story. This page is the security design that `#1604` (M33, the call server in `coqui-next/services/call-relay/`) and `#1605` (M34, the phone call client) build from. **Salim approves this page before M33 starts.**

## What changed on Dec 17, in one paragraph

The Nov 26 version had our server open the ElevenLabs agent connection and send the website's address (`Origin: https://salimocasio-dev.github.io`) on behalf of phones. That is origin spoofing: it pretends a phone is the website, so it quietly goes around the origin lock that only Salim may change. It is withdrawn. Phones now **never** connect to Danny's ElevenLabs agent. They talk only to our call server, which proves who is calling and which app is calling with Google's own checks (Firebase Auth and Firebase App Check), enforces tighter limits than the agent's, and uses ElevenLabs only through its voice APIs with a restricted key. Danny's agent settings stay exactly as they are.

---

## 1. What Salim decided

- *(Standing rule, `AGENTS.md` guardrail 4)* No AI changes Danny's ElevenLabs allowlist, origin lock or rate limits.
- *(Dec 15 2026, [page 41](41-dynamic-town-quests.md))* Google Cloud is the backend: Cloud Run, Firestore, Firebase Auth. This replaces the Cloudflare Worker host of the Nov 26 version.
- *(Dec 16 2026)* Danny calls in the TypeScript app run on our own pipeline. ElevenLabs is the only voice company: it speaks Danny's lines and turns the learner's speech into text. The ElevenLabs agent product is not used for the new app. Danny's voice can be any Puerto Rican one. That pipeline's own design (turns, rules, test) is a separate page, still a draft.
- *(Dec 16 2026)* No paid call runs without his yes and the amount.

Everything else on this page is an AI design choice, marked **(AI choice)**, for Salim to approve.

---

## 2. What the provider says (checked Dec 17 2026)

From ElevenLabs' own documentation. Nothing here was tested with a live call or key.

| Fact | Source |
| :--- | :--- |
| An agent uses **one** sign-in method: signed URLs (`enable_auth`) **or** an allowlist. ElevenLabs says not to configure both on the same agent. | [Agent authentication](https://elevenlabs.io/docs/eleven-agents/customization/authentication) |
| The allowlist compares the connecting request's origin with up to 10 hostnames, exact match only. | same page |
| A signed URL is valid for 15 minutes; a call already open keeps going after that. ElevenLabs says signed URLs only prove the request came from an authorised source, so per-user limits are the app's job. | same page |
| API keys can be restricted three ways: which endpoints they may use (scope), a credit quota, and IP allowlisting. Keys start restricted. | [API keys](https://elevenlabs.io/docs/overview/administration/workspaces/api-keys), [API authentication](https://elevenlabs.io/docs/api-reference/authentication) |
| Short-lived single-use tokens exist for some endpoints, for client-side use, including realtime speech-to-text. | [API authentication](https://elevenlabs.io/docs/api-reference/authentication), [client-side realtime transcription](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/client-side-streaming) |

What the docs do **not** say, so this design does not depend on it:

- how the agent treats a connection with no `Origin` header, or what the dashboard's "require origin header" switch does exactly;
- whether a client holding a signed URL can still send its own dynamic variables or overrides.

### What follows from that

The Nov 26 plan was to switch Danny's agent to signed URLs **and** keep the allowlist on. The provider says not to combine them, and the phones' app origins (`capacitor://localhost` on iPhone, `https://localhost` on Android) are not on the allowlist. So the agent can serve phones only by (a) sending a forged `Origin`, (b) adding `localhost` origins to the allowlist, which would let any page on any developer's `localhost` call Danny, or (c) dropping the allowlist for signed URLs. (a) is spoofing, and (b) and (c) change Danny's lock, which only Salim may do. **So the phones do not use the agent at all.** (AI choice, following from Salim's Dec 16 decision.)

---

## 3. Danny's ElevenLabs agent: no change

Target agent: **`Coquí – Danny v2`** (`agent_3301m795q3xtfpx8c99zc0s870vm`). Every setting stays exactly as it is today:

| Setting | Stays |
| :--- | :--- |
| Allowlist | exactly `salimocasio-dev.github.io` |
| Origin lock (origin header required) | on |
| Authentication (`enable_auth`) | as today (off); not switched on |
| Daily call limit | 15 a day |
| Concurrent calls | 2 |
| Overrides | off |

The agent keeps serving only the live Flutter website from that address, until the Flutter app is retired (M40–M42). What happens to the agent after that is Salim's call. No phone, no TypeScript build and no server of ours connects to it, and nothing of ours ever sends `Origin: https://salimocasio-dev.github.io` from a server.

---

## 4. How a phone call is set up

```text
Phone app ──(1) POST /v1/call-token ──────────────▶ Call server (Cloud Run)
          Authorization: Bearer <Firebase ID token>    checks who, which app, limits
          X-Firebase-AppCheck: <limited-use token>      ◀── 60-second single-use ticket
Phone app ──(2) WSS /v1/call/ws?ticket=<ticket> ───▶ Call server
                                                       ──(3) ElevenLabs speech-to-text
                                                       ──(3) ElevenLabs text-to-speech
                                                       (restricted API key, server only)
```

1. The app asks for a call with its sign-in and app proof (section 5). The server checks the limits (section 6), reserves a slot, and returns a single-use ticket that lasts 60 seconds.
2. The app opens the call socket on **our** server with that ticket.
3. Only the server talks to ElevenLabs, through its speech-to-text and text-to-speech APIs, with a key no app ever sees. These APIs are opened with the key, not with an origin, so the server never sends an `Origin` header and never claims to be the website.

The turn-by-turn rules (what Danny may say, how pauses work) belong to the pipeline design page, not here. This page owns who may call, how often, and for how long.

### The ElevenLabs key (AI choice)

- One key only for the call server, separate from every other key.
- **Scope:** speech-to-text and text-to-speech only. No agents, no voice editing, no workspace settings.
- **Credit quota:** set on the key, so ElevenLabs itself stops spend if our limits ever fail. Salim picks the number.
- **IP allowlisting:** only if Salim's plan offers it and the server gets a fixed outgoing address; not required.
- Kept in Google Secret Manager. Never in Git, an app build, Drive, a log or the board.
- Salim creates the key himself. No AI creates or holds it.
- ElevenLabs' single-use tokens would let a phone send its audio to realtime speech-to-text directly. Version 1 does not do that: keeping the audio on our server is what lets the server enforce call length and turns. Changing it needs this page revised first.

---

## 5. Who is calling, and from which app

Every `POST /v1/call-token` must pass **all three** checks. Each one is verified on the server against the provider's own keys, never trusted from the app.

### 5.1 Who: the person

| | Before accounts ship | After accounts ship |
| :--- | :--- | :--- |
| **Credential** (`Authorization: Bearer …`) | A revocable tester code Salim gives each adult tester (18+): `coqui_t_<8-char id>_<24-char random>` | A Firebase Auth ID token |
| **Server check** | Looks up `SHA-256(TESTER_CODES_SALT ‖ code)` in Firestore: `{ callerId, active, expiresAt }`. Plain codes are never stored. There is no per-code limit override: every live credential, Salim's included, gets 3 calls a day. | Firebase Admin `verifyIdToken(token, checkRevoked = true)`: Google's signature, project, issuer, expiry, and not revoked. |
| **Caller id** | `tester:<id>` | `user:<uid>` |
| **Turning it off** | `active: false` stops one tester at once | Revoke the user's tokens or disable the account |

Tester codes are switched off (`ALLOW_TESTER_CODES=false`) once accounts ship. Missing or bad credentials always get `401`. There are no anonymous calls.

### 5.2 Which app: Firebase App Check (AI choice)

A browser's `Origin` header proves nothing from a phone: any script can write any origin. On phones the proof that the request comes from **our** unmodified app is Firebase App Check:

| Platform | App Check provider |
| :--- | :--- |
| iPhone | App Attest |
| Android | Play Integrity |
| Web (TypeScript build) | reCAPTCHA Enterprise |

- The app sends a **limited-use** App Check token in `X-Firebase-AppCheck`.
- The server calls Firebase Admin `verifyToken(token, { consume: true })` and refuses a token that is invalid, expired, for another project, or `alreadyConsumed`. So a copied token works once at most ([Firebase: verify App Check tokens from a custom backend](https://firebase.google.com/docs/app-check/custom-resource-backend)).
- The token's subject is the Firebase app id. The server keeps an allowlist of exactly three app ids: the iPhone app, the Android app and the web app.
- Firebase marks this replay protection as beta. If it changes, the token is still verified, and section 6's limits still hold.
- Debug tokens exist only in a separate development Firebase project, never in production.
- **Required verdicts** (set in Firebase's App Check settings): on Android, Play Integrity must report the app as recognised by Play **and** the device as meeting device integrity (Firebase does not require the device verdict by default); on iPhone, App Attest (which does not run on simulators, so simulators use the development project); on the web, a reCAPTCHA Enterprise score threshold.
- **What App Check does not promise:** the web check is a risk score, not proof, and no provider makes a determined attacker impossible. App Check raises the cost of abuse; the hard wall is section 6's limits and the key's credit quota.

### 5.3 Where from: the request's origin

The phone apps run inside a web view, so their requests do carry an origin. The server accepts exactly these, and each must match its App Check app id:

| Origin | Must come with the App Check app id of |
| :--- | :--- |
| `https://salimocasio-dev.github.io` (and the production web address once chosen) | the web app |
| `capacitor://localhost` | the iPhone app |
| `https://localhost` | the Android app |

Anything else, or a mismatch, gets `403 origin_not_allowed`. No wildcards. A request with no origin at all is refused too. This list is **our server's** list. It is not Danny's ElevenLabs allowlist, and it is never copied into ElevenLabs.

### 5.4 The call socket

- `WSS /v1/call/ws?ticket=<ticket>`. A browser socket cannot send headers, so the ticket is in the address.
- **The ticket alone does not open a call.** Within 5 seconds of the socket opening, the app's first message must be `{ "type": "auth", "credential": "<same credential as section 5.1>", "appCheck": "<a new limited-use App Check token>" }`. The server checks both exactly as in sections 5.1 and 5.2, and the caller id and app id must equal the ones the ticket was made for. Only then is the ticket consumed and the call started. So someone who copies a ticket from a log cannot use it without also holding that person's credential and a fresh App Check token from our app.
- **The ticket is kept out of logs anyway.** Cloud Run writes every request's full address to its request log, so the deploy adds a Cloud Logging exclusion that drops request-log entries for `/v1/call/ws` from every log sink, and our own code and any proxy in front of it write the path without its query. The deploy check (section 10) opens a socket with a marked test ticket, including a failed upgrade, and confirms the marker appears in no log.
- **Single use, 60 seconds, stored only as a SHA-256 hash.** It is consumed in the same Firestore transaction that checks it. An expired, used, unknown or malformed ticket, or a missing or wrong first message, closes the socket at once, and that attempt never starts a call.

---

## 6. Limits (all enforced on the server, atomically)

| Limit | Value | Compared with Danny's agent |
| :--- | :--- | :--- |
| Calls at once, per person (active or being set up) | **1** | tighter |
| Calls a day, per person | **3**, for every credential with no exceptions (higher numbers only in tests with fakes) | tighter |
| Calls a day, everyone together | **12** | below the agent's 15 |
| Calls at once, everyone together **(AI choice)** | **2** | same as the agent's 2 |
| Call length | `min(420, (minutos + 2) × 60)` seconds, plus 15 seconds for Danny's goodbye, then the server closes the call | same as before |
| Turns per call (from the pipeline draft) | 100 | new |
| Call-token requests, per person **(AI choice)** | 10 a day, counted even when refused | new |

- **Reset:** 00:00 UTC. Refusals return `resetsAt`.
- **Atomic, in two steps** (Firestore transactions):
  1. **Ticket:** one transaction checks the person's and everyone's counts (including slots being set up) and reserves a slot with a 60-second expiry. Two requests at the same moment can never both pass.
  2. **Socket opens** (after the first-message check in section 5.4): the same kind of transaction turns the reservation into a counted call and an active-call lease with its own random lease id. The lease lasts 60 seconds and the server renews it every 20 seconds. If the server dies, the lease runs out and the slot is freed.
  - A ticket that is never used, expires, or fails before the call connects releases its slot, so a failed start never costs the learner a call.
- **A call never outlives its lease.** The server keeps, for each call, the expiry of its last renewal that Firestore confirmed. If renewals fail (for example Firestore is unreachable but the learner and ElevenLabs are still connected), the server stops all ElevenLabs work for that call and closes the socket 5 seconds **before** that confirmed expiry. So when the slot is freed, the old call is already over, and a new call can never run alongside it.
- **Only the matching lease is changed.** Renewing and releasing both check the lease id in the same transaction. A late renewal or release from an old call can never extend or free a newer call's lease. M33 tests this with a fake clock and two server instances, one of which loses Firestore mid-call.
- **Fails closed:** if Firestore cannot be reached, no call starts, and calls already running end by their lease as above.
- **Last line of defence:** the ElevenLabs key's own credit quota (section 4).

---

## 7. What the server decides, not the app

The server, never the app, decides the call's place, job, opening, length and word lists, from a read-only course snapshot bundled at deploy time (`historia/datos/curso.json`, `llamadas.json`, and each call's `words` as in [page 36](36-town-calls.md)).

- The app sends only `language`, `placeId`, `callId` and, optionally, the learner's `wordsOpen` and `wordsHeard`.
- Learner word lists are matched word by word against that call's words. Only the server's own spellings are used, never the app's text. Unknown words, punctuation and control characters are dropped. At most 80 words and 1,200 UTF-8 bytes per list. If `wordsOpen` ends up empty, the call's full list is used.
- These fields are refused with `400 invalid_request`: `agentId`, `place`, `job`, `opening`, `minutes`, `prompt`, `overrides`, `dynamicVariables`, `conversation_config_override`, `custom_llm_extra_body`. Other unknown fields are ignored.

---

## 8. HTTP contract for M33 and M34

**`POST https://<call-api-host>/v1/call-token`.** The address comes from the build setting `COQUI_CALL_TOKEN_URL`, never written into the code.

Headers: `Content-Type: application/json`, `Authorization: Bearer <credential>`, `X-Firebase-AppCheck: <limited-use token>`.

```json
{
  "language": "es",
  "placeId": "casa",
  "callId": "casa_main",
  "wordsOpen": ["hola", "casa", "puerta"],
  "wordsHeard": []
}
```

**`200 OK`** (`Cache-Control: no-store`), the shape of `CallToken` in `@coqui/feature-speaking`:

```json
{
  "signedUrl": "wss://<call-api-host>/v1/call/ws?ticket=<single-use ticket>",
  "conversationToken": null,
  "connectionType": "websocket",
  "expiresAt": "2026-12-17T18:01:00Z",
  "maxDurationSeconds": 420,
  "dailyLimit": 3,
  "remainingToday": 2
}
```

`signedUrl` always points at **our** server, never at `api.elevenlabs.io`. `expiresAt` is an ISO-8601 UTC string on the wire; the app's token client turns it into `CallToken.expiresAtMs` and refuses the token if it cannot be read.

**Errors** (`Cache-Control: no-store`), body `{ "error": { "code", "message", … } }`:

| Status | `code` | When | App shows (`CallStartFailure`) |
| :--- | :--- | :--- | :--- |
| `400` | `invalid_request` | Bad JSON, unknown place or call, a refused field | `failed` |
| `401` | `auth_required` / `auth_invalid` | No credential, or expired, revoked or wrong | `authRequired` |
| `401` | `app_check_failed` | App Check token missing, invalid, used, or for an app not on the list | `failed` |
| `403` | `origin_not_allowed` | Origin not on the list, or not matching the app id | `failed` |
| `403` | `plan_required` | (after subscriptions) no plan with calls | `failed` |
| `429` | `daily_limit_reached` | Person's 3 a day used (`Retry-After`, `resetsAt`, `dailyLimit`, `remainingToday`) | `dailyLimit` |
| `429` | `concurrent_call_active` | Person already has a call open or starting | `failed` |
| `429` | `too_many_requests` | Person's 10 call-token requests a day used | `failed` |
| `503` | `service_busy` | Everyone's 12 a day or 2 at once reached (`Retry-After`, `resetsAt`) | `serviceBusy` |
| `502` / `503` | `upstream_unavailable` | ElevenLabs or Firestore unreachable | `failed` |

### Calm screens

As already ported in `@coqui/feature-speaking` (M31): a per-person limit says Danny's calls are done for today and to come back tomorrow; `service_busy` says Danny is busy and to try later, so nobody is told they used calls they did not use. One calm "Back to Hablar" button, no automatic retry, no upsell, no red banners. Stories, review and the Library stay open.

---

## 9. Threats and answers

| Threat | Answer |
| :--- | :--- |
| Someone reads the app's code | It holds no ElevenLabs key, agent id or prompt. The server decides everything (section 7). |
| Someone forges a website origin from a script | Origin is only one of three checks; App Check fails without our real app on a real device. |
| A tester code leaks | Revoke that one code. Until then it is held to 1 call at once and 3 a day, and still needs App Check. |
| A signed-in user's token is stolen | Firebase tokens expire within an hour and can be revoked; App Check and the limits still apply. |
| An App Check token is copied | It is consumed on first use (section 5.2). |
| A ticket is copied from a log | It is kept out of logs, and it opens nothing without the caller's credential and a fresh App Check token in the first message; used once, 60 seconds (section 5.4). |
| A modified or emulated app | Play Integrity (with the device verdict required) and App Attest make it fail; on the web a low risk score fails. None of these is a guarantee, so the limits still hold (section 5.2). |
| Firestore drops out mid-call | The call ends before its last confirmed lease expires, so no second call can overlap it (section 6). |
| Our limits have a bug | The ElevenLabs key's credit quota stops spend. |
| Two requests race for the last slot | One Firestore transaction decides both. |
| The server dies mid-call | The lease runs out and the slot frees (section 6). |
| Danny's agent is reached directly | Unchanged: its allowlist, origin lock and 15-a-day / 2-at-once limits still stand. |

---

## 10. Before the first real phone call (for Salim)

Nothing here runs without Salim's yes.

1. Salim approves this page (this story).
2. M33 builds the call server with fakes only: no Google Cloud deploy and no ElevenLabs call.
3. Salim sets up, himself: Firebase App Check for the iPhone, Android and web apps (and Play Integrity's app signing certificate), and the restricted ElevenLabs key with its credit quota in Secret Manager.
4. Deploy only with Salim's yes.
5. The first paid test call only with his yes and the amount, as the pipeline draft sets out.
6. Checks after deploy: a request with no App Check token gets `401`, an unlisted origin `403`, a 4th call `429`, a reused ticket closes at once, a ticket with a wrong or missing first message closes at once, a marked test ticket (including a failed upgrade) appears in no log, and Danny's agent settings are unchanged.

**No direct agent path in the new app.** Today the TypeScript web call session can still start a session straight from the call's `agentId` when it has no token source (the old Flutter behaviour, ported as-is). M34 must remove that: when `COQUI_CALL_TOKEN_URL` is not set, the app explicitly uses the unavailable call session, with a test that no ElevenLabs agent session starts.

**Turning it off (under 2 minutes):** ship or serve a build without `COQUI_CALL_TOKEN_URL` (Hablar shows the safe "calls are not available" state from M31), and revoke the ElevenLabs key. Danny's agent needs no change either way.

---

## 11. What this server does not own

| Part | Owns | Does not own |
| :--- | :--- | :--- |
| **Call server (this page, M33)** | Who may call, limits, tickets, the call socket, the ElevenLabs voice key | Story JSON, recordings, sign-up screens, payments |
| **Turn-by-turn pipeline** (separate draft page) | What Danny says, pauses, word rules | Sign-in and limits |
| **Accounts and progress** | Sign-up, sign-in, Firebase Auth users, `ProgressStore` sync | Call limits |
| **Subscriptions** | Purchases and receipts | Only the verified plan is read here |
| **Danny's ElevenLabs agent** | The live Flutter website's calls, until retirement | Anything in the new app |

---

## 12. Decision for Salim

**Approve this security design for M33:** phones never use Danny's ElevenLabs agent, and its settings stay exactly as they are; each call needs a sign-in (tester code now, Firebase Auth later) plus Firebase App Check plus a matching origin, checked again when the call socket opens; limits are 1 at once and 3 a day per person with no exceptions, 12 a day and 2 at once for everyone, and a call ends before its lease can lapse; and ElevenLabs is reached only by the server, with a restricted key that has its own credit quota.

Open, for later and not blocking M33 (which uses fakes): the key's credit quota number, and the Firebase App Check setup on the Google Cloud account.
