# 29. YouTube playlists, transcripts and the kill switch (design and sourcing)

Story #506, Epic #120 (N7. YouTube). Written 2026-12-01. Docs only: no code, no paid API calls, no keys.
This page informs #511 (the `AutoTranscriptProvider` in `feature_video`). It does not decide it. Salim decides, in section 3.

Salim's words (2026-12-01):

- "playlists require permission, permissions isnt needed at this point because its just personal use, but I need to be able to remove playlists with 1 word/line if i dont eventually receive permission or if later permission is revoked for whatever reason."
- "I also want to take some inspo from migaku. def with auto transcripts."

> **Update, Dec 3, 2026 (this block wins over anything below that disagrees):**
>
> - **Salim's override (`#713`, merged in PR `#715`):** "Personal use meant just use the transcripts since I don't need permission for personal use...." and "Yes 1+2": Spanish transcripts bundled with the playlists, and a live caption fetcher for other videos. This replaces this page's rule that a playlist waits for its creator's transcript. Both are built.
> - **Salim's Dec 3 ruling on the public site:** personal-use transcripts are switched **off on public GitHub Pages** until the repo and site are private (`#76`). His own local or test build keeps a switch to turn them on.
> - **The code does not follow the second ruling yet.** On `main`, `kEnablePendingPermissionPlaylists` is `true` and nothing turns off transcripts alone. Asked for in `coqui/requests/799-docs-needs-feature-video-transcripts-off-public-pages.md`.
> - **What a switch cannot do:** the transcript files are in this public repo. Only `#76` takes them out of public view.
> - The registry, the license values and the flags in section 1 are built now.
> - Nothing here clears a playlist for launch. The ledger in section 4 still decides that.

Status of the code on Dec 1 (see the update above): `feature_video` has `VideoModule`, the player and the video screen (`lib/src/`). The playlist registry, the license values and the flags below are **planned, not built yet**.

## 1. Isolation and the 1-line kill switch

**Rule: everything YouTube lives only in `coqui/packages/features/feature_video/`.** That means playlists, comprehension scoring, and every transcript provider. No other package knows YouTube.

How YouTube is switched off:

