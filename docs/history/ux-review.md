# AirTalk UX review

Reviewer's brief: a senior mobile UX review of AirTalk as of 2026-11-28. It covers the Cloud-mode main UI (`LiveTranslate/Sources/ContentView.swift`, `Interpreter.swift`) and the on-device pipeline that is moving into the app as **Local mode** (`AudioLab/Sources/DualLID.swift`, T11 section of `AudioLab/Sources/ContentView.swift`). Inputs: README, TASKS, `docs/stress-test-results.md` and the device findings for Local mode.

The scenario this review designs for: an English-speaking tenant and a Brazilian landlord, face to face at a table or standing in a doorway. They share one pair of AirPods, one bud each. The phone lies on the table or the tenant holds it. The landlord installed nothing and is not tech-savvy.

---

## 0. The core principle: say everything once, show it once per person

The user's worry is that continuous transcription in two languages will feel "super repetitive". It will if the UI shows what the *engine* sees: two live partial streams (one of them garbage), then the final, then the translation, all in both panes. The fix is a rule, not a widget:

> **Each utterance becomes exactly one card. Each person sees it once, in their own language. The engine's internals (wrong-language partials, votes, timings) never reach the screen.**

In practice:

| What | Speaker's own pane | Listener's pane | Listener's ear |
|---|---|---|---|
| While talking | Neutral "listening" waveform (no text) | Same waveform | nothing |
| After the pause (~0.2–0.5 s) | One small grey line: what was *heard* ("✓ heard as …") | One large line: the translation | — |
| ~1.0 s after the pause | Small "ear" glyph: "Playing to them" | Card pulses gently while it plays | translation, once |
| After the next turn | Own line shrinks/fades into history | Card moves to history at body size | — |

Nothing is spoken twice unless someone asks. Nothing is spoken into the speaker's own ear (this is the Cloud echo bug, see issue 2). Only the newest card is large; history drops to body size and lower contrast, so the screen never turns into a wall of repeated sentences.

---

## 1. Top 10 issues in the current UI and flow (ranked by impact)

### 1. The screen and audio repeat the engine's view, not the people's view (repetition and noise)
**Now:** Cloud mode appends raw transcript chunks every ~1 s, so lines grow word by word in both panes. Translation text arrives 3–4 s later and is attached by a 2.5 s time-gap heuristic (`Interpreter.appendTranslation`, `lineGap`), so translations sometimes land on the wrong line. The T11 lab UI shows `EN model:` and `PT model:` partials side by side, and one of them is always nonsense.
**Fix:**
- Local mode: replace `Line` with an `Utterance` model keyed by the VAD utterance id (`LIDUtterance.id` already exists). Commit the card **once**, when language, source text and translation are all known. Translation takes ~30 ms, so wait for it and commit source + translation together. Never show a source-only card that then "fills in".
- Never render `liveEN`/`livePT` directly (see §2.3 for the gated live preview).
- Cloud mode: keep streaming, but display only in the listener's pane. In the speaker's pane, show the original only after a 1.2 s gap, as one line.

### 2. Cloud mode speaks the tenant's own English back into the tenant's ear
**Now:** 12 of 13 stress runs echoed English into the `en` session's ear. This is the single most "repetitive" experience possible.
**Fix:** it is mostly an engine fix: drop the speaker-language context from `systemInstruction`, as the stress report recommends. Add a client-side guard: suppress `en` output whose text is English-to-English with ≥ 0.75 token overlap with recent input. UX side effect: Cloud mode should be labelled **"Cloud (beta)"** until this passes the suite, and Local should stay the default.

### 3. Nobody knows when to talk or wait (no turn-taking feedback)
**Now:** the only signal is a mic `ProgressView` in the middle bar and a status string. The speaker can't tell whether they were heard, whether the other person is hearing the translation yet, or when it's done. People then repeat themselves or talk over the TTS. That creates *real* repetition, and the engine cuts it into overlapping utterances.
**Fix:** a 4-state indicator driven by one published `phase` (see §2.4). The cue that matters most goes in the **speaker's** pane while the translation plays: `🔊 Playing to them…` / `🔊 Tocando para a outra pessoa…`. When it ends, a soft visual "Your turn" goes to the *listener* (visual only, no sound by default).

### 4. The landlord's side has no instructions in Portuguese, and the first moment is awkward
**Now:** the top pane shows only the header `Português` and an empty scroll view. All controls and status text are in English and face the tenant. The landlord gets a bud with no explanation.
**Fix:** when idle, the landlord's pane shows a welcome card in Portuguese, large:
> **Olá! Este app traduz a nossa conversa.**
> Coloque o fone no ouvido direito. Fale normalmente e faça pausas — você vai ouvir o que eu digo em português.
> *Nada é gravado. Tudo fica neste iPhone.* (Local mode only)

