# 31. Town Cast Bible & Gemini 3.8 Flash TTS Voice Design Registry

- **Story:** `#538` (`T6.0` — Town Cast Bible & Gemini 3.8 Flash TTS Voice Design Registry)
- **Parent Epic:** `#518` (`T6` — Cast Voices, L4D2 Dialogue, PR Spanish Pack & French/Arabic Proof Packs)
- **Reconciled Against:** [`docs/proyecto/28-town-epics.md`](28-town-epics.md), [`docs/proyecto/30-a2-pr-lexicon.md`](30-a2-pr-lexicon.md), [`docs/proyecto/02-all-40-scenes.md`](02-all-40-scenes.md), [`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md), and `#531` ([`coqui/tool/town_baker/`](../../coqui/tool/town_baker/))
- **Page Numbering Note:** Page 29 is `#506` ([`29-youtube-playlists-transcripts.md`](29-youtube-playlists-transcripts.md)) and page 30 is [`30-a2-pr-lexicon.md`](30-a2-pr-lexicon.md), so this Cast Bible & Voice Design Registry lives at page 31.

> **Salim's Words (`#538`):**
> "every character needs their own voice... I think I want google for everything, no problem to re-record lines. The acting and custom voices are worth it."
>
> "as we're rerecording audio and rewriting scripts, I want to make sure its written such that if I want to make Latina American as an add on, its a simple swap of a couple hundren lines or something instead of massive rebuilds."

> [!CAUTION]
> **Guardrails & Non-Negotiable Gates (Active)**
> - **Wave 1 auditions completed (Dec 2, 2026); batch TTS & Meshy held at $0 until sign-off:** Wave 1 Voice Design auditions (`51` initial takes + `3` Nadia Arabic re-roll takes + `3` Mamá A1 speed-test clips) completed on Dec 2, 2026 (`Nadia voice_8sux89qs7ga5` and **A1 Gentle Slow** pacing locked); remaining 16 Wave 1 take picks are pending final confirmation, and zero batch TTS runs or Meshy credit calls have been executed. `historia/cuentos/` is completely untouched.
> - **Salim approval required before batch recording:** No Wave 2 Voice Design creation (`POST /v1beta/voices`) or any Batch TTS run may execute until Salim signs off in [Section 7](#7-salim-approval-gate-required-before-any-paid-voice-design-or-batch-tts-run).
> - **Danny live-call separation:** Legacy A1 live calls (`Hablar` / Danny via ElevenLabs in `coqui_platform/lib/src/call/**`, CODEOWNERS-protected) remain completely untouched and separate from this registry.
> - **Override note (Dec 1 & Dec 2, 2026 A1-First Spend Wave Order + Mixed-Accent A2+ Ear Training):** Salim's Dec 1, 2026 decision supersedes the earlier Nov 13, 2026 Azure voice note; all pre-recorded Town cast voices use custom-designed Google **`gemini-3.8-flash-tts`** voices. Per Salim's Dec 2, 2026 A1-first override (`"there are no learners. its just me. A1 comes firrst."`, see [`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md)), **Wave 1 = A1 Kid + Mamá `es-PR` (all 13 A1 Spanish voices anchored in `es-PR`) + `T6.4a` FR + `T6.4b` AR**, and **Wave 2 = A2+ Expansion (`S1`–`S10`, keeping 4 core `es-PR` anchors `duena`, `vecino`, `boss`, `spouse_f` + 9 mixed Latin American ear-training accents)**.

---

## 1. Standing Cast, Language, Dialect-Swap & Acting Rules

1. **Unique voice per character (zero duplicates in any area — and zero duplicates across the entire Town):**
   - Every named character across the cast (26 Spanish + 2 French + 2 Arabic = 30 total characters) receives its own distinct stored Gemini 3.8 Flash TTS `voice_id` (`store=True`) per active dialect.
   - Co-located characters in the same venue are deliberately contrasted by age, gender, pitch register, vocal timbre, and cadence so learners never confuse two speakers in the same room.
2. **Dialect-Neutral Architecture (`es-PR` A1 Anchor + Mixed-Accent A2+ Ear Training + 1-Line `es-419` / Pure `es-PR` Swap):**
   - **Dialect-neutral Character IDs:** Every Town character uses a dialect-neutral `character_id` (e.g., `mama`, `colmado_clerk`, `vecino`, `doctor`) — never embedding `es_pr_` or a region tag inside character IDs, room layouts, or `dialogue_rules.json`.
   - **Dialect-keyed Voice Slot IDs:** Stored Gemini Voice Design slots follow `<character_id>__<dialect>` (e.g., `colmado_clerk__es-PR` default vs. `colmado_clerk__es-419` add-on, and `tienda_clerk__es-CO` default A2+ ear-training vs. `tienda_clerk__es-PR` or `tienda_clerk__es-419` override).
   - **Composable 2-Part Voice Design Prompt:** Every Spanish character's Voice Design prompt is strictly split into two parts:
     1. **`core_voice_prompt` (dialect-neutral):** Permanent age, gender, warmth, personality, vocal timbre, pitch register, pacing, and learner clarity — zero mention of Puerto Rico, Mexico, Colombia, Argentina, or any regional accent.
     2. **`dialect_modifier` (swappable 1-line regional profile):** Appended at Voice Design creation time (`prompted.input = core_voice_prompt + " " + dialect_modifier[key]`), selecting between the character's default Town accent (`es-PR` for all 13 A1 voices + 4 core Wave 2 `es-PR` anchors; assigned LatAm accent for the 9 Wave 2 A2+ ear-training characters), a pure **`es-PR`** override, or the **`es-419` (add-on)** General Latin American profile — keeping `es-419` or pure `es-PR` overrides a 1-line swap.
   - **Audio Path & Thin Script Overlay Convention:**
     - Audio clips live under `audio/<dialect>/<clipId>.mp3` (e.g., `audio/es-PR/colmado_hola_01.mp3` vs. `audio/es-419/colmado_hola_01.mp3`), sharing identical `clipId`s, room layouts, L4D2 dialogue rules, and Cast Bible entries.
     - Over 85% of Spanish lines are already shared across dialects; adding General Latin American Spanish (`es-419`) — or swapping the 9 Wave 2 mixed-accent voices to pure `es-PR` — requires only a thin regional script overlay (~150–300 regionalized lines swapping PR-specific vocabulary such as `guagua`, `china`, `guineo`, `zafacón`, `mahones`, `chancletas`, `espejuelos`, `traje`, `bregar`, `corillo`, `pana`, plus the 45 `PR Confirm = Yes` items in `overlays/es-419/dialogue_overrides.json` and `overlays/es-419/items_overrides.json`) plus an automated batch TTS pass using the swapped 1-line `dialect_modifier` stored voices — **zero Cast Bible rewrite and zero code or room rebuilds**.
3. **Consistent `es-PR` A1 Anchor + Mixed-Accent A2+ Ear-Training Policy:**
   - **Wave 1 A1 (`es-PR` phonetic anchor):** All **13 Wave 1 A1 Spanish characters** (`mama`, `papa`, `abuela`, `abuelo`, `hermana`, `colmado_clerk`, `fonda_cook`, `fonda_mesera`, `guagua_driver`, `doctor`, `police_civic`, `vendor_plaza`, `coqui_mascota`) remain strictly anchored in Puerto Rican Spanish (`es-PR`) so beginners build a steady phonetic anchor at A1 (while retaining natural PR variety across `metro_everyday`, `island_elder`, `youth_lively`, and `professional_clear`).
   - **Wave 2 A2+ (`4` core `es-PR` anchors + `9` mixed LatAm ear-training accents):** Across the **13 Wave 2 A2+ Spanish characters**, **4 core anchors** (`duena`, `vecino`, `boss`, `spouse_f`) stay in `es-PR` and **9 characters** take distinct natural Latin American accents so A2+/B1+ learners train their ears on diverse Spanish voices:
     - `vecina` (Valeria, #11): Dominican (`es-DO`, fallback `es-US`)
     - `tienda_clerk` (Camila, #12): Colombian — Bogotá (`es-CO`)
     - `mechanic` (Tito, #14): Mexican — Central/CDMX (`es-MX`)
     - `bank_clerk` (Lic. Beatriz, #15): Peruvian — Lima (`es-PE`)
     - `friend_m` (Mateo, #16): Venezuelan — Caracas (`es-VE`, fallback `es-419`)
     - `friend_f` (Gabriela, #17): Argentine — Rioplatense (`es-AR`; natural *sheísmo* on `ll`/`y` in audio while strictly keeping `ustedes` plural)
     - `pharmacist` (Marcos, #19): Cuban — Havana (`es-CU`, fallback `es-US`)
     - `coworker` (Daniela, #21): Mexican — Guadalajara/Northern-Neutral (`es-MX`)
     - `spouse_m` (Andrés, #23): Colombian — Medellín/Paisa (`es-CO`)
   - **Universal Spanish Grammar & Lexicon Rules:** Always use **`ustedes`** for plural "you" (never *vosotros* in `es-PR`, any Wave 2 LatAm accent, or `es-419`). Anchor A2 active speaking on ***pretérito indefinido*** + ***imperfecto*** (*pretérito perfecto compuesto* stays receptive-only until B1). Townspeople use everyday PR lexical defaults in `es-PR` while `items.json` accepts both spoken variants (`espejuelos`/`gafas`, `traje`/`vestido`, plus all 45 `PR Confirm = Yes` pairs in [Section 4](#4-pre-recording-pr-speaker-confirmation-gate-all-45-pr-confirm--yes-items-from-page-30)).
4. **Strict Negative Constraints (Mandatory for Every Voice Prompt & Script):**
   - **Zero pet names:** Never use `mi amor`, `nene`, `nena`, or `cariño` — not even for Mamá, Abuela, Abuelo, or Future Spouse.
   - **Zero dating framing:** Per Salim's no-dating rule (`#498 salir con alguien` excluded; `#453 el novio / la novia` scoped strictly to fiancé(e)/groom & bride), the `S10`→`B2` marriage arc progresses strictly as family/community introduction → getting to know each other → engagement (`prometido`/`prometida`) → marriage (`la boda`).
   - **Zero religious vocabulary:** PCIC Tema 19 excluded per [`docs/proyecto/30-a2-pr-lexicon.md`](30-a2-pr-lexicon.md).
   - **Natural full short phrases for `1–5` counts:** Never stitch separate number + noun audio clips together (e.g., record `un pan`, `dos panes`, `una manzana`, `tres manzanas`, `un vaso de agua` as whole natural utterances).
   - **No LLM / no translation / no self-report:** Town gameplay contains zero LLM calls, zero on-screen translations, and zero honor-system self-report buttons.

---

## 2. Gemini 3.8 Flash TTS & Voice Design Technical Spec (`/v1beta/voices`) + Dialect Modifiers + Meshy Reference

### 2.1 Model, Endpoint & Composable Prompt Spec

- **Model:** `gemini-3.8-flash-tts`
- **API Version:** `v1beta`
- **Voice Design Creation:** `POST /v1beta/voices` with `store=True`, returning a persistent `voice_id` (`voice_...`) and a `sample_audio` audition preview.
  - `voice.model`: `"gemini-3.8-flash-tts"`
  - `voice.type`: `"prompted"`
  - `voice.display_name`: `"<character_id>__<dialect>"` (e.g., `"colmado_clerk__es-PR"`, `"colmado_clerk__es-419"`)
  - `voice.gender`: `"male"` | `"female"`
  - `voice.language_code`: target BCP-47 tag (see `language_code` policy below)
  - `voice.prompted.input`: `f"{core_voice_prompt} {dialect_modifier[dialect]}"`

#### Example 1: Creating a Stored Dialect-Keyed Voice (`POST /v1beta/voices`)

```python
import requests

def create_town_voice(api_key: str, character_id: str, dialect: str,
                      gender: str, language_code: str,
                      core_voice_prompt: str, dialect_modifier: str) -> dict:
    url = "https://generativelanguage.googleapis.com/v1beta/voices"
    headers = {"x-goog-api-key": api_key}
    payload = {
        "store": True,
        "voice": {
            "model": "gemini-3.8-flash-tts",
            "type": "prompted",
            "display_name": f"{character_id}__{dialect}",
            "gender": gender,
            "language_code": language_code,
            "prompted": {
                "input": f"{core_voice_prompt.strip()} {dialect_modifier.strip()}"
            },
        },
    }
    resp = requests.post(url, headers=headers, json=payload, timeout=30)
    resp.raise_for_status()
    return resp.json()  # {"voice_id": "voice_...", "sample_audio": "..."}
```

#### Example 2: Generating a Clip (`speechMetadata.style` Strictly Separate from Verbatim `text`)

```python
import requests

# Verified live endpoint:
# POST https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-tts:generateContent
# Output path convention: audio/<dialect>/<clipId>.mp3
def generate_town_clip(api_key: str, voice_name: str, text: str, style: str) -> dict:
    url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-tts:generateContent"
    headers = {"x-goog-api-key": api_key}
    payload = {
        "contents": [
            {
                "role": "user",
                "parts": [
                    {
                        "text": text,
                        "speechMetadata": {
                            "style": style,
                        },
                    }
                ],
            }
        ],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {
                "voiceConfig": {
                    "prebuiltVoiceConfig": {
                        "voiceName": voice_name,  # e.g., "voice_..."
                    }
                }
            },
        },
    }
    resp = requests.post(url, headers=headers, json=payload, timeout=30)
    resp.raise_for_status()
    return resp.json()
```

> **Pacing Control Note (`gemini-3.8-flash-tts`):** `gemini-3.8-flash-tts` controls pacing natively via `speechMetadata.style` + inline `<short pause>` tags inside `parts[].text` — **not** via a legacy numeric `speaking_rate` field.

#### A1 Gentle Slow Pacing Standard (Locked Dec 2, 2026)

- **Locked preset for all Wave 1 A1 clips:** **A1 Gentle Slow** (verified on Mamá `voice_thlgpp3y3u7y` during Dec 2, 2026 auditions: **`9.2s`** vs. `7.2s` conversational and `12.2s` very-slow on the same test sentence).
- **Standard A1 `speechMetadata.style` baseline:**
  `"Warm, patient delivery speaking slowly and clearly for an A1 beginner learning Spanish, steady unhurried cadence with crisp consonants and natural pauses."`
  *(Adapted per character's personality and scene context while preserving this slow, unhurried A1 cadence.)*

### 2.2 `language_code` Policy

| Dialect / Pack | Primary `language_code` | Fallback if `/v1beta/voices` Restricts Region Subtag | Accent Lock Strategy |
| --- | --- | --- | --- |
| `es-PR` (Wave 1 A1 Anchor + 4 Wave 2 PR Anchors) | `"es-PR"` | `"es-US"` or `"es-419"` | Puerto Rican everyday accent locked via `dialect_modifier["es-PR"]` |
| Wave 2 Mixed LatAm Ear-Training Accents (9 A2+ voices) | `"es-DO"`, `"es-CO"`, `"es-MX"`, `"es-PE"`, `"es-VE"`, `"es-AR"`, `"es-CU"` | `"es-US"` (`es-DO`, `es-CU`) or `"es-419"` (`es-VE`) | Regional LatAm ear-training accent locked via each character's `dialect_modifier` (Section 2.3b); `es-PR` / `es-419` overrides remain 1-line swaps |
| `es-419` (General LatAm Add-On) | `"es-419"` | `"es-US"` or `"es-MX"` | Neutral pan-Latin-American seseo locked via `dialect_modifier["es-419"]` |
| `fr-FR` (`T6.4a` French Proof Pack) | `"fr-FR"` | — | Standard Metropolitan French locked via `dialect_modifier["fr-FR"]` |
| `ar-XA` / `ar-EG` (`T6.4b` Arabic Proof Pack) | `"ar-XA"` (`baqqal`), `"ar-EG"` (`jara`) | `"ar-EG"` or `"ar-LB"` | Clear educated Arabic (`jara` #30 upgraded from `"ar-XA"` to `"ar-EG"` after `"ar-XA"` drifted into English during Wave 1 auditions; `"ar-EG"` anchored cleanly to Arabic) |

### 2.3 Swappable Dialect Modifier Table (4 Core `es-PR` / `es-419` Pairs + 9 Wave 2 A2+ Ear-Training Modifiers)

Every Spanish character references one named modifier below (and prints its default + 1-line `es-PR` / `es-419` swap modifiers on its card for copy-paste clarity):

#### 2.3a Core `es-PR` / `es-419` Register Pairs (All 13 Wave 1 A1 Voices + 4 Core Wave 2 `es-PR` Anchors + Pure `es-PR`/`es-419` Overrides)

| Modifier Key | `es-PR` (Default — Puerto Rican Spanish) | `es-419` (Add-On — General Latin American Spanish) |
| --- | --- | --- |
| `metro_everyday` | Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners. | Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners. |
| `island_elder` | Warm, unhurried Puerto Rican island-interior / southern (Caguas–Ponce) Spanish accent with melodic phrasing and clear, learner-friendly articulation. | Warm, unhurried neutral Latin American Spanish accent with gentle storytelling rhythm, clean seseo, and clear, learner-friendly articulation. |
| `professional_clear` | Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic. | Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic. |
| `youth_lively` | Expressive, contemporary metro Puerto Rican young-adult Spanish accent with lively rhythm while keeping words cleanly separated and intelligible for learners. | Expressive, contemporary neutral Latin American young-adult Spanish accent with lively rhythm, clean seseo, and cleanly separated words intelligible for learners. |

#### 2.3b Wave 2 A2+ Mixed-Accent Ear-Training Modifiers (9 Voices — Composable 1-Line Swaps)

| Modifier Key | Character | Accent & `language_code` (Fallback) | Default Wave 2 Ear-Training `dialect_modifier` | 1-Line `es-PR` / `es-419` Override Key |
| --- | --- | --- | --- | --- |
| `caribbean_do` | `vecina` (Valeria, #11) | Dominican (`es-DO`, fallback `es-US`) | Natural everyday Santo Domingo / Cibao Dominican Spanish accent, warm lively Caribbean rhythm with clear learner-friendly articulation. | `metro_everyday` |
| `colombian_bogota` | `tienda_clerk` (Camila, #12) | Colombian — Bogotá (`es-CO`) | Crisp, polished Bogotá Colombian Spanish accent with clean seseo, clear syllable-final /s/, and crystal-clear enunciation on sizes, colors, and prices. | `professional_clear` |
| `mexican_everyday` | `mechanic` (Tito, #14) | Mexican — Central/CDMX (`es-MX`) | Natural everyday Central Mexican Spanish accent, warm grounded cadence with crisp syllable-final /s/ and clear learner-friendly word boundaries. | `metro_everyday` |
| `peruvian_clear` | `bank_clerk` (Lic. Beatriz, #15) | Peruvian — Lima (`es-PE`) | Courteous, crystal-clear Lima Peruvian formal Spanish accent with clean seseo and textbook-clear enunciation on numbers, dates, and official terms. | `professional_clear` |
| `venezuelan_youth` | `friend_m` (Mateo, #16) | Venezuelan — Caracas (`es-VE`, fallback `es-419`) | Expressive, warm contemporary Caracas Venezuelan young-adult Spanish accent with buoyant rhythm and cleanly separated words intelligible for learners. | `youth_lively` |
| `argentine_rioplatense` | `friend_f` (Gabriela, #17) | Argentine — Rioplatense (`es-AR`) | Expressive, lively Buenos Aires Rioplatense Spanish accent with natural sheísmo (ll/y) and musical intonation while keeping ustedes plural and cleanly separated words for A2/B1 ear training. | `youth_lively` |
| `cuban_clear` | `pharmacist` (Marcos, #19) | Cuban — Havana (`es-CU`, fallback `es-US`) | Calm, clear educated Havana Cuban Caribbean Spanish accent with warm steady pacing and crisp dosage and timing articulation. | `professional_clear` |
| `mexican_workplace` | `coworker` (Daniela, #21) | Mexican — Guadalajara/Northern-Neutral (`es-MX`) | Upbeat, collaborative everyday Mexican Spanish workplace accent with clean seseo, crisp consonants, and collegial clarity. | `metro_everyday` |
| `colombian_paisa` | `spouse_m` (Andrés, #23) | Colombian — Medellín/Paisa (`es-CO`) | Warm, sincere Medellín Paisa Colombian Spanish accent with gentle unhurried cadence, clean seseo, and clear heartfelt articulation. | `metro_everyday` |

### 2.4 Allowed Inline Vocal Event Tags (Inside `text`)

- **Standard allowed set:** `<laugh>`, `<sigh>`, `<short pause>`.
- **Rare situational tags:** `<cough>` (strictly for `S8` Clinic/Pharmacy symptom lines when clinically needed) and `<gasp>` (rare surprise).
- **Forbidden inside `text`:** Never place prose stage directions such as `(sighs)`, `[laughs]`, or `*chuckles*` inside `parts[].text` — all acting, emotion, and tempo guidance belongs strictly in `speechMetadata.style`.

### 2.5 Meshy Sprite Layer & Palette Reference (Verified Against `coqui/tool/town_baker/`)

Verified directly against [`coqui/tool/town_baker/palette.dart`](../../coqui/tool/town_baker/palette.dart), [`coqui/tool/town_baker/skeleton.dart`](../../coqui/tool/town_baker/skeleton.dart), [`coqui/tool/town_baker/missing_assets.dart`](../../coqui/tool/town_baker/missing_assets.dart), and [`coqui/tool/town_baker/sample_fixtures.dart`](../../coqui/tool/town_baker/sample_fixtures.dart):

- **10 baseline rigged bodies (`bodies_rigged`):**
  `body_apron`, `body_cardigan`, `body_casual_skirt`, `body_casual_tee`, `body_child`, `body_coat_medical`, `body_formal_dress`, `body_formal_suit`, `body_hoodie`, `body_work_shirt`.
- **10 baseline hollow hairstyles (`hair_hollow`, plus `none`):**
  `hair_bob`, `hair_braids`, `hair_bun`, `hair_curly_afro`, `hair_fade`, `hair_long_straight`, `hair_ponytail`, `hair_short_messy`, `hair_side_part`, `hair_wavy_mid`.
- **14 baseline accessories/gear (`gear_accessories`):**
  `acc_backpack`, `acc_beanie`, `acc_beard_short`, `acc_bouquet`, `acc_briefcase`, `acc_cap`, `acc_glasses_rect` (`glasses_lens` semi-transparent), `acc_glasses_round` (`glasses_lens` semi-transparent), `acc_helmet_moto` (`helmet_visor` semi-transparent), `acc_mustache`, `acc_sunglasses`, `acc_sunhat`, `acc_tote_bag`, `acc_umbrella`.
- **5 baseline animals (`animals`, verified from `7 Town Assets (Meshy)/` & `missing_assets.dart`):**
  `ani_coqui`, `ani_dog`, `ani_cat`, `ani_bird_pigeon`, `ani_bird_tropical`.
- **6 baseline vehicles (`vehicles`, verified from `7 Town Assets (Meshy)/` & `missing_assets.dart`):**
  `veh_bicycle`, `veh_bus`, `veh_car_sedan`, `veh_delivery_van`, `veh_food_cart`, `veh_moto_red`.
- **Verified `coqui/tool/town_baker/palette.dart` ramps:**
  - `skinToneId`: `skin_light`, `skin_warm`, `skin_tan`, `skin_brown`, `skin_deep`
  - `hairColorId`: `hair_espresso`, `hair_black`, `hair_chestnut`, `hair_auburn`, `hair_blonde` *(Note: `hair_silver` is flagged as an optional future elder hair ramp for `T4.1`/`T4.2`; until added, `abuela` and `abuelo` use `hair_blonde` fallback.)*
  - `primaryColorId`: `shirt_teal`, `shirt_coral`, `shirt_gold`, `shirt_indigo`, `shirt_sage`
  - `accentColorId`: `accent_navy`, `accent_charcoal`, `accent_khaki`, `accent_plum`, `accent_olive`
- **Supported `TownPoseId`s (`skeleton.dart`):**
  `idle`, `walk`, `run`, `hungry`, `tired`, `unwell`, `slump`, `seated`, `mama_kneeling`.
- **Wave-1 missing kid/toddler bodies (`missing_assets.dart`, 0 Meshy credits spent until Salim approves):**
  `body_kid_overalls`, `body_kid_dress`, `body_kid_pajamas`, and optional `body_toddler_romper`.

---

## 3. Master Spanish Town Cast Bible & Composable Voice Design Registry (26 Unique Voices, A1–B2)

### 3.1 Master Summary Table (26 Dialect-Neutral Spanish Characters)

| # | `character_id` | Name & Role | Level | Wave & Availability | Situations | Primary Areas / Venues | Gender | Accent & `language_code` | Modifier Key | Meshy Body + Hair + Gear |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `mama` | **Mamá (Elena)** — Mother | `A1` (`A1`–`B2`) | **Wave 1 (A1-First Active)** | `A1`, `S2`, `S7`, `S10` | Family Home (`A1`), `S10`, Plaza visits | Female | Puerto Rican (`es-PR`) | `metro_everyday` | `body_casual_skirt` + `hair_wavy_mid` + `["acc_tote_bag"]` (outdoor) / `[]` (home) |
| 2 | `papa` | **Papá (Carlos)** — Father | `A1` (`A1`–`B2`) | **Wave 1 (A1-First Active)** | `A1`, `S5`, `S10` | Family Home (`A1`), `S5` Driving tips, `S10` | Male | Puerto Rican (`es-PR`) | `metro_everyday` | `body_work_shirt` + `hair_side_part` + `["acc_mustache"]` |
| 3 | `abuela` | **Abuela (Doña Rosa)** — Grandmother | `A1` (`A1`–`B2`) | **Wave 1 (A1-First Active)** | `A1`, `S3`, `S10` | Family Home (`A1` `La casa`), `S3` cooking tips, `S10` | Female | Puerto Rican (`es-PR`) | `island_elder` | `body_cardigan` + `hair_bun` + `["acc_glasses_round"]` |
| 4 | `abuelo` | **Abuelo (Don Héctor)** — Grandfather | `A1` (`A1`–`B2`) | **Wave 1 (A1-First Active)** | `A1`, `S2`, `S7`, `S10` | Family Home (`A1`), `S2` Weather, `S7` La plaza, `S10` | Male | Puerto Rican (`es-PR`) | `island_elder` | `body_cardigan` + `hair_short_messy` + `["acc_sunhat", "acc_mustache"]` |
| 5 | `hermana` | **Hermana (Sofía)** — Sister | `A1` (`A1`–`B1`) | **Wave 1 (A1-First Active)** | `A1`, `S7`, `S10` | Family Home (`El patio`), `El parque`, `La playa`, `S7`, `S10` | Female | Puerto Rican (`es-PR`) | `youth_lively` | `body_child` (Wave-1: `body_kid_dress`) / A2+ `body_hoodie` + `hair_ponytail` + `["acc_backpack"]` |
| 6 | `duena` | **Doña Carmen** — Landlord (`La dueña`) | `A2` (`A2`–`B2`) | **Wave 2 (A2 Expansion — leads Wave 2a)** | `S1`, `S6`, `B2` | Player Apartment (`S1`), `S6` Bills/Rent, `B2` Housing | Female | Puerto Rican (`es-PR`, core anchor) | `professional_clear` | `body_cardigan` + `hair_bob` + `["acc_glasses_rect"]` |
| 7 | `colmado_clerk` | **Don Luis** — El Colmado Clerk / Owner | `A1`–`B2` | **Wave 1 (A1-First Active)** | `A1`, `S2`, `S3` | El colmado (`A1-4`, `S3`), `S2` Weather banter | Male | Puerto Rican (`es-PR`) | `metro_everyday` | `body_apron` + `hair_fade` + `["acc_mustache"]` |
| 8 | `fonda_cook` | **Cheo** — La Fonda Cook / Chef | `A1`–`B2` | **Wave 1 (A1-First Active)** | `A1`, `S3` | La fonda (`A1-8`, `S3`), `A1-6` `El quiosco` (`cocinero`) | Male | Puerto Rican (`es-PR`) | `metro_everyday` | `body_apron` + `hair_curly_afro` + `["acc_beard_short"]` |
| 9 | `fonda_mesera` | **Marisol** — La Fonda Server (`Mesera`) | `A1`–`B1` | **Wave 1 (A1-First Active)** | `A1`, `S3` | La fonda dining room (`A1-8` Kid+Mamá meal, `S3`) | Female | Puerto Rican (`es-PR`) | `metro_everyday` | `body_apron` + `hair_ponytail` + `[]` |
| 10 | `vecino` | **Javier** — Next-Door Neighbor (`Vecino`) | `A2`–`B2` | **Wave 2 (A2 Expansion — leads Wave 2a)** | `S1`, `S2`, `S7` | Apartment Hallway (`S1`), `S2` Weather, `S7` La plaza | Male | Puerto Rican (`es-PR`, core anchor) | `metro_everyday` | `body_casual_tee` + `hair_short_messy` + `["acc_cap"]` |
| 11 | `vecina` | **Valeria** — Neighbor (`Vecina`) | `A2`–`B2` | **Wave 2 (A2 Expansion — leads Wave 2a)** | `S1`, `S2`, `S7` | Apartment Balcony (`S1`), `S2` Weather, `S7` La plaza | Female | Dominican (`es-DO`, fallback `es-US`) | `caribbean_do` | `body_casual_skirt` + `hair_braids` + `["acc_sunglasses"]` |
| 12 | `tienda_clerk` | **Camila** — Clothing & General Shop Clerk | `A2`–`B1` | **Wave 2 (A2 Expansion)** | `S4` | Clothing & General Shop (`S4`) | Female | Colombian — Bogotá (`es-CO`) | `colombian_bogota` | `body_casual_skirt` + `hair_long_straight` + `["acc_tote_bag"]` |
| 13 | `guagua_driver` | **Raúl** — Bus Driver (`Chofer de guagua`) | `A1`–`B2` | **Wave 1 (A1-First Active)** | `A1`, `S5` | Bus Stop (`A1-5` `La parada`) & Town Streets (`S5`) | Male | Puerto Rican (`es-PR`) | `metro_everyday` | `body_work_shirt` + `hair_fade` + `["acc_cap", "acc_sunglasses"]` |
| 14 | `mechanic` | **Tito** — Mechanic & Gas Station Attendant | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S5` | Gas Station / Garage (`S5`) | Male | Mexican — Central/CDMX (`es-MX`) | `mexican_everyday` | `body_hoodie` + `hair_short_messy` + `["acc_beanie", "acc_beard_short"]` (scooter: `acc_helmet_moto`) |
| 15 | `bank_clerk` | **Lic. Beatriz** — Bank & Town Services Teller | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S6` | Bank / Post Office / Town Services (`S6`) | Female | Peruvian — Lima (`es-PE`) | `peruvian_clear` | `body_formal_dress` + `hair_bun` + `["acc_glasses_rect", "acc_briefcase"]` |
| 16 | `friend_m` | **Mateo** — Close Friend (`Pana`) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S7`, `B1` | La plaza / Beach / Park (`S7`, `B1`) | Male | Venezuelan — Caracas (`es-VE`, fallback `es-419`) | `venezuelan_youth` | `body_hoodie` + `hair_curly_afro` + `["acc_backpack"]` |
| 17 | `friend_f` | **Gabriela** — Close Friend (`Pana`) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S2`, `S7`, `B1` | La plaza / Beach / Cafe (`S7`, `B1`) | Female | Argentine — Rioplatense (`es-AR`) | `argentine_rioplatense` | `body_casual_tee` + `hair_bob` + `["acc_tote_bag"]` (rainy `S2`: `acc_umbrella`) |
| 18 | `doctor` | **Dra. Morales** — Clinic Doctor (`Médica`) | `A1`–`B2` | **Wave 1 (A1-First Active)** | `A1`, `S8` | `A1-6` `El quiosco` (`doctor`), Town Clinic (`S8`) | Female | Puerto Rican (`es-PR`) | `professional_clear` | `body_coat_medical` + `hair_side_part` + `["acc_glasses_round"]` |
| 19 | `pharmacist` | **Marcos** — Pharmacist (`Farmacéutico`) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S8` | Town Pharmacy (`S8`) | Male | Cuban — Havana (`es-CU`, fallback `es-US`) | `cuban_clear` | `body_coat_medical` + `hair_side_part` + `["acc_glasses_rect"]` |
| 20 | `boss` | **Sr. Navarro** — Boss / Office Manager (`Jefe`) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S9`, `B1`, `B2` | Workplace / Office (`S9`, `B1`, `B2`) | Male | Puerto Rican (`es-PR`, core anchor) | `professional_clear` | `body_formal_suit` + `hair_side_part` + `["acc_briefcase", "acc_glasses_rect"]` |
| 21 | `coworker` | **Daniela** — Coworker (`Compañera de trabajo`) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S9`, `B1` | Workplace / Office (`S9`, `B1`) | Female | Mexican — Guadalajara/Northern-Neutral (`es-MX`) | `mexican_workplace` | `body_work_shirt` + `hair_ponytail` + `["acc_tote_bag"]` |
| 22 | `spouse_f` | **Lucía** — Future Spouse Option A (Fiancée / Wife) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S10`, `B2` | Family & Community Gatherings (`S10`), Wedding (`B2`) | Female | Puerto Rican (`es-PR`, core anchor) | `metro_everyday` | Everyday: `body_casual_skirt` + `hair_long_straight` + `[]`; `B2` Wedding: `body_formal_dress` + `["acc_bouquet"]` |
| 23 | `spouse_m` | **Andrés** — Future Spouse Option B (Fiancé / Husband) | `A2`–`B2` | **Wave 2 (A2 Expansion)** | `S10`, `B2` | Family & Community Gatherings (`S10`), Wedding (`B2`) | Male | Colombian — Medellín/Paisa (`es-CO`) | `colombian_paisa` | Everyday: `body_work_shirt` + `hair_wavy_mid` + `[]`; `B2` Wedding: `body_formal_suit` + `["acc_bouquet"]` |
| 24 | `police_civic` | **Oficial Vega** — Town Officer (`Policía`) | `A1`–`B1` | **Wave 1 (A1-First Active)** | `A1`, `S5`, `S6`, `S8` | Town Streets (`A1-5`, `S5`), Civic Square (`A1-6`, `S6`), Clinic Handoff (`S8`) | Male | Puerto Rican (`es-PR`) | `professional_clear` | `body_work_shirt` + `hair_fade` + `["acc_cap"]` |
| 25 | `vendor_plaza` | **Don Pedro** — Plaza & Beach Street-Cart Vendor | `A1`–`B2` | **Wave 1 (A1-First Active)** | `A1`, `S2`, `S3`, `S7` | La plaza / Beachfront (`A1-6`, `A1-7`, `S7`, `S2`, `S3` snacks; `veh_food_cart`) | Male | Puerto Rican (`es-PR`) | `island_elder` | `body_casual_tee` + `hair_short_messy` + `["acc_sunhat"]` |
| 26 | `coqui_mascota` | **El Coquí** — A1 Companion Mascot (`T7`) | `A1` | **Wave 1 (A1-First Active)** | `A1` | A1 Patio / Park / Beach / Fort (`A1`) | Male | Puerto Rican (`es-PR`) | `youth_lively` | `ani_coqui` (animal sprite, no body/hair rig) |

---

### 3.2 Structured Character Cards (26 Spanish Voices)

#### 1. `mama` — Mamá (Elena)
- **Voice Slots:** `mama__es-PR` (default) / `mama__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** Mother | `A1` (`A1`–`B2`; **Wave 1 A1-First Active core companion**)
- **Situations & Areas:** `A1`, `S2`, `S7`, `S10` — Family Home (`A1`), `S10` Family & Marriage, `S2`/`S7` Plaza visits
- **Meshy Recipe:** `bodyId: body_casual_skirt`, `hairId: hair_wavy_mid`, `skinToneId: skin_tan`, `hairColorId: hair_espresso`, `primaryColorId: shirt_coral`, `accentColorId: accent_khaki`, `gearIds: ["acc_tote_bag"]` (outdoor) / `[]` (home); pose `mama_kneeling` in A1
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, late 30s, warm clear mezzo-soprano, gentle patient motherly timbre, steady encouraging pacing, naturally expressive and highly intelligible for beginner and intermediate language learners.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** Use slower, calm reassuring tempo for `A1` scenes (`"Gentle, encouraging motherly warmth at slow-to-steady A1 learner cadence."`) and natural conversational warmth for `A2+` family visits. Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names (`mi amor`, `nene`, `nena`, `cariño` strictly banned), zero *vosotros*, zero religious phrasing.

#### 2. `papa` — Papá (Carlos)
- **Voice Slots:** `papa__es-PR` (default) / `papa__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** Father | `A1` (`A1`–`B2`)
- **Situations & Areas:** `A1`, `S5`, `S10` — Family Home (`A1`), `S5` Driving tips, `S10` Family & Marriage
- **Meshy Recipe:** `bodyId: body_work_shirt`, `hairId: hair_side_part`, `skinToneId: skin_tan`, `hairColorId: hair_black`, `primaryColorId: shirt_indigo`, `accentColorId: accent_charcoal`, `gearIds: ["acc_mustache"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, early 40s, warm grounded baritone, calm practical reassurance, subtle dry warmth, unhurried steady pacing with crisp consonants for language learners.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Calm, reassuring fatherly baritone with subtle dry humor; steady A1-friendly pacing and clear stops between clauses."` Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 3. `abuela` — Abuela (Doña Rosa)
- **Voice Slots:** `abuela__es-PR` (default) / `abuela__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `island_elder`
- **Role & Level:** Grandmother | `A1` (`A1`–`B2`)
- **Situations & Areas:** `A1`, `S3`, `S10` — Abuela's House (`A1` `La casa`), `S3` Family cooking tips, `S10` Family & Marriage
- **Meshy Recipe:** `bodyId: body_cardigan`, `hairId: hair_bun`, `skinToneId: skin_warm`, `hairColorId: hair_blonde` *(v1 active fallback; upgrade to `hair_silver` once added in T4.1/T4.2)*, `primaryColorId: shirt_sage`, `accentColorId: accent_plum`, `gearIds: ["acc_glasses_round"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, late 60s, soft comforting elder alto, gentle unhurried warmth, clear melodic phrasing, affectionate storytelling presence without frailness, easy for language learners to follow.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Warm, unhurried Puerto Rican island-interior / southern (Caguas–Ponce) Spanish accent with melodic phrasing and clear, learner-friendly articulation.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Warm, unhurried neutral Latin American Spanish accent with gentle storytelling rhythm, clean seseo, and clear, learner-friendly articulation.`
- **Acting & `speechMetadata.style`:** `"Warm, patient elder grandmother sharing kitchen wisdom; unhurried melodic cadence with gentle smiles."` Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names (`mi amor`, `nene`, `nena`, `cariño` strictly banned even for Abuela), zero *vosotros*, zero religious phrasing.

#### 4. `abuelo` — Abuelo (Don Héctor)
- **Voice Slots:** `abuelo__es-PR` (default) / `abuelo__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `island_elder`
- **Role & Level:** Grandfather | `A1` (`A1`–`B2`; **Wave 1 A1-First Active** in `A1` & `S2`/`S7` domino bench)
- **Situations & Areas:** `A1`, `S2`, `S7`, `S10` — Abuela's House (`A1`), `S2` Weather/Calendar, `S7` La plaza, `S10` Family & Marriage
- **Meshy Recipe:** `bodyId: body_cardigan`, `hairId: hair_short_messy`, `skinToneId: skin_brown`, `hairColorId: hair_blonde` *(v1 active fallback; upgrade to `hair_silver` once added in T4.1/T4.2)*, `primaryColorId: shirt_gold`, `accentColorId: accent_khaki`, `gearIds: ["acc_sunhat", "acc_mustache"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, early 70s, rich slightly gravelly bass-baritone, warm storyteller cadence with relaxed humor, clear word boundaries and unhurried tempo for language learners.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Warm, unhurried Puerto Rican island-interior / southern (Caguas–Ponce) Spanish accent with melodic phrasing and clear, learner-friendly articulation.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Warm, unhurried neutral Latin American Spanish accent with gentle storytelling rhythm, clean seseo, and clear, learner-friendly articulation.`
- **Acting & `speechMetadata.style`:** `"Relaxed elder storyteller on a shaded plaza bench; warm chuckling ease when discussing weather, dates, or dominoes."` Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 5. `hermana` — Hermana (Sofía)
- **Voice Slots:** `hermana__es-PR` (default) / `hermana__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `youth_lively`
- **Role & Level:** Sister | `A1` (`A1`–`B1`)
- **Situations & Areas:** `A1`, `S7`, `S10` — Family Home (`A1` `El patio`), `S7` Free Time, `S10` Family & Marriage
- **Meshy Recipe:** A1 `bodyId: body_child` *(Wave-1 target: `body_kid_dress`)*, A2+ `bodyId: body_hoodie`, `hairId: hair_ponytail`, `skinToneId: skin_tan`, `hairColorId: hair_espresso`, `primaryColorId: shirt_teal`, `accentColorId: accent_navy`, `gearIds: ["acc_backpack"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, bright youthful soprano (late-teen/youth-coded), articulate lively curiosity, clear diction and clean pauses without rushing syllables.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Expressive, contemporary metro Puerto Rican young-adult Spanish accent with lively rhythm while keeping words cleanly separated and intelligible for learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Expressive, contemporary neutral Latin American young-adult Spanish accent with lively rhythm, clean seseo, and cleanly separated words intelligible for learners.`
- **Acting & `speechMetadata.style`:** `"Bright, curious younger sister energy; enthusiastic but neatly enunciated for A1/A2 comprehension."` Allowed inline tags: `<laugh>`, `<gasp>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero dating slang.

#### 6. `duena` — Doña Carmen
- **Voice Slots:** `duena__es-PR` (default) / `duena__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `professional_clear`
- **Role & Level:** Landlord / Apartment Owner (`La dueña`) | `A2` (`A2`–`B2`; **Wave 2 A2 Expansion — leads Wave 2a in `S1` Home doorstep & move-out key handoff**)
- **Situations & Areas:** `S1`, `S6`, `B2` — Player Apartment (`S1`), `S6` Bills/Rent, `B2` Housing
- **Meshy Recipe:** `bodyId: body_cardigan`, `hairId: hair_bob`, `skinToneId: skin_warm`, `hairColorId: hair_chestnut`, `primaryColorId: shirt_coral`, `accentColorId: accent_navy`, `gearIds: ["acc_glasses_rect"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, mid-50s, brisk neighborly alto, practical no-nonsense clarity on dates, rent, and household items, warm beneath her direct manner, clearly paced for A2 learners.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Brisk, practical apartment owner at the doorway; clear emphasis on due dates, rent, and household fixes without sounding harsh."` Allowed inline tags: `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 7. `colmado_clerk` — Don Luis
- **Voice Slots:** `colmado_clerk__es-PR` (default) / `colmado_clerk__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** El Colmado Clerk / Owner | `A1`–`B2` (**Wave 1 A1-First Active** in `A1-4` & `S3` El colmado)
- **Situations & Areas:** `A1`, `S2`, `S3` — El colmado (`A1-4`, `S3`), `S2` Weather banter
- **Meshy Recipe:** `bodyId: body_apron`, `hairId: hair_fade`, `skinToneId: skin_brown`, `hairColorId: hair_black`, `primaryColorId: shirt_teal`, `accentColorId: accent_charcoal`, `gearIds: ["acc_mustache"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 40s, bright welcoming tenor-baritone, friendly shopkeeper energy with clean natural pauses for 1–5 counts, gentle surprised reactions to wrong items, and patient polite clarification requests.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** Counter greetings: `"Upbeat neighborhood grocer welcoming a regular customer."` Wrong-item reaction (`¿Un bollo?`): `"Lightly puzzled, good-natured check holding up the item."` Garbled ASR (`¿Perdón?`): `"Polite, patient request to repeat with zero frustration."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, never stitch `1–5` number + noun clips.

#### 8. `fonda_cook` — Cheo
- **Voice Slots:** `fonda_cook__es-PR` (default) / `fonda_cook__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** La Fonda Cook / Chef | `A1`–`B2` (**Wave 1 A1-First Active** in `A1-6` `El quiosco` & `A1-8` / `S3` La fonda)
- **Situations & Areas:** `A1`, `S3` — La fonda kitchen/counter (`A1-8`, `S3`), `A1-6` `El quiosco` (`cocinero`)
- **Meshy Recipe:** `bodyId: body_apron`, `hairId: hair_curly_afro`, `skinToneId: skin_deep`, `hairColorId: hair_black`, `primaryColorId: shirt_gold`, `accentColorId: accent_olive`, `gearIds: ["acc_beard_short"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, mid-30s, resonant jovial baritone, hearty culinary pride and warm steady clarity, projecting comfortably from an open kitchen counter.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Hearty, proud neighborhood cook recommending daily dishes with warm energy."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 9. `fonda_mesera` — Marisol
- **Voice Slots:** `fonda_mesera__es-PR` (default) / `fonda_mesera__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** La Fonda Server (`Mesera`) | `A1`–`B1` (**Wave 1 A1-First Active** in `A1-8` Kid + Mamá meal & `S3`)
- **Situations & Areas:** `A1`, `S3` — La fonda dining room (`A1-8`, `S3`)
- **Meshy Recipe:** `bodyId: body_apron`, `hairId: hair_ponytail`, `skinToneId: skin_warm`, `hairColorId: hair_espresso`, `primaryColorId: shirt_coral`, `accentColorId: accent_charcoal`, `gearIds: []`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, mid-20s, polite upbeat mezzo, poised hospitality cadence for menus, orders, and checks, light bright timbre with brisk yet clearly articulated pacing.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Attentive, upbeat restaurant server taking orders and reading specials cleanly."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 10. `vecino` — Javier
- **Voice Slots:** `vecino__es-PR` (default) / `vecino__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** Next-Door Neighbor (`Vecino`) | `A2`–`B2` (**Wave 2 A2 Expansion — leads Wave 2a in `S1` Home hallway & `S7` La plaza `lonely` need/plans**)
- **Situations & Areas:** `S1`, `S2`, `S7` — Apartment Hallway (`S1`), `S2` Weather/plans, `S7` La plaza
- **Meshy Recipe:** `bodyId: body_casual_tee`, `hairId: hair_short_messy`, `skinToneId: skin_tan`, `hairColorId: hair_espresso`, `primaryColorId: shirt_sage`, `accentColorId: accent_khaki`, `gearIds: ["acc_cap"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 20s, relaxed conversational tenor, easygoing friendly neighborly warmth, natural casual poise with clear diction for A2 listening.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Easygoing neighbor chatting in the hallway or inviting you to meet at the plaza after lunch."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero dating framing.

#### 11. `vecina` — Valeria
- **Voice Slots:** `vecina__es-DO` (default A2+ ear-training) / `vecina__es-PR` (pure PR override) / `vecina__es-419` (add-on) | **Gender:** `female` | **Modifier Key:** `caribbean_do` *(1-line swap to `metro_everyday` for pure `es-PR`/`es-419`)*
- **Role & Level:** Neighbor (`Vecina`) | `A2`–`B2` (**Wave 2 A2 Expansion — leads Wave 2a in `S1`, `S2` storm alerts, `S7` La plaza**)
- **Situations & Areas:** `S1`, `S2`, `S7` — Apartment Balcony (`S1`), `S2` Weather, `S7` La plaza
- **Meshy Recipe:** `bodyId: body_casual_skirt`, `hairId: hair_braids`, `skinToneId: skin_deep`, `hairColorId: hair_black`, `primaryColorId: shirt_gold`, `accentColorId: accent_plum`, `gearIds: ["acc_sunglasses"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, early 30s, smooth calm low contralto-mezzo with rich chest resonance, composed and approachable with steady unhurried clarity.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-DO` *(default A2+ ear-training, Dominican, `language_code: "es-DO"`, fallback `"es-US"`)*: `Natural everyday Santo Domingo / Cibao Dominican Spanish accent, warm lively Caribbean rhythm with clear learner-friendly articulation.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Grounded, composed neighbor on the balcony sharing weather updates, storm prep tips, and calm plaza plans."` Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero dating framing.

#### 12. `tienda_clerk` — Camila
- **Voice Slots:** `tienda_clerk__es-CO` (default A2+ ear-training) / `tienda_clerk__es-PR` (pure PR override) / `tienda_clerk__es-419` (add-on) | **Gender:** `female` | **Modifier Key:** `colombian_bogota` *(1-line swap to `professional_clear` for pure `es-PR`/`es-419`)*
- **Role & Level:** Clothing & General Shop Clerk | `A2`–`B1`
- **Situations & Areas:** `S4` — Clothing & General Shop (`S4`)
- **Meshy Recipe:** `bodyId: body_casual_skirt`, `hairId: hair_long_straight`, `skinToneId: skin_light`, `hairColorId: hair_auburn`, `primaryColorId: shirt_indigo`, `accentColorId: accent_navy`, `gearIds: ["acc_tote_bag"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, late 20s, crisp polished soprano-mezzo, upbeat helpful retail tone with clear enunciation on clothing sizes, colors, and prices.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-CO` *(default A2+ ear-training, Colombian — Bogotá, `language_code: "es-CO"`)*: `Crisp, polished Bogotá Colombian Spanish accent with clean seseo, clear syllable-final /s/, and crystal-clear enunciation on sizes, colors, and prices.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Polished, attentive boutique clerk helping with fit, specials, and exchanges."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 13. `guagua_driver` — Raúl
- **Voice Slots:** `guagua_driver__es-PR` (default) / `guagua_driver__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** Bus Driver (`Chofer de guagua`) | `A1`–`B2` (**Wave 1 A1-First Active** in `A1-5` `La parada` & `S5`)
- **Situations & Areas:** `A1`, `S5` — Bus Stop (`La parada`) & Town Streets (`A1-5`, `S5`)
- **Meshy Recipe:** `bodyId: body_work_shirt`, `hairId: hair_fade`, `skinToneId: skin_brown`, `hairColorId: hair_black`, `primaryColorId: shirt_indigo`, `accentColorId: accent_navy`, `gearIds: ["acc_cap", "acc_sunglasses"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, early 50s, steady projected baritone with clear transit-announcer diction for stops, turns, and directions, warm and unhurried.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Steady, clear transit driver calling out stops, intersections, and transfer directions."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 14. `mechanic` — Tito
- **Voice Slots:** `mechanic__es-MX` (default A2+ ear-training) / `mechanic__es-PR` (pure PR override) / `mechanic__es-419` (add-on) | **Gender:** `male` | **Modifier Key:** `mexican_everyday` *(1-line swap to `metro_everyday` for pure `es-PR`/`es-419`)*
- **Role & Level:** Mechanic & Gas Station Attendant | `A2`–`B2`
- **Situations & Areas:** `S5` — Gas Station / Garage (`S5`)
- **Meshy Recipe:** `bodyId: body_hoodie`, `hairId: hair_short_messy`, `skinToneId: skin_tan`, `hairColorId: hair_black`, `primaryColorId: shirt_teal`, `accentColorId: accent_charcoal`, `gearIds: ["acc_beanie", "acc_beard_short"]` *(scooter variant: `acc_helmet_moto`)*
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, mid-30s, slightly raspy practical tenor-baritone, hands-on, direct, and helpful, clearly articulated without rushing technical car or bike words.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-MX` *(default A2+ ear-training, Mexican — Central/CDMX, `language_code: "es-MX"`)*: `Natural everyday Central Mexican Spanish accent, warm grounded cadence with crisp syllable-final /s/ and clear learner-friendly word boundaries.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Down-to-earth neighborhood mechanic diagnosing tires, fuel, and brakes clearly."` Allowed inline tags: `<laugh>`, `<sigh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 15. `bank_clerk` — Lic. Beatriz
- **Voice Slots:** `bank_clerk__es-PE` (default A2+ ear-training) / `bank_clerk__es-PR` (pure PR override) / `bank_clerk__es-419` (add-on) | **Gender:** `female` | **Modifier Key:** `peruvian_clear` *(1-line swap to `professional_clear` for pure `es-PR`/`es-419`)*
- **Role & Level:** Bank & Town Services Teller | `A2`–`B2`
- **Situations & Areas:** `S6` — Bank / Post Office / Town Services (`S6`)
- **Meshy Recipe:** `bodyId: body_formal_dress`, `hairId: hair_bun`, `skinToneId: skin_light`, `hairColorId: hair_chestnut`, `primaryColorId: shirt_indigo`, `accentColorId: accent_navy`, `gearIds: ["acc_glasses_rect", "acc_briefcase"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, early 40s, composed polite mezzo, clear numbers and official service vocabulary without stiffness, patient and respectful formal register.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PE` *(default A2+ ear-training, Peruvian — Lima, `language_code: "es-PE"`)*: `Courteous, crystal-clear Lima Peruvian formal Spanish accent with clean seseo and textbook-clear enunciation on numbers, dates, and official terms.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Courteous bank and municipal services officer using polite usted forms and crisp numeric clarity."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 16. `friend_m` — Mateo
- **Voice Slots:** `friend_m__es-VE` (default A2+ ear-training) / `friend_m__es-PR` (pure PR override) / `friend_m__es-419` (add-on) | **Gender:** `male` | **Modifier Key:** `venezuelan_youth` *(1-line swap to `youth_lively` for pure `es-PR`/`es-419`)*
- **Role & Level:** Close Friend (`Pana`) | `A2`–`B2`
- **Situations & Areas:** `S7`, `B1` — La plaza / Beach / Park (`S7`, `B1` friends' problems)
- **Meshy Recipe:** `bodyId: body_hoodie`, `hairId: hair_curly_afro`, `skinToneId: skin_brown`, `hairColorId: hair_black`, `primaryColorId: shirt_coral`, `accentColorId: accent_navy`, `gearIds: ["acc_backpack"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, early 20s, energetic youthful high tenor, bright enthusiastic warmth and buoyant pacing while keeping words cleanly separated.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-VE` *(default A2+ ear-training, Venezuelan — Caracas, `language_code: "es-VE"`, fallback `"es-419"`)*: `Expressive, warm contemporary Caracas Venezuelan young-adult Spanish accent with buoyant rhythm and cleanly separated words intelligible for learners.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Expressive, contemporary metro Puerto Rican young-adult Spanish accent with lively rhythm while keeping words cleanly separated and intelligible for learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Expressive, contemporary neutral Latin American young-adult Spanish accent with lively rhythm, clean seseo, and cleanly separated words intelligible for learners.`
- **Acting & `speechMetadata.style`:** `"Upbeat, friendly young-adult buddy making weekend plans and talking sports or music."` Allowed inline tags: `<laugh>`, `<gasp>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero dating framing.

#### 17. `friend_f` — Gabriela
- **Voice Slots:** `friend_f__es-AR` (default A2+ ear-training) / `friend_f__es-PR` (pure PR override) / `friend_f__es-419` (add-on) | **Gender:** `female` | **Modifier Key:** `argentine_rioplatense` *(1-line swap to `youth_lively` for pure `es-PR`/`es-419`)*
- **Role & Level:** Close Friend (`Pana`) | `A2`–`B2`
- **Situations & Areas:** `S2`, `S7`, `B1` — La plaza / Beach / Cafe (`S7`, `B1` opinions & stories)
- **Meshy Recipe:** `bodyId: body_casual_tee`, `hairId: hair_bob`, `skinToneId: skin_tan`, `hairColorId: hair_auburn`, `primaryColorId: shirt_teal`, `accentColorId: accent_olive`, `gearIds: ["acc_tote_bag"]` *(rainy `S2` variant: `acc_umbrella`)*
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, mid-20s, lively witty mezzo with bright playful cadence, expressive conversational warmth, and clean learner-friendly diction.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-AR` *(default A2+ ear-training, Argentine — Rioplatense, `language_code: "es-AR"`)*: `Expressive, lively Buenos Aires Rioplatense Spanish accent with natural sheísmo (ll/y) and musical intonation while keeping ustedes plural and cleanly separated words for A2/B1 ear training.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Expressive, contemporary metro Puerto Rican young-adult Spanish accent with lively rhythm while keeping words cleanly separated and intelligible for learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Expressive, contemporary neutral Latin American young-adult Spanish accent with lively rhythm, clean seseo, and cleanly separated words intelligible for learners.`
- **Acting & `speechMetadata.style`:** `"Quick-witted, warm friend sharing stories and weekend invitations with bright conversational energy."` Allowed inline tags: `<laugh>`, `<gasp>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, strictly `ustedes` plural (zero *vosotros*), zero dating framing, zero religious phrasing.

#### 18. `doctor` — Dra. Morales
- **Voice Slots:** `doctor__es-PR` (default) / `doctor__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `professional_clear`
- **Role & Level:** Clinic Doctor (`Médica`) | `A1`–`B2` (**Wave 1 A1-First Active** in `A1-6` `El quiosco` & `S8`)
- **Situations & Areas:** `A1`, `S8` — `A1-6` `El quiosco` (`doctor`), Town Clinic (`S8`)
- **Meshy Recipe:** `bodyId: body_coat_medical`, `hairId: hair_side_part`, `skinToneId: skin_warm`, `hairColorId: hair_espresso`, `primaryColorId: shirt_teal`, `accentColorId: accent_navy`, `gearIds: ["acc_glasses_round"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, mid-40s, calm reassuring alto-mezzo, measured empathetic clinical pacing and crystal-clear care vocabulary.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Calm, attentive clinic physician asking symptom questions gently and explaining rest or recovery steps clearly."` Allowed inline tags: `<short pause>`, `<sigh>`, and rare `<cough>` (strictly for `S8` symptom demonstration when clinically needed).
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 19. `pharmacist` — Marcos
- **Voice Slots:** `pharmacist__es-CU` (default A2+ ear-training) / `pharmacist__es-PR` (pure PR override) / `pharmacist__es-419` (add-on) | **Gender:** `male` | **Modifier Key:** `cuban_clear` *(1-line swap to `professional_clear` for pure `es-PR`/`es-419`)*
- **Role & Level:** Pharmacist (`Farmacéutico`) | `A2`–`B2`
- **Situations & Areas:** `S8` — Town Pharmacy (`S8`)
- **Meshy Recipe:** `bodyId: body_coat_medical`, `hairId: hair_side_part`, `skinToneId: skin_light`, `hairColorId: hair_chestnut`, `primaryColorId: shirt_sage`, `accentColorId: accent_charcoal`, `gearIds: ["acc_glasses_rect"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 30s, calm precise light baritone, steady reassuring timbre with crisp dosage and timing enunciation.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-CU` *(default A2+ ear-training, Cuban — Havana, `language_code: "es-CU"`, fallback `"es-US"`)*: `Calm, clear educated Havana Cuban Caribbean Spanish accent with warm steady pacing and crisp dosage and timing articulation.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Helpful, methodical neighborhood pharmacist clarifying pill counts, schedules, and water/food instructions."` Allowed inline tags: `<short pause>`, plus rare `<cough>` strictly for `S8` symptom lines if needed.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 20. `boss` — Sr. Navarro
- **Voice Slots:** `boss__es-PR` (default) / `boss__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `professional_clear`
- **Role & Level:** Boss / Office Manager (`Jefe`) | `A2`–`B2`
- **Situations & Areas:** `S9`, `B1`, `B2` — Workplace / Office (`S9`, `B1` shifts, `B2` promotion)
- **Meshy Recipe:** `bodyId: body_formal_suit`, `hairId: hair_side_part`, `skinToneId: skin_tan`, `hairColorId: hair_espresso`, `primaryColorId: shirt_indigo`, `accentColorId: accent_charcoal`, `gearIds: ["acc_briefcase", "acc_glasses_rect"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 40s, authoritative composed baritone, resonant executive poise with fair, direct workplace clarity and measured pacing.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Fair, structured office manager conducting interviews, schedules, and task reviews professionally."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 21. `coworker` — Daniela
- **Voice Slots:** `coworker__es-MX` (default A2+ ear-training) / `coworker__es-PR` (pure PR override) / `coworker__es-419` (add-on) | **Gender:** `female` | **Modifier Key:** `mexican_workplace` *(1-line swap to `metro_everyday` for pure `es-PR`/`es-419`)*
- **Role & Level:** Coworker (`Compañera de trabajo`) | `A2`–`B2`
- **Situations & Areas:** `S9`, `B1` — Workplace / Office (`S9`, `B1` teamwork)
- **Meshy Recipe:** `bodyId: body_work_shirt`, `hairId: hair_ponytail`, `skinToneId: skin_brown`, `hairColorId: hair_black`, `primaryColorId: shirt_sage`, `accentColorId: accent_khaki`, `gearIds: ["acc_tote_bag"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, late 20s, capable friendly mezzo, brisk collaborative office tone with clear upbeat articulation and collegial warmth.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-MX` *(default A2+ ear-training, Mexican — Guadalajara/Northern-Neutral, `language_code: "es-MX"`)*: `Upbeat, collaborative everyday Mexican Spanish workplace accent with clean seseo, crisp consonants, and collegial clarity.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Collegial, supportive teammate coordinating meetings, contracts, and shift handoffs."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero dating framing.

#### 22. `spouse_f` — Lucía
- **Voice Slots:** `spouse_f__es-PR` (default) / `spouse_f__es-419` (add-on) | **Gender:** `female` | **Modifier Pair:** `metro_everyday`
- **Role & Level:** Future Spouse Option A (Fiancée / Wife — no dating) | `A2`–`B2`
- **Situations & Areas:** `S10`, `B2` — Family & Community Gatherings (`S10`), Wedding Venue (`B2`)
- **Meshy Recipe:** Everyday `bodyId: body_casual_skirt`, `hairId: hair_long_straight`, `skinToneId: skin_warm`, `hairColorId: hair_espresso`, `primaryColorId: shirt_coral`, `accentColorId: accent_plum`, `gearIds: []`; `B2` Wedding: `bodyId: body_formal_dress`, `gearIds: ["acc_bouquet"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Female, late 20s, sincere gentle warm mezzo-soprano, emotionally grounded clarity, thoughtful unhurried pacing.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Sincere, thoughtful warmth at family gatherings and engagement/wedding milestones; grounded and respectful."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** **Zero pet names** (`mi amor`, `nene`, `nena`, `cariño` strictly banned), **zero dating framing** (strictly family introduction → getting to know each other → `prometida` → `la boda`), zero *vosotros*.

#### 23. `spouse_m` — Andrés
- **Voice Slots:** `spouse_m__es-CO` (default A2+ ear-training) / `spouse_m__es-PR` (pure PR override) / `spouse_m__es-419` (add-on) | **Gender:** `male` | **Modifier Key:** `colombian_paisa` *(1-line swap to `metro_everyday` for pure `es-PR`/`es-419`)*
- **Role & Level:** Future Spouse Option B (Fiancé / Husband — no dating) | `A2`–`B2`
- **Situations & Areas:** `S10`, `B2` — Family & Community Gatherings (`S10`), Wedding Venue (`B2`)
- **Meshy Recipe:** Everyday `bodyId: body_work_shirt`, `hairId: hair_wavy_mid`, `skinToneId: skin_tan`, `hairColorId: hair_chestnut`, `primaryColorId: shirt_teal`, `accentColorId: accent_navy`, `gearIds: []`; `B2` Wedding: `bodyId: body_formal_suit`, `gearIds: ["acc_bouquet"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 20s, sincere warm steady light baritone, unhurried emotional clarity and attentive listening cadence.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-CO` *(default A2+ ear-training, Colombian — Medellín/Paisa, `language_code: "es-CO"`)*: `Warm, sincere Medellín Paisa Colombian Spanish accent with gentle unhurried cadence, clean seseo, and clear heartfelt articulation.`
  - `es-PR` *(pure PR override, `language_code: "es-PR"`, fallback `"es-US"`)*: `Natural everyday San Juan / Bayamón Puerto Rican Spanish accent, warm Caribbean rhythm with gentle coastal cadence while keeping consonants clear for language learners.`
  - `es-419` *(add-on, `language_code: "es-419"`, fallback `"es-US"`)*: `Natural everyday neutral Latin American Spanish accent (clean seseo, clear syllable-final /s/, no Spain ceceo, no strong single-country slang), warm and accessible for language learners.`
- **Acting & `speechMetadata.style`:** `"Sincere, steady warmth at family introductions and engagement/wedding milestones; calm and clear."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** **Zero pet names** (`mi amor`, `nene`, `nena`, `cariño` strictly banned), **zero dating framing** (strictly family introduction → getting to know each other → `prometido` → `la boda`), zero *vosotros*.

#### 24. `police_civic` — Oficial Vega
- **Voice Slots:** `police_civic__es-PR` (default) / `police_civic__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `professional_clear`
- **Role & Level:** Town Officer / Emergency Helper (`Policía`) | `A1`–`B1` (**Wave 1 A1-First Active** in `A1-5` `El cruce`, `A1-6` `El quiosco`, & `S5`/`S6`/`S8`)
- **Situations & Areas:** `A1`, `S5`, `S6`, `S8` — Town Streets (`A1-5`, `S5`), Civic Square (`A1-6`, `S6`), Clinic Ambulance Handoff (`S8`)
- **Meshy Recipe:** `bodyId: body_work_shirt`, `hairId: hair_fade`, `skinToneId: skin_deep`, `hairColorId: hair_black`, `primaryColorId: shirt_indigo`, `accentColorId: accent_navy`, `gearIds: ["acc_cap"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, mid-40s, calm steady civic baritone, reassuring clarity for safety, lost items, directions, and emergencies.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Crisp, polished San Juan Puerto Rican professional Spanish accent with clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Crisp, polished neutral Latin American broadcast-clear Spanish accent with clean seseo and clear enunciation on numbers, dates, and formal terms, natural and never robotic.`
- **Acting & `speechMetadata.style`:** `"Reassuring, steady public-safety officer helping with directions, lost belongings, or urgent care."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 25. `vendor_plaza` — Don Pedro
- **Voice Slots:** `vendor_plaza__es-PR` (default) / `vendor_plaza__es-419` (add-on) | **Gender:** `male` | **Modifier Pair:** `island_elder`
- **Role & Level:** Plaza & Beach Street-Cart Vendor (`Piragua` / Snacks) | `A1`–`B2` (**Wave 1 A1-First Active** in `A1-6`/`A1-7` & `S7` La plaza / `S2` weather banter)
- **Situations & Areas:** `A1`, `S2`, `S3`, `S7` — La plaza / Beachfront (`A1-6`, `A1-7`, `S7`, `S2`, `S3` snacks; paired with `veh_food_cart`)
- **Meshy Recipe:** `bodyId: body_casual_tee`, `hairId: hair_short_messy`, `skinToneId: skin_brown`, `hairColorId: hair_espresso`, `primaryColorId: shirt_gold`, `accentColorId: accent_khaki`, `gearIds: ["acc_sunhat"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Male, late 50s, bright musical cheerful tenor-baritone, seasoned lively street-vendor charm with buoyant melody and clear learner-friendly pacing.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Warm, unhurried Puerto Rican island-interior / southern (Caguas–Ponce) Spanish accent with melodic phrasing and clear, learner-friendly articulation.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Warm, unhurried neutral Latin American Spanish accent with gentle storytelling rhythm, clean seseo, and clear, learner-friendly articulation.`
- **Acting & `speechMetadata.style`:** `"Cheerful, welcoming plaza cart vendor chatting about sunny weather, snacks, and cold drinks."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero religious phrasing.

#### 26. `coqui_mascota` — El Coquí
- **Voice Slots:** `coqui_mascota__es-PR` (default) / `coqui_mascota__es-419` (add-on) | **Gender:** `male` (grammatical masculine *el coquí*; bright youth-coded) | **Modifier Pair:** `youth_lively`
- **Role & Level:** A1 Companion Mascot | `A1` (**Wave 1 A1-First Active**)
- **Situations & Areas:** `A1` — A1 Patio / Park / Beach / Fort (`A1`)
- **Meshy Recipe:** `ani_coqui` (animal sprite; no body/hair rig)
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Light, playful, high-spirited small character voice, clearly articulated and cheerful, never squeaky or unintelligible for beginner learners.`
- **Voice Design — Part 2 (`dialect_modifier`):**
  - `es-PR` (`language_code: "es-PR"`, fallback `"es-US"`): `Expressive, contemporary metro Puerto Rican young-adult Spanish accent with lively rhythm while keeping words cleanly separated and intelligible for learners.`
  - `es-419` (`language_code: "es-419"`, fallback `"es-US"`): `Expressive, contemporary neutral Latin American young-adult Spanish accent with lively rhythm, clean seseo, and cleanly separated words intelligible for learners.`
- **Acting & `speechMetadata.style`:** `"Cheerful, curious small mascot companion offering gentle celebratory cues at A1 pacing."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero *vosotros*, zero screechy distortion.

---

### 3.3 Situation-to-Cast & Area Uniqueness Matrix (`A1` + `S1`–`S10`)

| Situation | Town Venues | Wave Status | Primary & Secondary Character IDs | Voice Contrast Verification (0 Duplicate Voices in Any Area) |
| --- | --- | --- | --- | --- |
| **`A1` (`T7` A1-First)** | `family_house`, `town_park`, `grocery_store`, `bus_stop`, `town_square`, `town_beach`, `diner`, `town_fort` | **Open in Wave 1** | `mama`, `papa`, `abuela`, `abuelo`, `hermana`, `coqui_mascota`, `colmado_clerk`, `guagua_driver`, `police_civic`, `vendor_plaza`, `fonda_mesera`, `fonda_cook`, `doctor` | All 13 Wave-1 A1 voices (`5` family + `coqui_mascota` + `7` community cast) are distinct across age, gender, timbre, and venue; zero duplicate voices in any room or stage. |
| **`S1` Home & Daily Routine** | Player Apartment (doorstep, hallway, balcony) | **Wave 2 (Wave 2a A2 slice)** | Primary: `duena`; Secondary: `vecino`, `vecina` | 3 distinct voices: mid-50s brisk alto (`duena`), late-20s relaxed tenor (`vecino`), early-30s calm contralto-mezzo (`vecina`). |
| **`S2` Calendar, Weather & Connectors** | Town-wide (streets, balconies, plaza, shop doors) | **Wave 2 (Wave 2a A2 slice)** | Primary: `vecina`, `abuelo`; Secondary: `colmado_clerk`, `vecino`, `vendor_plaza`, `friend_f`, `mama` | 7 distinct voices spanning elder male, elder street vendor, middle-aged clerk, adult neighbors, mother, and young-adult friend; zero shared voices. |
| **`S3` Eating & Buying Food** | El colmado, La fonda, Plaza snack cart | **Wave 1 (`A1-4`/`A1-8` cast active) & Wave 2a A2** | Primary: `colmado_clerk`, `fonda_cook`, `fonda_mesera`; Secondary: `abuela`, `vendor_plaza` | 5 distinct voices: late-40s tenor-baritone (`colmado_clerk`), mid-30s jovial baritone (`fonda_cook`), mid-20s upbeat mezzo (`fonda_mesera`), late-60s elder alto (`abuela`), late-50s musical tenor-baritone (`vendor_plaza`). |
| **`S4` Shopping for Clothes & Things** | Clothing & General Shop (`Centro comercial`) | **Wave 2 (Wave 2b A2 expansion)** | Primary: `tienda_clerk` | Dedicated late-20s polished soprano-mezzo (`tienda_clerk`) unique to `S4`. |
| **`S5` Getting Around & Driving** | Bus Stop (`La parada`), Streets, Gas Station / Garage | **Wave 1 (`A1-5` `guagua_driver`, `police_civic`) & Wave 2b A2** | Primary: `guagua_driver`, `mechanic`; Secondary: `papa`, `police_civic` | 4 distinct male voices separated by age/timbre: early-50s projected baritone (`guagua_driver`), mid-30s raspy tenor-baritone (`mechanic`), early-40s warm baritone (`papa`), mid-40s civic baritone (`police_civic`). |
| **`S6` Town Services, Banking & Errands** | Bank, Post Office, Town Services, Civic Square | **Wave 2 (Wave 2b A2 expansion)** | Primary: `bank_clerk`, `police_civic`; Secondary: `duena` | 3 distinct voices: early-40s formal mezzo (`bank_clerk`), mid-40s civic baritone (`police_civic`), mid-50s brisk alto (`duena`). |
| **`S7` Friends, Neighbors & Free Time** | La plaza, Beachfront, Park, Cafe | **Wave 1 (`A1-6`/`A1-7` `abuelo`, `vendor_plaza`, `mama`, `hermana`) & Wave 2 (`vecino`, `vecina`, `friend_m`, `friend_f`)** | Primary: `vecino`, `vecina`, `abuelo`, `vendor_plaza`; Expansion / B1: `friend_m`, `friend_f`, `hermana`, `mama` | 8 distinct voices across age & gender: `abuelo` (70s bass-baritone), `vendor_plaza` (50s musical tenor-baritone), `vecino` (late-20s tenor), `vecina` (early-30s contralto-mezzo), `friend_m` (early-20s tenor), `friend_f` (mid-20s witty mezzo), `hermana` (youth soprano), `mama` (late-30s mezzo). |
| **`S8` Health & Medical Care** | Town Clinic, Town Pharmacy | **Wave 1 (`A1-6` `doctor`, `police_civic`) & Wave 2b A2** | Primary: `doctor`, `pharmacist`; Secondary: `police_civic` | 3 distinct voices: mid-40s empathetic alto-mezzo (`doctor`), late-30s crisp light baritone (`pharmacist`), mid-40s civic baritone (`police_civic`). |
| **`S9` Work & Earning a Living** | Workplace / Office | **Wave 2 (Wave 2b A2 expansion)** | Primary: `boss`, `coworker` | 2 contrasting office voices: late-40s authoritative baritone (`boss`) vs. late-20s collaborative mezzo (`coworker`). |
| **`S10` Family & Marriage** | Family Gatherings, Community Events, Wedding (`B2`) | **Wave 2 (Wave 2b A2 expansion)** | Primary: `spouse_f`, `spouse_m`; Secondary: `mama`, `papa`, `abuela`, `abuelo`, `hermana` | 7 distinct voices; `spouse_f` (late-20s mezzo-soprano) and `spouse_m` (late-20s light baritone) are completely distinct from every family elder/sibling. |

---

## 4. Pre-Recording PR Speaker Confirmation Gate (All 45 `PR Confirm = Yes` Items from Page 30)

Both variants stay accepted spoken synonyms in `content/town/es/items.json` (the same pattern as `espejuelos`/`gafas` and `traje`/`vestido`). Before any paid Gemini 3.8 Flash TTS batch runs, a Puerto Rican speaker confirms the preferred spoken `es-PR` default below — and this exact table doubles as the core lexical mapping for the future `overlays/es-419/items_overrides.json` + `dialogue_overrides.json` Latin American add-on.

| Item # | Situation | PR Everyday Default (`es-PR`) | General Latin American / Accepted Synonym (`es-419`) | POS | English Meaning | Primary Speaking Character(s) | PR Speaker Confirmed? |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `#5` | `S1` Home & Routine | `el balcón` | `el balcón / terraza` | `n.m.` | balcony, front porch | `duena`, `vecina` | `[ ] Pending` |
| `#14` | `S1` Home & Routine | `el clóset` | `el armario` | `n.m.` | closet | `duena`, `vecino` | `[ ] Pending` |
| `#15` | `S1` Home & Routine | `la gaveta` | `el cajón` | `n.f.` | drawer | `duena`, `vecina` | `[ ] Pending` |
| `#17` | `S1` Home & Routine | `el fregadero` | `el fregadero / lavaplatos` | `n.m.` | kitchen sink | `duena`, `vecino` | `[ ] Pending` |
| `#22` | `S1` Home & Routine | `la frisa` | `la manta / cobija` | `n.f.` | blanket | `duena`, `vecina` | `[ ] Pending` |
| `#26` | `S1` Home & Routine | `la renta` | `el alquiler` | `n.f.` | rent | `duena`, `bank_clerk` | `[ ] Pending` |
| `#27` | `S1` Home & Routine | `el dueño / la dueña` | `el propietario / casero` | `n.m./f.` | landlord, owner | `duena`, `vecino` | `[ ] Pending` |
| `#30` | `S1` Home & Routine | `rentar` | `alquilar` | `v.` | to rent | `duena`, `vecino` | `[ ] Pending` |
| `#40` | `S1` Home & Routine | `fregar` | `lavar los platos` | `v.` | to wash dishes | `duena`, `vecina` | `[ ] Pending` |
| `#44` | `S1` Home & Routine | `botar` | `tirar` | `v.` | to throw away | `duena`, `vecino` | `[ ] Pending` |
| `#45` | `S1` Home & Routine | `prender` | `encender` | `v.` | to turn on (light/stove) | `duena`, `vecina` | `[ ] Pending` |
| `#116` | `S3` Eating & Food | `la verdura` | `la verdura / vegetales` | `n.f.` | vegetable | `colmado_clerk`, `fonda_cook` | `[ ] Pending` |
| `#130` | `S3` Eating & Food | `el bizcocho` | `el pastel / tarta` | `n.m.` | cake | `colmado_clerk`, `fonda_mesera` | `[ ] Pending` |
| `#136` | `S3` Eating & Food | `el colmado` | `la tienda de comestibles` | `n.m.` | corner grocery store | `colmado_clerk`, `vecino` | `[ ] Pending` |
| `#149` | `S3` Eating & Food | `el sorbeto` | `la pajita / popote` | `n.m.` | drinking straw | `fonda_mesera`, `vendor_plaza` | `[ ] Pending` |
| `#155` | `S3` Eating & Food | `ordenar` | `pedir` | `v.` | to order (food) | `fonda_mesera`, `fonda_cook` | `[ ] Pending` |
| `#162` | `S3` Eating & Food | `hacer compra` | `hacer la compra` | `phrase` | to go grocery shopping | `colmado_clerk`, `mama` | `[ ] Pending` |
| `#165` | `S4` Shopping & Clothes | `la camiseta` | `la camiseta / playera` | `n.f.` | T-shirt | `tienda_clerk`, `friend_m` | `[ ] Pending` |
| `#170` | `S4` Shopping & Clothes | `el traje` | `el vestido / traje` | `n.m.` | dress (PR); suit | `tienda_clerk`, `spouse_f` | `[ ] Pending` |
| `#177` | `S4` Shopping & Clothes | `la cartera` | `el bolso` | `n.f.` | purse, handbag; wallet | `tienda_clerk`, `friend_f` | `[ ] Pending` |
| `#180` | `S4` Shopping & Clothes | `la sortija` | `el anillo` | `n.f.` | ring | `tienda_clerk`, `spouse_f` | `[ ] Pending` |
| `#182` | `S4` Shopping & Clothes | `el centro comercial` | `—` *(confirm PR everyday usage vs. plaza/mall)* | `n.m.` | shopping mall | `tienda_clerk`, `friend_f` | `[ ] Pending` |
| `#184` | `S4` Shopping & Clothes | `la talla` | `la talla / el size` | `n.f.` | clothing size | `tienda_clerk` | `[ ] Pending` |
| `#187` | `S4` Shopping & Clothes | `el especial` | `la oferta / rebaja` | `n.m.` | sale, store special | `tienda_clerk`, `colmado_clerk` | `[ ] Pending` |
| `#207` | `S4` Shopping & Clothes | `estar en especial` | `estar en oferta` | `phrase` | to be on sale | `tienda_clerk`, `colmado_clerk` | `[ ] Pending` |
| `#211` | `S5` Getting Around | `la luz del semáforo` | `el semáforo` | `n.f.` | traffic light | `guagua_driver`, `police_civic` | `[ ] Pending` |
| `#214` | `S5` Getting Around | `la cuadra` | `la manzana / cuadra` | `n.f.` | city block | `guagua_driver`, `vecino` | `[ ] Pending` |
| `#236` | `S5` Getting Around | `doblar` | `girar / doblar` | `v.` | to turn (left/right) | `guagua_driver`, `papa` | `[ ] Pending` |
| `#263` | `S6` Services & Errands | `el cajero automático` | `el cajero automático` *(confirm PR everyday usage vs. ATH)* | `n.m.` | ATM | `bank_clerk`, `vecino` | `[ ] Pending` |
| `#266` | `S6` Services & Errands | `el menudo` | `el cambio / suelto` | `n.m.` | loose change, coins | `bank_clerk`, `colmado_clerk` | `[ ] Pending` |
| `#302` | `S6` Services & Errands | `hacer fila` | `hacer cola` | `phrase` | to stand in line | `bank_clerk`, `guagua_driver` | `[ ] Pending` |
| `#303` | `S6` Services & Errands | `hacer diligencias` | `hacer recados / gestiones` | `phrase` | to run errands | `bank_clerk`, `vecina` | `[ ] Pending` |
| `#309` | `S7` Friends & Free Time | `el pana / la pana` | `el amigo cercano / colega` | `n.m./f.` | close friend, buddy | `friend_m`, `friend_f`, `vecino` | `[ ] Pending` |
| `#310` | `S7` Friends & Free Time | `el corillo` | `el grupo de amigos` | `n.m.` | group of friends, crew | `friend_m`, `friend_f` | `[ ] Pending` |
| `#325` | `S7` Friends & Free Time | `el juego` | `el partido / juego` | `n.m.` | game, match | `abuelo`, `friend_m` | `[ ] Pending` |
| `#326` | `S7` Friends & Free Time | `la pelota` | `la pelota / el béisbol` | `n.f.` | ball; baseball (PR) | `abuelo`, `friend_m` | `[ ] Pending` |
| `#351` | `S7` Friends & Free Time | `pasarla bien` | `pasarlo bien` | `phrase` | to have a good time | `friend_f`, `vecino` | `[ ] Pending` |
| `#352` | `S7` Friends & Free Time | `cogerlo suave` | `tomárselo con calma` | `phrase` | to take it easy | `abuelo`, `vendor_plaza` | `[ ] Pending` |
| `#373` | `S8` Health & Care | `el catarro` | `el resfriado / constipado` | `n.m.` | head cold | `doctor`, `pharmacist` | `[ ] Pending` |
| `#400` | `S8` Health & Care | `sacar cita` | `pedir cita` | `phrase` | to make an appointment | `doctor`, `bank_clerk` | `[ ] Pending` |
| `#403` | `S8` Health & Care | `ponerse enfermo` | `ponerse enfermo` *(confirm PR spoken usage vs. maluco)* | `phrase` | to get sick | `doctor`, `mama` | `[ ] Pending` |
| `#433` | `S9` Work & Money | `bregar` | `encargarse de / lidiar con` | `v.` | to handle, deal with, work on | `coworker`, `boss` | `[ ] Pending` |
| `#451` | `S9` Work & Money | `medio tiempo` | `media jornada / medio tiempo` | `phrase` | part-time | `boss`, `coworker` | `[ ] Pending` |
| `#488` | `S10` Family & Marriage | `delgado / delgada` | `delgado` *(confirm PR spoken usage vs. flaco)* | `adj.` | thin, slim | `spouse_f`, `mama` | `[ ] Pending` |
| `#496` | `S10` Family & Marriage | `enojado / enojada` | `enfadado / enojado` *(confirm PR spoken usage vs. molesto)* | `adj.` | angry, upset | `spouse_m`, `hermana` | `[ ] Pending` |

---

## 5. French (`T6.4a`) & Arabic (`T6.4b`) Proof-Pack Voice Registries (4 Unique Voices)

Both proof packs follow the exact same dialect-neutral `character_id` + `<character_id>__<dialect>` Voice Slot ID + composable 2-part prompt architecture (`core_voice_prompt` + `dialect_modifier`).

### 5.1 `T6.4a` Tiny French Proof Pack (`content/town/fr/`, Audio under `audio/fr-FR/`)

#### 27. `epicier` — Henri *(Required — L'épicerie / Corner Shop Clerk)*
- **Voice Slot:** `epicier__fr-FR` | **Gender:** `male` | **`language_code`:** `"fr-FR"`
- **Situations & Areas:** `S3` Proof Pack — L'épicerie (Corner Shop)
- **Meshy Recipe:** `bodyId: body_apron`, `hairId: hair_side_part`, `skinToneId: skin_light`, `hairColorId: hair_chestnut`, `primaryColorId: shirt_indigo`, `accentColorId: accent_charcoal`, `gearIds: ["acc_mustache"]`
- **Voice Design — Part 1 (`core_voice_prompt`, region-neutral):**
  `Male, late 40s, warm friendly baritone, welcoming neighborhood shopkeeper cadence with crisp articulation on articles, numbers, and polite counter requests.`
- **Voice Design — Part 2 (`dialect_modifier["fr-FR"]`):**
  `Standard Metropolitan French accent with crisp natural liaison and elision (un, une, l', du, de la, and 1–5 counts), learner-friendly pacing and zero exaggerated theatricality.`
- **Acting & `speechMetadata.style`:** `"Welcoming corner-shop grocer with clear, unhurried liaison and clean 1–5 noun agreement."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero religious phrasing, never stitch `1–5` clips.

#### 28. `voisine` — Claire *(Optional 2nd Voice — Home / Neighbor)*
- **Voice Slot:** `voisine__fr-FR` | **Gender:** `female` | **`language_code`:** `"fr-FR"`
- **Situations & Areas:** `S1`/`S2` Proof Pack — Home / Hallway / Plaza Neighbor
- **Meshy Recipe:** `bodyId: body_cardigan`, `hairId: hair_bob`, `skinToneId: skin_warm`, `hairColorId: hair_espresso`, `primaryColorId: shirt_sage`, `accentColorId: accent_navy`, `gearIds: ["acc_tote_bag"]`
- **Voice Design — Part 1 (`core_voice_prompt`, region-neutral):**
  `Female, early 30s, warm articulate mezzo, friendly neighborly ease and clear syllable boundaries for beginner-to-A2 learners.`
- **Voice Design — Part 2 (`dialect_modifier["fr-FR"]`):**
  `Everyday standard Metropolitan French accent, natural conversational rhythm with clear vowel distinctions and crisp consonant endings.`
- **Acting & `speechMetadata.style`:** `"Friendly next-door neighbor chatting calmly about daily plans and weather."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero dating framing, zero religious phrasing.

### 5.2 `T6.4b` Tiny Arabic Proof Pack (`content/town/ar/`, Audio under `audio/ar-XA/`)

#### 29. `baqqal` — Abu Karim *(Required — Corner Shop Clerk / البقّال)*
- **Voice Slot:** `baqqal__ar-XA` | **Gender:** `male` | **`language_code`:** `"ar-XA"` *(fallback `"ar-EG"` / `"ar-LB"`)*
- **Situations & Areas:** `S3` Proof Pack — Corner Shop (البقّال)
- **Meshy Recipe:** `bodyId: body_apron`, `hairId: hair_fade`, `skinToneId: skin_tan`, `hairColorId: hair_black`, `primaryColorId: shirt_gold`, `accentColorId: accent_olive`, `gearIds: ["acc_beard_short"]`
- **Voice Design — Part 1 (`core_voice_prompt`, region-neutral):**
  `Male, late 40s, warm welcoming baritone, patient neighborhood merchant cadence with clear stops between short counter phrases and number expressions.`
- **Voice Design — Part 2 (`dialect_modifier["ar-XA"]`):**
  `Clear educated Arabic pronunciation with crisp singular, dual, and plural morphological endings (1–5 counts) and emphatic consonants distinct for language learners.`
- **Acting & `speechMetadata.style`:** `"Warm, hospitable shopkeeper greeting learners clearly with distinct singular, dual, and 3–5 plural forms."` Allowed inline tags: `<laugh>`, `<short pause>`.
- **Negative Constraints:** Zero pet names, zero religious phrasing, never stitch `1–5` clips.

#### 30. `jara` — Nadia *(Optional 2nd Voice — Home / Neighbor)*
- **Voice Slot:** `jara__ar-EG` *(pack folder remains `audio/ar-XA/`)* | **Locked Wave 1 `voice_id`:** `voice_8sux89qs7ga5` *(Take 1, `ar-EG`, approved by Salim Dec 2, 2026)* | **Gender:** `female` | **`language_code`:** `"ar-EG"` *(updated from `"ar-XA"`: `"ar-XA"` drifted into English during Wave 1 auditions; `"ar-EG"` anchored cleanly to Arabic)*
- **Situations & Areas:** `S1`/`S2` Proof Pack — Home / Neighbor
- **Meshy Recipe:** `bodyId: body_cardigan`, `hairId: hair_long_straight`, `skinToneId: skin_warm`, `hairColorId: hair_espresso`, `primaryColorId: shirt_coral`, `accentColorId: accent_plum`, `gearIds: ["acc_tote_bag"]`
- **Voice Design — Part 1 (`core_voice_prompt`, dialect-neutral):**
  `Native Arabic-speaking woman, early 30s, speaking exclusively in clear educated Arabic (never English). Warm clear alto-mezzo, calm reassuring neighborly poise, gentle natural rhythm, clean vowel length distinctions, and unhurried learner-friendly Arabic articulation.`
- **Voice Design — Part 2 (`dialect_modifier["ar-EG"]`):**
  `Strictly Arabic-only delivery anchored to ar-EG phonetics (never English drift), keeping gentle natural rhythm, clean vowel length distinctions, and learner-friendly articulation.`
- **Acting & `speechMetadata.style`:** `"Calm, helpful neighbor checking in at home with clear, unhurried diction."` Allowed inline tags: `<short pause>`.
- **Negative Constraints:** Zero pet names, zero dating framing, zero religious phrasing, strictly Arabic-only (never English).

---

## 6. Exact Gemini 3.8 Flash TTS Batch Cost Estimate (Zero Spend Until Approved)

### 6.1 Pricing & Metering Model (Verified as of 2026-12-01)

- **Audio Output Metering:** `25 tokens / second` (`250 tokens / 10s`, `1,500 tokens / minute`).
- **Through Dec 31, 2026:**
  - **Batch:** `$0.25 / 1M text input tokens` + `$4.50 / 1M audio output tokens` = **`$0.001125 / 10s` audio** (`$0.00675 / min`).
  - **Standard (on-demand, used for Voice Design auditions):** `$0.50 / 1M text input tokens` + `$9.00 / 1M audio output tokens` = **`$0.00225 / 10s` audio**.
- **January 1, 2027+:**
  - **Batch:** `$0.50 / 1M text input tokens` + `$9.00 / 1M audio output tokens` = **`$0.00225 / 10s` audio** (`$0.0135 / min`).
  - **Standard:** `$1.00 / 1M text input tokens` + `$18.00 / 1M audio output tokens` = **`$0.0045 / 10s` audio**.
- **Modeling Assumptions:**
  - Average text input budget: **`45 tokens / clip`** (including `speechMetadata.style` + `parts[].text`).
  - Voice Design auditions: **`80 input tokens` + `8.0s` preview × 3 takes per voice** (`24.0s` Standard audio per created voice slot).
  - Figures below are shown to 4 decimal places; totals reflect rounded subtotals where noted.

### 6.2 Wave 1 — A1-First Launch Package (`A1 Kid + Mamá es-PR` + `T6.4a` FR + `T6.4b` AR + 17 Auditions)

| Component | Clips / Takes | Duration | Through Dec 31, 2026 | Jan 1, 2027+ |
| --- | --- | --- | --- | --- |
| **`A1 es-PR` Kid + Mamá Package (`Stages A1-1`–`A1-10`, see [`32-a1-in-town-spec.md`](32-a1-in-town-spec.md))** | | | | |
| Free-tap & standalone A1 item words (`1.5s` avg) | 500 | 750s (12.50m) | `$0.0844` audio + `$0.0056` text = **`$0.0900`** | `$0.1687` audio + `$0.0112` text = **`$0.1800`** |
| Natural `1–5` A1 count phrases (`25 items × 5`, `2.2s` avg, never stitched) | 125 | 275s (4.58m) | `$0.0309` audio + `$0.0014` text = **`$0.0323`** | `$0.0619` audio + `$0.0028` text = **`$0.0647`** |
| Mamá kneeling intros, warm pokes, listening/speaking prompts, corrections, `¿Perdón?`, & A1 L4D2 lines (`3.5s` avg) | 1,090 | 3,815s (63.58m) | `$0.4292` audio + `$0.0123` text = **`$0.4415`** | `$0.8584` audio + `$0.0245` text = **`$0.8829`** |
| **A1 `es-PR` Subtotal** *(w/ 25% retake buffer)* | **1,715** | **4,840s (80.67m)** | **`$0.5638`** *(w/ 25% buffer: **`$0.7047`**)* | **`$1.1276`** *(w/ 25% buffer: **`$1.4095`**)* |
| **`T6.4a` French Proof Pack** (`20 × 1.5s` + `30 × 2.2s` + `30 × 3.2s`) | 80 | 192s (3.20m) | **`$0.0225`** *(w/ 25%: `$0.0281`)* | **`$0.0450`** *(w/ 25%: `$0.0563`)* |
| **`T6.4b` Arabic Proof Pack** (`20 × 1.5s` + `30 × 2.2s` + `30 × 3.2s`) | 80 | 192s (3.20m) | **`$0.0225`** *(w/ 25%: `$0.0281`)* | **`$0.0450`** *(w/ 25%: `$0.0563`)* |
| **Wave 1 Batch Subtotal** *(w/ 25% buffer)* | **1,875** | **5,224s (87.07m)** | **`$0.6088`** *(w/ 25% buffer: **`$0.7610`**)* | **`$1.2176`** *(w/ 25% buffer: **`$1.5220`**)* |
| **Wave 1 Voice Design Auditions (17 voices: 13 A1 `es-PR` + 2 FR + 2 AR × 3 takes × 8s @ Standard):** `mama`, `papa`, `abuela`, `abuelo`, `hermana`, `coqui_mascota`, `colmado_clerk`, `guagua_driver`, `police_civic`, `vendor_plaza`, `fonda_mesera`, `fonda_cook`, `doctor`, `epicier`, `voisine`, `baqqal`, `jara` *(completed Dec 2, 2026 + 3 Nadia `ar-EG` re-roll takes + 3 Mamá A1 speed-test clips)* | 51 initial takes (+ 3 re-rolls + 3 speed tests) | 408s (6.80m) | **`$0.0938`** | **`$0.1877`** |
| **Total Wave 1 (A1-First Launch All-In w/ Auditions + 25% Buffer)** | **1,875 clips + 51 takes** | **5,632s (93.87m)** | **`$0.8548`** *(~$0.85)* | **`$1.7097`** *(~$1.71)* |

### 6.3 Wave 2 — A2+ Expansion (`S1`–`S10`: 4 Core `es-PR` Anchors + 9 Mixed LatAm Accents + 13 Remaining Auditions)

| Component | Clips / Takes | Duration | Through Dec 31, 2026 | Jan 1, 2027+ |
| --- | --- | --- | --- | --- |
| **Wave 2a (`S1`/`S2`/`S3`/`S7` v1 slice cap)** *(Note: `T6.3`'s initial [`audio_manifest.json`](../../content/town/es/audio_manifest.json) currently defines `369` clips / `998.11s` = `$0.1437` w/ 25% buffer in 2026)* | 600 | 1,665s (27.75m) | `$0.1941` *(w/ 25% buffer: **`$0.2426`**)* | `$0.3881` *(w/ 25% buffer: **`$0.4852`**)* |
| **Wave 2b (Remaining `S4, S5, S6, S8, S9, S10`:** `306` item words @ `1.5s` = `459s`; `150` `1–5` phrases @ `2.2s` = `330s`; `900` L4D2 lines @ `3.5s` = `3,150s`) | 1,356 | 3,939s (65.65m) | `$0.4584` *(w/ 25% buffer: **`$0.5730`**)* | `$0.9168` *(w/ 25% buffer: **`$1.1460`**)* |
| **Wave 2 Full A2+ Batch Subtotal (`S1`–`S10`)** *(w/ 25% buffer)* | **1,956** | **5,604s (93.40m)** | **`$0.6525`** *(w/ 25% buffer: **`$0.8156`**)* | **`$1.3049`** *(w/ 25% buffer: **`$1.6311`**)* |
| **Remaining 13 A2+ Voice Design Auditions (3 takes × 8s @ Standard):** 4 `es-PR` anchors (`duena`, `vecino`, `boss`, `spouse_f`) + 9 mixed LatAm voices (`vecina`, `tienda_clerk`, `mechanic`, `bank_clerk`, `friend_m`, `friend_f`, `pharmacist`, `coworker`, `spouse_m`) | 39 takes | 312s (5.20m) | **`$0.0718`** | **`$0.1435`** |
| **Total Wave 2 All-In (Full A2+ Expansion w/ 13 Auditions + 25% Buffer)** | **1,956 clips + 39 takes** | **5,916s (98.60m)** | **`$0.8873`** *(~$0.89)* | **`$1.7747`** *(~$1.77)* |

### 6.4 Optional Add-On — General Latin American Spanish (`es-419`, Same Cast Bible + Thin ~150–300 Line Overlay)

> **Why render the full `audio/es-419/` voice pass?** Even though only ~150–300 script lines change text between `es-PR` and `es-419`, rendering all clips into `audio/es-419/<clipId>.mp3` using the `es-419` stored voices prevents any character from switching accents mid-conversation. For reference, the ~250 swapped-lines-only audio delta (`250 clips × 3.0s = 750s`) is just **`$0.0872`** in 2026 / **`$0.1744`** in 2027+.

| Component | Clips / Takes | Duration | Through Dec 31, 2026 | Jan 1, 2027+ |
| --- | --- | --- | --- | --- |
| **Wave 1 A1 `es-419` Add-On** (13 A1 Spanish `es-419` auditions `$0.0718` / `$0.1435` + 1,715 A1 clips w/ 25% buffer `$0.7047` / `$1.4095`) | 1,715 clips + 39 takes | 5,152s (85.87m) | **`$0.7765`** *(~$0.78)* | **`$1.5530`** *(~$1.55)* |
| **Full A1+A2 `es-419` Add-On** (26 `es-419` auditions `$0.1435` / `$0.2870` + 3,671 A1+A2 clips w/ 25% buffer `$1.5203` / `$3.0406`) | 3,671 clips + 78 takes | 11,068s (184.47m) | **`$1.6638`** *(~$1.66)* | **`$3.3277`** *(~$3.33)* |
| *Reference only: ~250 swapped regional lines delta* | *250 clips* | *750s (12.50m)* | *`$0.0872`* | *`$0.1744`* |

### 6.5 Grand Total Summary

| Scope | Clips / Takes & Duration | Through Dec 31, 2026 | Jan 1, 2027+ |
| --- | --- | --- | --- |
| **Grand Total (Waves 1+2 Default Spanish + FR + AR + All 30 Auditions, w/ 25% buffer)** | `3,831 clips + 90 takes` (`11,548s` / `192.47m`) | **`$1.7422`** *(~$1.74)* | **`$3.4843`** *(~$3.48)* |
| **Grand Total + Optional Full A1+A2 `es-419` Add-On** | `7,502 clips + 168 takes` (`22,616s` / `376.93m`) | **`$3.4060`** *(~$3.41)* | **`$6.8120`** *(~$6.81)* |

> **Pre-Submission Manifest Gate:** `T7.2` (`#648`) will generate the final clip-level duration and cost manifest for **Wave 1 (A1)**, and `T6.3` (`#541`) maintains the manifest for **Wave 2 (A2)** directly from `dialogue_rules.json` before submitting any Gemini 3.8 Flash TTS batch job — re-confirming with Salim if either manifest exceeds the approved cap.

---

## 7. Salim Approval Gate (Required Before Any Paid Voice Design or Batch TTS Run)

No Wave 2 Voice Design creation (`POST /v1beta/voices`), Gemini 3.8 Flash TTS batch synthesis, or Meshy asset generation may run until Salim checks off the remaining confirmation items below:

### Wave 1 Audition & Locking Status (Dec 2, 2026)

- [x] **Wave 1 Voice Design Auditions Completed (Dec 2, 2026):** `51` initial takes (`17` Wave 1 voices × 3 takes) + `3` Nadia Arabic re-roll takes (`ar-EG`) + `3` Mamá A1 speed-test clips (`voice_thlgpp3y3u7y`: `7.2s` conversational, `9.2s` **Gentle Slow A1**, `12.2s` very-slow).
- [x] **Locked Wave 1 Pacing Standard:** **Gentle Slow A1** preset (`9.2s` Mamá benchmark; `speechMetadata.style` baseline + `<short pause>`) locked for all Wave 1 A1 clips.
- [x] **Locked Wave 1 Voice ID (`#30 jara` — Nadia):** `voice_8sux89qs7ga5` (Take 1, `ar-EG`, approved Dec 2, 2026).
- [ ] **Remaining 16 Wave 1 Take Picks Confirmed:** Pending Salim's final confirmation across `mama`, `papa`, `abuela`, `abuelo`, `hermana`, `coqui_mascota`, `colmado_clerk`, `guagua_driver`, `police_civic`, `vendor_plaza`, `fonda_mesera`, `fonda_cook`, `doctor`, `epicier`, `voisine`, and `baqqal` before batch TTS synthesis runs.

### Pre-Batch Sign-Off Checklist

- [ ] **Cast Roster & Meshy Visual Recipes Approved:** 26 dialect-neutral Spanish Town characters (13 A1 `es-PR` + 4 Wave 2 `es-PR` anchors + 9 Wave 2 mixed LatAm ear-training accents) + 2 French (`T6.4a`) + 2 Arabic (`T6.4b`), including `hair_blonde` temporary elder fallback until `hair_silver` is added and 0-credit Wave-1 note on `body_kid_dress` / `body_kid_overalls` / `body_kid_pajamas`.
- [ ] **Composable 2-Part Voice Design Prompts & Acting Rules Approved:** Dialect-neutral `core_voice_prompt` + swappable `dialect_modifier` (`es-PR`, Wave 2 LatAm ear-training accents, `es-419`), zero pet names, zero dating framing, zero *vosotros*, natural `1–5` full phrases.
- [ ] **45 `PR Confirm = Yes` Items Verified:** Native Puerto Rican speaker review completed on [Section 4](#4-pre-recording-pr-speaker-confirmation-gate-all-45-pr-confirm--yes-items-from-page-30) before recording begins.
- [ ] **Spend Authorization by Wave (pick one or more):**
  - [ ] **Hold batch TTS at `$0.00`** (auditions complete; hold batch synthesis until final take confirmation)
  - [ ] **Approve Wave 1 Batch TTS (A1-First Launch: A1 Kid + Mamá `es-PR` + `T6.4a` FR + `T6.4b` AR + 17 auditions, w/ 25% buffer):** **`$0.8548`** (2026) / **`$1.7097`** (2027+)
  - [ ] **Approve Wave 2 (Full A2+ Expansion `S1`–`S10`: 4 `es-PR` anchors + 9 mixed LatAm accents + 13 remaining auditions, w/ 25% buffer):** **`$0.8873`** (2026) / **`$1.7747`** (2027+) — Cumulative Waves 1+2: **`$1.7422`** (2026) / **`$3.4843`** (2027+)
  - [ ] **Approve Optional `es-419` Add-On:** **`$0.7765`** Wave 1 A1 / **`$1.6638`** Full A1+A2 (2026) or **`$1.5530`** / **`$3.3277`** (2027+)