| Switch | Where | Effect |
|---|---|---|
| Remove `VideoModule` | the app's module list (one line) | The whole YouTube feature is gone. |
| Remove the Library tile | Library | Nothing opens the feature. The Library only opens it through routes: `VideoRoute` today, and the coming `VideosRoute`. |
| `enabled` per playlist | planned `lib/src/playlists/playlist_registry.dart` | One line per playlist. `enabled: false` removes that playlist. Delete the line to remove it for good. |
| `kEnablePendingPermissionPlaylists` | same file, master flag | `false` drops every playlist whose license is `personalUsePendingPermission` in one go. |
| `kEnableAutoTranscripts = false` | same file | The future auto-transcript provider (#511) is off. Creator and user-imported transcripts still work. |

What the master flag keeps when it is `false`:

- playlists with license `ccBy`, and
- videos a user pastes in themselves.

What it drops: every `personalUsePendingPermission` playlist. That is Salim's "1 word/line" if permission never comes or is later revoked.

Planned license values for each playlist entry (names only; the enum is not built yet):

- `ccBy`: open license that allows commercial use with credit (UT Austin COERLL).
- `personalUsePendingPermission`: fine for Salim's personal testing, not cleared for launch.
- `licensed`: written permission on file.

Rule for the registry: a playlist entry with a real playlist ID needs a source (the ledger in section 4). No invented IDs.

## 2. The audio-access boundary

Two separate paths. They must not be mixed.

**(a) Creator or bundled transcripts, behind the playlist kill switch.**
- The transcript comes from the creator (their PDF or file) or an open license, not from YouTube.
- Playback stays in YouTube's own IFrame player. Runtime cost: $0.
- It is removed by the same one-line switch as the playlist.

**(b) On-demand transcription the learner triggers, on the learner's own local audio or video file** (a file they imported, or a future capture of their own recording).
- It never touches YouTube audio.
- This is where an STT provider (section 3) is used.

What Coquí must not do, and why:

| Tempting shortcut | Why not | Source |
|---|---|---|
| Download captions with the YouTube Data API v3 `captions.download` | It needs OAuth with permission to edit the video (scopes `youtube.force-ssl` or `youtubepartner`). For a channel you do not own it returns 403. | Google for Developers, "Captions: download" (YouTube Data API reference); as reported in Salim's Drive doc "Beginner Spanish Channels for Coquí", section 4 (doc says the API page was updated 2026-11-12) |
| Scrape captions (timedtext endpoints, yt-dlp, scrapers) | The YouTube Terms of Service ban access by "any automated means (such as robots, botnets or scrapers)" without written permission. Risk: quota revoked, IP blocked. | YouTube Terms of Service; same Drive doc |
| Strip or capture audio from the IFrame player and send it to an STT API | The IFrame rules: do not separate audio from video, do not cache video offline, no background playback, nothing drawn over the player. | YouTube API Services Developer Policies and IFrame Player rules, as summarized in the same Drive doc |

Other IFrame rules that shape the video screen (same sources): the player is at least 200 by 200 px with nothing over it; no charging for playback; no points or streaks for merely watching a video; YouTube API data may be cached at most 30 days.

Limit of this page: I read these rules through Salim's Drive doc, which cites the Google and YouTube pages. I did not re-read the Google pages themselves. Treat this as the doc's reading of the rules, not legal advice.

## 3. Speech-to-text (STT) provider comparison

All prices are per hour of audio. Every price says its source and "as of 2026-12-01". "From issue, not verified" means I could not check it and it is only what story #506 states.

| Option | Cost per audio hour | Spanish / Puerto Rican accent | Word timestamps | Tradeoffs |
|---|---|---|---|---|
| **ElevenLabs Scribe** (v2/v3) | **$0.20 batch** (Scribe v2/v3); **$0.22 realtime**; keyterm prompting **+$0.05/hr**. Source: elevenlabs.io/pricing/api, as of 2026-12-01. Billed per second, no minimum. | Page says "90+ languages" and does not name Spanish. PR accent: not documented. Issue says punctuation incl. `¿` and accents, and up to 1,000 keyterms: from issue, not verified. | Page lists word-level timestamps for the realtime model; batch not stated on the page. Issue says yes: from issue, not verified. | Paid, audio leaves the phone. Keyterms could help PR vocabulary but cost extra. |
| **Groq `whisper-large-v3-turbo`** | **$0.04 batch**, minimum 10 seconds per request. Source: groq.com/pricing (seen in a search result; the page text itself did not load), as of 2026-12-01. | Whisper large-v3 family is multilingual incl. Spanish. PR accent: no published figure, from issue, not verified. | Whisper returns word timestamps: from issue, not verified. | Cheapest paid option. Whisper can drop or invent words on fast speech. Audio leaves the phone. |
| **Deepgram Nova-3 Multilingual** | **$0.312 batch** ($0.0052/min x 60) and **$0.348 streaming** ($0.0058/min x 60, promo price, was $0.0092/min). Source: deepgram.com/pricing pay-as-you-go, as of 2026-12-01. The issue's $0.26 to $0.46 range differs from the live page. | Multilingual model, handles code-switching (Spanglish) per the issue: from issue, not verified. | Word timestamps: from issue, not verified. | Best for live streaming. Not cheaper than Scribe in batch. Audio leaves the phone. |
| **On-device: `sherpa_onnx` / `whisper_kit`** (quantized Whisper base/small, or SenseVoice) | **$0** marginal API cost. Model download about 75 to 250 MB: from issue, not verified. | Whisper base/small are weaker on Spanish than large models; PR accent accuracy is untested. Needs a test on real PR audio before anyone relies on it. | Whisper-based engines can give word or segment timings; exact support per package: not verified. | Works offline, private, no key. Costs RAM, battery and heat on phones, slower than cloud, bigger app or first-run download. |
| **Creator or user `.srt` / `.vtt`** | **$0** | As good as the source. Human-made files are the most accurate. | Cue-level times (line start and end), not per word. Per-word needs alignment. | Needs the creator to publish a file or the learner to bring one. No AI step. |

### Recommendation

1. **Start with $0:** creator and bundled transcripts (path 2a) plus learner-imported `.srt` / `.vtt`. No provider, no spend, no audio leaves the phone.
2. **$0 auto transcripts:** build the `AutoTranscriptProvider` on-device first (`sherpa_onnx` or `whisper_kit`), behind `kEnableAutoTranscripts`, and test it on real Puerto Rican audio before keeping it.
3. **Paid API only if Salim says yes**, after step 2 is judged too weak. The cheapest to try is Groq ($0.04/hr). The one with a keyterm feature for PR vocabulary is ElevenLabs Scribe ($0.20/hr, $0.25 with keyterms).

The provider sits behind one interface, so switching later is a small change inside `feature_video`.

### Decision for Salim (for #511)

Which backend should #511 build first? Tick one.

- [ ] A. $0 only: user `.srt` / `.vtt` + creator transcripts. No auto transcripts yet.
- [ ] B. A, plus on-device auto transcripts (`sherpa_onnx` / `whisper_kit`). $0.
- [ ] C. B, plus Groq `whisper-large-v3-turbo` as an opt-in cloud option.
- [ ] D. B, plus ElevenLabs Scribe as an opt-in cloud option.
- [ ] E. B, plus Deepgram Nova-3 as an opt-in cloud option.

Spend approval (only needed for C, D or E). Nothing paid is built or called without this line ticked:

- [ ] I approve paid transcription at up to $______ per audio hour (list prices today: Groq $0.04, ElevenLabs $0.20 batch / $0.25 with keyterms, Deepgram $0.312 batch) and a cap of $______ per month.
- [ ] No paid transcription.

## 4. Beginner Spanish playlist permission ledger

Source: Salim's Drive doc "Beginner Spanish Channels for Coquí" (Drive fileId `1X9lvVQCVdvKxJrAZ01xYF4KR_9ZGG4HuDexdEn73oJc`), his Nov 2026 research report. Facts below are the doc's, checked by the doc's author in late Nov 2026. I did not re-verify them. "Not confirmed" is the doc's own wording.

Two separate questions per channel:

- **Personal-use testing (now):** Salim testing his own build. Permission is not needed at this point. These playlists are `personalUsePendingPermission`.
- **Commercial-launch clearance (later):** needs `ccBy` or written permission (`licensed`). **No YouTube channel here is cleared for launch today.** Only the non-YouTube UT Austin set is open.

| Channel | Level | Accent | Transcripts available | License status | Clearance for launch | Contact (published, public) | Playlist IDs from the doc |
|---|---|---|---|---|---|---|---|
| **VideoEle** (@AgustinIruela) | A1 (41 units, starts at "clase cero") and A2 | Spain, plus a Latin American re-voiced track | Free creator PDF per unit on videoele.com | `personalUsePendingPermission`. Site license is CC BY-NC-ND 4.0: non-commercial only, no changes. | Needs written permission for commercial app use and for deriving exercises from the transcripts. | Web form videoele.com/Contacto.html (welcomes collaborations) | None. Doc says 7 playlists are listed at videoele.com/youtube.html but "exact YT list= URLs: Not confirmed". |
| **Spanish Playground** (@SpanishPlayground) | Beginner (no CEFR label) | Mexico (Guanajuato) | Free in some video descriptions; Buena Gente PDFs for sale ($10/season, S1-S2 confirmed) | `personalUsePendingPermission`. All rights reserved, but its About page invites inquiries about using videos in programs. | Needs written permission. | Contact form spanishplayground.net/contact and the About page (spanishplayground.net/about) | Buena Gente S1: `PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U` (S2-S5: not confirmed) |
| **Fabulaudit** (@Fabulaudit) | Zero to A2 story course (Intro + Story 01-48) | Argentina | Free Google Drive PDFs in some descriptions; verbatim match not confirmed | `personalUsePendingPermission`. No reuse license stated. | Needs written permission. | Contact address is in the video descriptions (see the Drive doc) | None. "exact list= URL: Not confirmed". |
| **UT Austin COERLL, Spanish Proficiency Exercises** (not on YouTube) | Beginning | Mixed, includes Puerto Rico (San Juan, task beg07) | Verbatim transcripts built into the site | **`ccBy`** per the COERLL catalog (doc says confirm the exact version on laits.utexas.edu/spe) | **Yes, with credit**, once the version is confirmed. Video is hosted at UT, not YouTube, so it does not go through the IFrame. | Orlando R. Kelm / COERLL, coerll.utexas.edu (no email published) | n/a |
| **Easy Spanish** (@EasySpanish) | A1, A2, "Super Easy Spanish" | Spain, Mexico, Colombia, Argentina | Paid member archive (members.easy-spanish.org, 300+ video transcripts). Videos carry burned-in subtitles. | `personalUsePendingPermission`. Its FAQ allows school and course use; commercial app terms need permission. | Needs written permission. | info@easy-spanish.org, easy-spanish.org/contact | Only a truncated ID, not usable: `PLEVKCUCCZi_8` (Simple Spanish Interviews A2) |
| **Spanish with Kerry** (@spanishwithkerry) | Mixed-level podcast "Learn Spanish a lo Boricua"; the beginner course is paid and off YouTube | **Puerto Rican** | $5/mo Patreon includes transcripts | `personalUsePendingPermission`. No reuse license stated. | Needs written permission. | courses.spanishwithkerry.com/contact and the Patreon page | `PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO` (Learn Spanish a lo Boricua) |
| **Slow Dominican Spanish** (@slowdominicanspanish5549) | Slow learner Spanish, 74+ numbered episodes, no stated CEFR level | Dominican (close to Puerto Rican, per the doc) | Patreon (price not confirmed) | `personalUsePendingPermission`. No reuse license stated. | Needs written permission. | patreon.com/cw/SlowDominicanSpanish | None. "exact list= URL: Not confirmed". |

Other channels the doc evaluated (not starter targets, kept for reference):

| Channel | Why it is not a launch target (doc's reading, short) | Playlist ID the doc gives |
|---|---|---|
| Dreaming Spanish | Terms ban scraping, data mining and derivative works; competing app. | `PLlpPf-YgbU7HDyS2Ic86G7tc1I0Tpr2Ty` (Podcast, Chats in Beginner Spanish) |
| StoryLearning Spanish | Terms ban commercializing and data extraction; competing app; dormant. | none |
| Spanish with Pedro | Paid PDFs; bilingual Q&A drills. | `PLP7xxvt-QP_ypn_PSm30JbdoppVf3B4yZ` (Curso de Espanol lecciones 1-100) |
| Spanish Language Coach, False Beginners | A2 to B1; no open reuse license. | `PL4Xp67lNO14vmmMPlCDEb55xvVniXzNGe` |
| The Language Tutor | English-led. | `PLv63dFTP4Sjq6knRsZQI-bTnRE38cZZoy` |
| Language Transfer, Complete Spanish | English-led audio; the FAQ says no third party may teach on its behalf. | `PLeA5t3dWTWvvwf5fw0Nl7mVk0OUjP1Ln2` |
| GPB Education, Salsa! | All rights reserved, needs a GPB license. | none |
| Spanish with Alma, Spanish After Hours, Andrea la Mexicana, Spanish Boost with Mila, Espanol con Juan, Speak Spanish Faster, Butterfly Spanish | Not fixed-order beginner, paid, no license, or terms forbid reuse (Espanol con Juan forbids commercial and teaching use). | none |

The doc also lists rejected channels (Calico, Habla con Eñe, Spanish Input, Bilingue Blogs, Dialecto Boricua and others). They are not repeated here.

Rules for the registry that follow from this ledger:

- Only IDs found in the Drive doc may be seeded. Truncated IDs in the doc (for example `PLEVKCUCCZi_8`) are not real playlist IDs and must not be seeded.
- Every seeded YouTube playlist starts as `personalUsePendingPermission`.
- Moving a playlist to `licensed` needs the creator's written yes saved with the ledger. Moving the UT Austin set to `ccBy` needs the license version confirmed.
- For Salim's personal use, a playable playlist may bundle Spanish transcripts without waiting for the creator (his override in `#713`). They are off on public GitHub Pages until `#76` (his Dec 3 ruling; see the update at the top). For launch, the old rule stands: no transcript without the creator's file, an open license or written permission.
- Contacts above are public business contact pages or addresses the creators published for inquiries. No outreach has been sent. Sending needs Salim's yes.