Generate this text from the "their language" setting (see §3.3 for language-agnostic strings).

### 5. Ear assignment is ambiguous and not verified, and Local mode ignores it
**Now:** `Button("My ear: Left")` swaps on tap, so the label is both state and action. Nothing confirms which bud is in which head. `DualLID.translateAndPlay` hard-codes `.right` for Portuguese and `.left` for English, ignoring `Interpreter.myEar`.
**Fix:**
- Make it a `Picker` in a settings sheet: "My AirPod: Left / Right".
- Run an **ear check** in onboarding (§3.2).
- Pass `myEar` into the Local engine (one source of truth: an `EarAssignment` value on the interpreter).

### 6. Misrecognitions can't be fixed, and the wrong-language label has no recovery
**Now:** "torneira in the cozinha" → "tornado in the Kazinha" is spoken to the landlord and can't be undone. Mixed-language sentences or overlap get one label, so a sentence sometimes lands in the wrong pane and gets translated in the wrong direction.
**Fix:** tap any card for a context menu (`.contextMenu`, plus a visible `…` button for discoverability):
- **Repeat** — re-speak the translation into the listener's ear.
- **Wrong language — swap** — the engine already has both lane texts (`LIDUtterance.enText` / `ptText`). Re-translate the other lane's text in the opposite direction and re-speak. Zero extra ASR cost.
- **Edit & resend** — opens a `TextField` with the source text, re-translates and re-speaks. Mark the card "edited".

### 7. Debug and plumbing information crowds the control bar
**Now:** route summary text, raw status with emoji (`❌ …`, `🎙 Listening — just talk`), cost-per-minute math, a trash icon and a flip icon share the bar with Start/Stop. The trash icon deletes the conversation with no confirmation.
**Fix:**
- Bar holds: one large **Start/Pause** button, a listening waveform, and a `gearshape` button that opens a settings sheet.
- The route string moves to the settings sheet under "Diagnostics".
- Errors become banners (§5), not status text.
- Trash becomes "New conversation" in the settings sheet, with `confirmationDialog`.
- Cost appears only in Cloud mode (§5.9).

### 8. The layout assumes the phone is flat on the table
**Now:** the split view with a 180° top pane is right for a table. When the tenant holds the phone in a doorway, half the screen is upside down and unreadable, and the flip toggle is an unlabeled `arrow.up.arrow.down` icon.
**Fix:** read the posture with CoreMotion gravity (`CMMotionManager.deviceMotion.gravity.z`): flat (|z| > 0.85) → **Table layout**; upright → **Held layout** (§2.1). Keep a manual override in settings ("Layout: Automatic / Table / Held"). Add a "Show to them" button in Held layout (full-screen Portuguese card, like Apple Translate's conversation view).

### 9. Captions are tuned for a lab, not for a reader one metre away
**Now:** `.title2.weight(.semibold)` for translations, `.callout` grey for own words. The person across the table reads upside down text at arm's length. The orange tint at 8 % opacity is barely visible, and grey `.secondary` on a tinted background is low-contrast.
**Fix:**
- Newest card: `.largeTitle` (scales with Dynamic Type) in the listener's pane. History: `.title3`.
- Own words: `.subheadline`, with `.secondary` on the plain system background (no tint behind grey text).
- Each person gets one consistent accent: tenant = blue, landlord = orange. It shows as a 4 pt leading bar on cards, not as a full-pane wash.

### 10. Silent first-run failures: models, voices and warm-up
**Now:** Local mode assumes the speech and translation assets were downloaded in AudioLab (T7/T8). Compact voices sound robotic. The first translation costs ~0.7 s of warm-up, and the T8 one-time preparation took 25 s. A failure only shows up in a log line ("run T8 once to download languages").
**Fix:** a "Get ready" onboarding step with a checklist and progress (§3.5). Pre-warm at Start: translate a dummy string, and synthesize a silent utterance through `AVSpeechSynthesizer.write`. Pick the highest-quality installed voice instead of `AVSpeechSynthesisVoice(language:)`, which returns the default compact voice.

---

## 2. Recommended screen design for Local mode

### 2.1 Layouts

**Table layout (phone flat between them, portrait).** The top half is rotated 180° and belongs to the landlord. The newest content sits next to the centre bar for both people, which is right: their eyes meet near the middle. Keep this from the current design.

```
┌─────────────────────────────────────┐
│ (rotated 180° — landlord reads this)│
│                                     │
│   ░ histórico (menor, esmaecido) ░  │
│   A pia da cozinha está vazando.    │   ← tenant's earlier line, title3
│                                     │
│ ┃ Alguém pode vir consertar         │   ← NEWEST translation, largeTitle
│ ┃ essa semana?               🔊     │     orange bar = tenant spoke; 🔊 while playing
│                                     │
│                ✓ Posso passar amanhã│   ← landlord's own words, small grey, trailing
│                         Sua vez ◦   │   ← visual turn cue, fades after 3 s
├─────────────────────────────────────┤
│  ◖ ▁▃▅▇▅▃▁ ◗   [ ❚❚ Pause ]    ⚙︎    │   ← centre bar (Liquid Glass), symmetric waveform
├─────────────────────────────────────┤
│ ✓ Can someone come and fix it       │   ← tenant's own words, small grey, trailing
│   this week?    🔊 Playing to them…  │   ← "wait" cue while TTS plays in landlord's ear
│                                     │
│ ┃ I can come by tomorrow morning    │   ← NEWEST translation of landlord, largeTitle
│ ┃ to look at the sink.              │     blue bar
│                                     │
│   ░ history (smaller, dimmed) ░     │
└─────────────────────────────────────┘
```

**Held layout (tenant holds the phone upright, e.g. in a doorway).** There is a single pane for the tenant, and the landlord relies on audio. A "Show them" button gives a full-screen card for when audio isn't enough (an address, a number, a misheard word).

```
┌─────────────────────────────────────┐
│ AirTalk            Local · On iPhone│
│                                     │
│ ┃ I can come by tomorrow morning    │  landlord → English (largeTitle)
│ ┃ to look at the sink.        ↻     │  ↻ = repeat in my ear
│                                     │
│          ✓ Can someone come and fix │  my words as heard (subheadline)
│            it this week?  🔊 them   │
│                                     │
│ ░ earlier… ░                        │
│                                     │
│        ◖ ▁▃▅▇▅▃▁ ◗  Listening        │
│ ┌──────────────┐  ┌──────────────┐  │
│ │ ❚❚  Pause    │  │ ⤢ Show them  │  │
│ └──────────────┘  └──────────────┘  │
└─────────────────────────────────────┘

"Show them" → full screen, not rotated, tenant turns the phone around:
┌─────────────────────────────────────┐
│                                     │
│   Alguém pode vir consertar         │
│   essa semana?                      │  (their language, ~44 pt+)
│                                     │
│   ↻ Repetir no seu fone             │
│                     Toque para voltar│
└─────────────────────────────────────┘
```

### 2.2 Speaker attribution without names
There are only two people and each speaks one language, so **language = person**. The UI never needs names or "Speaker 1/2":
- **Position:** the other person's words are leading-aligned and large. Your own words are trailing-aligned, small and grey, with a `checkmark` (the Messages mental model: theirs on the left, yours on the right).
- **Colour:** a thin accent bar per person (tenant blue, landlord orange), the same colour in both panes, so the bar shows "who spoke" even in history.
- **Labels:** only for VoiceOver and the transcript export ("You", "Them" / "Você", "A outra pessoa"). Avoid gendered pronouns and avoid flags: flags mean countries, not languages, and break when the pair is generalised. Use the language's own name ("Português", "English") where a label is needed.

### 2.3 Live text before the language is known
The engine only knows the language 0.1–0.5 s *after* the pause, and while someone talks, one of the two partial streams is garbage. Recommendation:

1. **Default: a neutral, language-free waveform** in the centre bar, plus a faint matching "listening" shimmer at the bottom edge of *both* panes. It answers "am I being heard?" without guessing. Drive it from `DualLID.speaking` and the mic dB already computed in `feed(_:db:)`. Use a symmetric waveform (mirrored top and bottom) so it reads the same from both sides of the table.
2. **Gated live preview for long turns only.** If continuous speech passes ~2.0 s, show a best-guess partial in the speaker's own pane, but only when one lane is clearly winning:
   - Run `NLLanguageRecognizer` on each lane's partial every ~300 ms (already used in `portugueseProbability`).
   - Show lane X's partial only if its text-language agrees with its own locale with p ≥ 0.85 **and** the other lane disagrees, with ≥ 3 words.
   - Render it in `.secondary` italic at subheadline size, with no translation.
   - If the guess flips, fade it out (don't swap languages in place, that's the jarring part).
   - Make it a setting: "Show my words while I talk" (default on, since it only shows for long turns).
3. **Never show both lanes' partials, ever.** Never show a partial in the *listener's* pane. The listener only ever sees committed translations.

### 2.4 How the final text replaces the live state
Publish one enum from the Local engine and let the views be dumb:

```swift
enum TalkPhase: Equatable {
    case idle                          // not started / paused
    case listening                     // running, silence
    case hearing                       // VAD speech in progress (speaking == true)
    case processing                    // pause detected → deciding + translating (~0.1–0.5 s)
    case playing(to: Speaker, id: UUID)// TTS audible in the listener's ear
}
```

The sequence:
1. `hearing`: the waveform animates. After 2 s, the gated preview may appear (above).
2. `processing`: the waveform settles into three soft dots in the bar. No placeholder card (it would only last ~300 ms and cause flicker).
3. Commit: one `Utterance` with source and translation is inserted with a short `.spring` (opacity + 8 pt offset, or a plain fade when Reduce Motion is on). The speaker's pane gets `✓ heard` text. The listener's pane gets the large translation. Any preview text cross-fades into the `✓` line in place.
4. `playing`: listener card shows an animated `speaker.wave.2` glyph. Speaker's pane shows "🔊 Playing to them…". Wire the end through an `AVSpeechSynthesizerDelegate` `didFinish` or the end-marker buffer `AudioLab.speak` already detects.
5. Back to `listening`: "Your turn" (visual) in the listener's pane for ~3 s, then it fades. **No turn chime by default** (it would repeat after every sentence). It is optional in settings.

**Forced 7 s cuts:** when an utterance ends because of `maxUtterance` rather than silence, flag it (`endedBy: .cap`). Render consecutive same-speaker cards within 1 s as one visual group (one accent bar, joined with "…"), but translate and speak them separately. Engine suggestion: cut at the lowest-energy 100 ms window in the last 1.5 s before the cap, not at exactly 7.0 s, so cuts fall between words.

### 2.5 Avoiding duplicate or garbage text (checklist)
- Strip punctuation-only and < 2-letter utterances (already done in `translateAndPlay`). Apply the same filter to what's *displayed*, not just to what's spoken.
- Drop exact or near-duplicate consecutive commits from the same speaker within 3 s (normalised token overlap ≥ 0.9). This happens when someone repeats themselves because they got no feedback.
- Collapse backchannels ("ok", "tá", "uh-huh", "sim" alone, < 0.6 s) into a small chip on the previous card, e.g. `👍 tá bom`. Still speak them (they matter socially), but don't give them a full card.
- Cap visible history at the last ~8 cards per pane. Older cards stay in the transcript export (sheet), not on the live screen.
- Never render `votes`, `P(pt)`, timings or the "other model" text outside Diagnostics.

### 2.6 What the landlord sees vs. the tenant

| | Tenant (bottom / Held) | Landlord (top, rotated) |
|---|---|---|
| Language of all chrome | App language | "Their language" (pt-BR) |
| Controls | Start/Pause, settings, Show them | **None** except per-card Repeat (`↻ Repetir`) — no way to stop the session by accident |
| Idle state | "Tap Start, then hand over an AirPod" | Welcome card (issue 4) |
| Diagnostics, cost, mode | In settings | Never |
| Error banners | Full banner with action | Short line in their language: "Pausado — um momento" |

---

## 3. Onboarding and first run

Keep it to a skippable 5-screen `NavigationStack` (or `TabView(.page)`) shown on first launch. Each step can be re-run from Settings. The tenant does it alone. Only steps 3.2 and 3.4 involve the landlord.

### 3.1 Languages (tenant alone)
- "I speak" → defaults to `Locale.current` (English). "They speak" → a searchable list.
- Show only pairs that work in the current mode: intersect `SpeechTranscriber.supportedLocales` with `LanguageAvailability().status(from:to:)` for Local. Cloud mode has a broader list, with a "Cloud only" tag on the rest.
- Copy: **"Who are you talking with?"** — "AirTalk listens for both languages at the same time, so nobody has to press anything."

### 3.2 Permissions (tenant alone, pre-prompt first)
- One explainer before the system alert: **"AirTalk needs the microphone"** — "The iPhone's microphone hears both of you. In Local mode, speech never leaves this iPhone." Button: "Continue" → `AVAudioApplication.requestRecordPermission()`.
- If denied: a `ContentUnavailableView` with "Open Settings" (`UIApplication.openSettingsURLString`). Don't put this in a status string.
- No other permissions are needed up front. Don't ask for notifications.

### 3.3 Downloads ("Get ready" checklist)
One screen, three rows, each with size/progress and a state glyph:

| Row | API | Copy |
|---|---|---|
| Speech recognition · English + Português | `AssetInventory.assetInstallationRequest(supporting:)` → `downloadAndInstall()` with its `Progress` | "Recognises both languages on this iPhone" |
| Translation · English ↔ Português | `.translationTask` / `TranslationSession.prepareTranslation()` (shows Apple's system download sheet) | "Works offline once downloaded" |
| Natural voices (optional) | Check `AVSpeechSynthesisVoice.speechVoices()` for `.enhanced`/`.premium` per language | "Recommended — the built-in voices sound robotic." Button "How to download" opens a sheet: *Settings › Accessibility › Read & Speak › Voices › Português (Brasil) › Luciana (Enhanced)* (the exact menu name varies by iOS version, so verify on 26.x). Re-check on `scenePhase == .active`. |

- Then run the 25 s one-time translation preparation **here**, behind a progress bar ("Preparing translation… this happens once"), not at the first real sentence.
- Battery note at the bottom: "Live translation keeps two speech models running. Expect higher battery use than a phone call; plug in for long conversations." Once real numbers exist, replace this with a measured figure from the `startHealth()` battery log, e.g. "About 6 % per 10 minutes on this iPhone".
- Settings tip with deep link text: "For best results turn off **Automatic Ear Detection** for these AirPods (Settings › Bluetooth › ⓘ). Otherwise, taking one AirPod out can pause audio or move both voices into one ear." (No public deep link to that pane exists, so show the path.)

### 3.4 Handing an AirPod to someone (with the landlord)
This is a social moment, so the screen should do the talking. Tenant view:
> **Offer them an AirPod**
> Hand over the **right** AirPod (it's marked R). It's polite to offer a quick wipe; spare ear tips help if you do this often.
> [Show them what this is] → turns the screen into a Portuguese consent card.

Landlord-facing consent card (their language, large, not rotated in Held layout):
> **Posso te emprestar um fone?**
> Este app traduz a nossa conversa: você ouve em português o que eu falo em inglês.
> Nada é gravado. *(Local mode)*
> [ 👍 Tudo bem ]   [ Prefiro sem fone ]

"Prefiro sem fone" → **Speaker mode for them**: the landlord's translations play from the iPhone speaker at moderate volume, the tenant keeps their bud, and captions carry the rest. The echo guard (`outputIsHeadphones` / `ownSpeechUntil` in `DualLID`) already exists and should switch on per direction in this mode. This fallback matters: some people will reasonably refuse a stranger's earbud.

### 3.5 Ear check (with the landlord, ~10 s)
One screen, two big buttons. The phone plays a short chime **plus a spoken phrase in that person's language**, only in that bud:
- Tenant taps **"Test my ear"** → left bud: chime + "This is your AirPod."
- Then **"Testar o seu"** → right bud: chime + "Este é o seu fone." The landlord's pane (or the Show-them card) asks **"Ouviu? 👍 / 👎"**.
- 👎 → "Swap ears?" (one tap, then re-test). If nobody heard anything → "Check that the AirPods are connected" with an `AVRoutePickerView`.
- Persist the result. Skip this step on later sessions when the same AirPods are connected (by route UID), but offer it as "Test ears" in settings.

### 3.6 Last screen: how to talk
Three illustrated tips. Repeat the landlord-relevant ones on the welcome card:
1. "Talk normally, then pause. Translation starts about a second after you stop."
2. "One person at a time."
3. "One language per sentence: mixing words like *torneira* into English can confuse it."

---

## 4. Audio UX

### 4.1 Earcons
Keep the set tiny. Each sound is < 200 ms, about 15 dB below speech level, and plays only in the relevant ear:

| Event | Sound | Default |
|---|---|---|
| Session start | soft two-note rise, both ears | on |
| Session pause/stop | two-note fall, both ears | on |
| Ear check | single bell + spoken phrase, one ear | onboarding only |
| "Your turn" after translation | very soft tick in the listener's ear | **off** (repetitive) |
| Error (disconnect, model missing) | low double tone + one spoken sentence in each person's language ("AirTalk paused.") | on |
| Overlap detected (§4.3) | none: visual only | — |

Add haptics on the phone for the tenant in Held layout (`.sensoryFeedback(.impact(weight: .light), trigger: committedCount)`). Use them sparingly: on commit, not on every partial.

### 4.2 Ducking and other audio
- Use `.duckOthers` (or no mix) when running, so podcasts or music don't play under translations.
- Per-ear TTS doesn't need to duck the *other* ear. The two people hear different streams, and the left and right players in `AudioIO` already allow overlap.
- Own-voice protection: when output is not headphones (speaker mode), keep the existing `ownSpeechUntil` guard.

### 4.3 When both speak
Local mode gives an overlap one label, so one person's words get lost or mangled. Make overlap visible instead of silently wrong:
- Detect likely overlap: near-tie votes (`0.35 < pPT < 0.65`), or both lanes producing ≥ 4 letters of text that their own language recogniser accepts with p ≥ 0.7.
- Then commit the card with a small `exclamationmark.bubble` badge and "May be incomplete". Show a 2 s hint in **both** panes: "One at a time, please" / "Um de cada vez, por favor". Speak the translation anyway (it's usually the louder, dominant speaker).
- If a person starts talking while their *own* ear is playing a translation, they've probably got the gist. Fade that ear's TTS by about 10 dB but don't cut it. Language is unknown at speech onset, so apply this only when the onset comes > 0.8 s into playback. Verify that this feels right in a real test before shipping.
- Queue policy per ear: at most 2 pending utterances. If a third arrives, drop the oldest *unplayed* one (it stays visible as a card with a ↻ button) and show "Catching up…". This keeps audio from lagging further and further behind a monologue.

### 4.4 Repeat last translation
- **On screen (reliable, ship first):** the ↻ button on each card, plus a double-tap on the listener's newest card.
- **AirPods stem press (experimental):** register `MPRemoteCommandCenter.shared().togglePlayPauseCommand` / `playCommand`, and set `MPNowPlayingInfoCenter.default().nowPlayingInfo` so iOS routes stem presses to AirTalk. Map one press to "repeat the most recent translation into whichever ear received it". Caveats to test in AudioLab first:
  - Remote commands may not arrive while the session is `.playAndRecord` with only TTS playing.
  - iOS doesn't say *which* bud was pressed, so "repeat for me" vs "repeat for them" can't be distinguished.
  - It might pause audio instead.
  - Keep it behind a setting: "AirPods press repeats last translation (beta)".

### 4.5 Volume per ear and voice choice
- System volume moves both ears together. Add per-person relative volume (0.3–1.0) on the two `AVAudioPlayerNode`s in `AudioIO` (`players[.left].volume`). Expose it in settings as "My volume" / "Their volume", and in the landlord's pane as small `−` `+` buttons on the welcome card ("Volume").
- Speech rate per person (`AVSpeechUtterance.rate`, default ~0.5, range 0.42–0.58), since some listeners want it slower.
- Voice: auto-pick the highest-quality installed voice for each target language (premium > enhanced > default). Show the name in settings with a Preview button that plays a sample into that person's ear. Gender matching isn't needed. Don't use Personal Voice.

---

## 5. Error and edge states
The pattern is a non-modal banner at the top of the tenant's area (`.safeAreaInset(edge: .top)` or an overlay with `.transition(.move(edge: .top))`), plus a one-line equivalent in the landlord's language in their pane. Never use an `alert` mid-conversation, unless it's the very first permission.

| # | State | Detect | Tenant sees | Landlord sees | Action |
|---|---|---|---|---|---|
| 5.1 | AirPods disconnect | `routeChangeNotification` reason `.oldDeviceUnavailable` | "AirPods disconnected — paused." [Reconnect] (`AVRoutePickerView`) [Use iPhone speaker] | "Pausado — um momento" | Pause TTS output, keep captions running, auto-resume when route returns |
| 5.2 | One bud removed | Not detectable per bud via public API; with ear detection on, iOS may pause or go mono | Prevent in onboarding (ear detection tip). If the output route changes to one channel, show "Only one AirPod in use — both translations will play in the same ear." | — | Offer the speaker fallback for the landlord |
| 5.3 | Languages or models not downloaded | `AssetInventory` status, `LanguageAvailability` != `.installed` | Start is disabled. "Download English ↔ Português to use Local mode" [Download] → onboarding 3.3 | Welcome card is hidden | Or [Use Cloud] if online and configured |
| 5.4 | Noisy room / neighbouring table | VAD `floorDB` > −35 dBFS, or > 3 committed utterances/10 s from the listener's language with nobody near (low level) | "It's noisy — keep the phone close to whoever is talking." Offer **Tap-to-talk**: each pane gets a big "Hold to talk" button; while held, only that person's language lane is committed | "Ambiente barulhento — fale perto do celular" | Optional level gate: ignore utterances > 12 dB below the session's median speech level |
| 5.5 | Long monologue | ≥ 2 consecutive `endedBy: .cap` cuts | Cards group with "…" (2.4). After the 3rd cut, the speaker's pane shows "Pause now and then so they can keep up" | Same, in Portuguese, when they're the speaker | TTS queue policy (4.3) |
| 5.6 | Mixed-language sentence | Vote near tie, or the text recogniser finds both languages above 0.3 | Card badge "Mixed languages" with **Swap** and **Edit** in the menu | — | Onboarding tip 3.6. For loanwords, try `AnalysisContext.contextualStrings` on the English lane with domain words (torneira, cozinha, aluguel, condomínio, chave). Verify that the API exists and helps on device |
| 5.7 | Misheard word | User-initiated | Card → Edit & resend (issue 6). The card shows "edited · re-sent" | Corrected card replaces the old one with a small "corrigido" tag, and re-plays | Keep both versions in the transcript |
| 5.8 | Thermal / battery | `ProcessInfo.thermalState` ≥ `.serious`, battery < 15 % | "iPhone is getting warm — translation may slow down." / "Battery low" | — | At `.critical`, auto-pause with an earcon |
| 5.9 | Cloud vs Local | Settings segmented control | **Local · On this iPhone** — "Free, private, works offline. Best for clear turn-taking." **Cloud · Gemini (beta)** — "More natural phrasing. Needs internet. About $4.40 per hour, even while nobody talks." | Mode is never shown | Cost pill in the bar only in Cloud: `$0.37 · 5:02`. Switching mid-conversation keeps the transcript and inserts a divider "Switched to Cloud". Cloud drops (network) → banner "Connection lost — switched to Local" if assets are present |
| 5.10 | Mic permission revoked / interruption (phone call, Siri) | `AVAudioSession.interruptionNotification` | "Paused for a call." Auto-resume prompt | "Pausado" | Resume on `.shouldResume` |
| 5.11 | First-translation warm-up | first commit | (no UI) | — | Pre-warm at Start (issue 10) |

---

## 6. Accessibility and Apple HIG alignment

**Dynamic Type**
- Use text styles only (`.largeTitle`, `.title3`, `.subheadline`). No fixed sizes.
- Test at AX5. Cards wrap, the centre bar becomes two rows (`ViewThatFits`), and the landlord pane keeps ≥ 40 % of the height.
- Add an in-app "Caption size" slider for the *landlord's* pane: they can't change your phone's settings. Apply it with `.dynamicTypeSize(...)` on that pane only.

**VoiceOver**
- The rotated pane is confusing for VoiceOver. Hide the landlord pane from the accessibility tree (`.accessibilityHidden(true)`) when the tenant is using VoiceOver, and expose one combined list in the tenant's pane instead.
- Each card is one element: `.accessibilityElement(children: .combine)` with label "They said: I can come by tomorrow" or "You said: …, played to them". Actions: Repeat, Swap language, Edit (`.accessibilityAction(named:)`).
- New translations: post `AccessibilityNotification.Announcement` only when TTS-to-ear is **off** for that person, otherwise VoiceOver and the translation talk over each other.

**Contrast and colour**
- No grey text on tinted backgrounds. Accent bars plus alignment carry identity, so colour is never the only cue.
- Check 4.5:1 for body and 3:1 for large text in both light and dark. Support Increase Contrast (`colorSchemeContrast`) by thickening the accent bars and using `.primary` for own words.

**Reduce Motion:** the waveform becomes a static level bar, and the card spring becomes a fade (`@Environment(\.accessibilityReduceMotion)`).

**Captions-only mode (hearing-impaired use, or no AirPods)**
- Toggle per person: "Speak translations to me / to them".
- With both off, AirTalk is a two-way live caption board on the table, with no AirPods required. Captions get one step larger, and a haptic fires on each new card in Held layout.
- This is also the fallback when the landlord declines a bud and the room is too loud for the speaker.

**HIG / Apple-like aesthetic**
- Replace emoji status (`❌`, `🎙`, `🇧🇷`) with SF Symbols (`waveform`, `ear`, `speaker.wave.2`, `exclamationmark.triangle`, `checkmark`).
- The centre bar uses iOS 26 Liquid Glass (`.glassEffect()` / `.buttonStyle(.glass)`) over a plain `systemBackground`. Use `.sheet` with detents for settings, `ContentUnavailableView` for empty and error states, and `confirmationDialog` for destructive actions.
- One prominent action (Start/Pause, `.borderedProminent` or `.glassProminent`). Everything else is secondary.
- Keep the screen awake while running (already done with `isIdleTimerDisabled`), and turn that off when paused. Use a Live Activity later (§7) for locked-screen state.
- Localise with a String Catalog. For landlord-facing strings in arbitrary languages, ship curated strings for the top languages and fall back to translating the English strings once with the on-device `TranslationSession` when the pair is chosen. Cache the result and mark it as machine-translated in Diagnostics.

---

## 7. Prioritised implementation list

### Quick wins (< 1 hr each)
1. **Hide engine internals.** Don't render `liveEN`/`livePT`, votes, `P(pt)`, timings or "other model" in the main app. Move `vm.route` to a Diagnostics section. *(`ContentView.swift` `controls`, the ported Local view)*
2. **Respect ear assignment in Local mode.** Replace the hard-coded `.right`/`.left` in `DualLID.translateAndPlay` with the interpreter's `myEar` / `landlordEar`. *(`DualLID.swift`, `Interpreter.swift`)*
3. **Ear picker instead of a swap button:** `Picker("My AirPod", selection: $vm.myEar)` in a settings sheet. *(`ContentView.swift`; `Side` needs `CaseIterable`/`Hashable` in `AudioIO.swift`)*
4. **Best-quality voice.** Choose `speechVoices().filter { $0.language == lang }.max(by: quality)` instead of `AVSpeechSynthesisVoice(language:)`. *(`AudioLab.speak` → main app TTS)*
5. **Pre-warm at Start.** Do one silent `translate("ok")` per direction and one zero-volume synth. This removes the ~0.7 s first-translation hit. *(Local engine `start`)*
6. **Typography and colour pass.** Newest card `.largeTitle`, history `.title3`, own words `.subheadline` on a plain background, accent bar per person, no pane tint. *(`CaptionPane`)*
7. **Trash → "New conversation"** with `confirmationDialog`. Cost text only when `mode == .cloud`. *(`ContentView.swift`)*
8. **Landlord welcome card** in the top pane when `lines.isEmpty` (hard-coded pt-BR for now). *(`CaptionPane`)*
9. **Repeat button** on the newest translation in each pane → re-call `speak` with the stored text and ear. *(`CaptionPane`, engine `repeat(id:)`)*
10. **Display filter.** Hide < 2-letter or punctuation-only commits, and drop same-speaker near-duplicates within 3 s. *(engine commit path)*
11. **Status emoji → SF Symbols and banners**, as a stopgap with `Label(…, systemImage:)`. *(`Interpreter.status` → a `Banner?` enum)*
12. **Cloud echo:** remove the speaker-language context from `systemInstruction`, per the stress report. *(`Interpreter.start`)*

### Next (this week or next)
1. **Unified model.** `struct Utterance { id, speaker, source, translation, altSource, endedBy, flags, playedAt }` and an `@Observable` `LocalInterpreter` (a port of `DualLID`) publishing `phase: TalkPhase`, `utterances` and `banner`. Both Cloud and Local engines conform to one `TranslatorEngine` protocol so `ContentView` doesn't care. *(new `LocalInterpreter.swift`; `Interpreter.swift` → `CloudInterpreter`)*
2. **Phase-driven UI:** symmetric waveform in the centre bar, "Playing to them…" in the speaker's pane, visual "Your turn", Reduce Motion variants. Needs a TTS-finished callback from the speak path (end-marker buffer). *(`ContentView.swift`, `AudioIO.swift`)*
3. **Card context menu:** Repeat / Swap language (uses `enText`/`ptText`) / Edit & resend. *(`CaptionPane`, engine)*
4. **Onboarding flow** (§3): languages, mic pre-prompt, Get-ready downloads with progress, AirPod hand-over and consent card, ear check with spoken phrase, tips. Persist with `@AppStorage`. *(new `OnboardingView.swift`; reuse `AudioLab.playTone`-style per-ear playback via `AudioIO`)*
5. **Auto Table/Held layout** via CoreMotion gravity, the "Show them" full-screen card, and a manual override. *(`ContentView.swift`, small `PostureMonitor`)*
6. **Error banners:** route loss, interruption, thermal, models missing, noisy room. *(`Interpreter`/`LocalInterpreter` observers; `AudioIO.onRestart` already exists)*
7. **Overlap and monologue handling:** overlap badge plus the "one at a time" hint, `endedBy: .cap` grouping, TTS queue cap of 2 per ear. *(`DualLID.decide`, engine queue)*
8. **Per-person volume and rate**, plus a speaker fallback for a landlord without a bud (echo guard per direction). *(`AudioIO` player node volume, settings sheet)*
9. **Settings sheet:** mode (Local/Cloud with cost copy), pause length slider (keep 0.4–1.5 s, label it "Pause before translating", default 0.6), voices, volumes, layout, "Show my words while I talk", Diagnostics.

### Later
1. **Language-agnostic pairs:** a pair picker filtered by `SpeechTranscriber.supportedLocales` ∩ translation availability. Generalise `DualLID` lanes from `en_US`/`pt_BR` to any `(Locale, Locale)`. Landlord strings come from curated plus on-device machine translation.
2. **Gated live preview** for turns longer than 2 s (§2.3). Validate on device that the language guess stabilises fast enough not to flicker.
3. **AirPods stem press to repeat** via `MPRemoteCommandCenter` (test feasibility in AudioLab first).
4. **Tap-to-talk mode** for noisy rooms or groups (also fixes Cloud echo and neighbour-table leakage).
5. **Transcript history and export** (`ShareLink` of a bilingual text/PDF, with numbers highlighted). Highlight digits and currency in cards (`R$ 1.550,00`).
6. **Captions-only mode polish**, landlord-pane caption size slider, full VoiceOver pass at AX5.
7. **Live Activity / Lock Screen** state ("AirTalk listening · 12:04") with Pause, since the mic already runs while locked (T10).
8. **Contextual vocabulary** (`AnalysisContext.contextualStrings`) for domain words and loanwords, plus a user "words to know" list.
