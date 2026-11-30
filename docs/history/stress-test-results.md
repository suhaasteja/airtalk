# Stress-test results: dual-session Gemini Live Translate (EN ↔ pt-BR)

> **Note (2026-11-29):** AirTalk's Cloud (Gemini) mode was removed; the app is on-device only. This document is kept for reference. The harness `tools/stress_test.py` is now `tools/render_scenarios.py`, which only renders the scenarios.

Run: 2026-11-28 · `models/gemini-3.5-live-translate-preview` · harness `tools/stress_test.py` + `tools/stress_scenarios.yaml`.
Raw data: `tools/stress_out/run1/` (gitignored). It holds the per-scenario `input.wav`, `out_{pt,en}.wav`, the stereo `review_*.wav` files (left: input, right: output on the playback timeline), `events.jsonl`, `metrics.json`, and the harness-generated `report.md` with every transcript.

Setup is the same as the app: two sessions on one mixed mono 16 kHz stream (100 ms chunks, real-time pace). Session `pt` feeds the landlord's ear and session `en` feeds the tenant's ear. Both use `echoTargetLanguage: false` and the app's `systemInstruction`. 19 scenarios ran once each at concurrency 3. S01 also ran a replicate, plus two A/B runs without the `systemInstruction`.

**Spend:** 35.6 session-minutes, about **$1.32** at $0.037 per session-minute. The `usageMetadata` sums give $1.24: 50,725 input and 50,725 output tokens. There were no session errors, no 409/1007 responses and no retries. Max send skew was 0.17 s (< 0.25 s), so every run is valid.

## Summary table

Column verdicts are the worst per-line or per-session verdict for that metric (thresholds from plan §4; `n/a` = informational in that scenario). Onset and end lag are medians over content lines, in seconds. Leak = output in the wrong ear, as seconds of active audio inside "same-language-only" time zones (pt/en), plus leaked words in parentheses. Overlap scenarios have no such zones, so their leak shows up as words only. Halluc = output during silence.

| scenario | overall | onset | end lag | coverage | leakage | halluc. | med onset | med end lag | mean cov | leak s pt/en (words) | halluc s pt/en | scenario-specific |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| s01_baseline | FAIL | PASS | WARN | PASS | **FAIL** | PASS | 2.7 | 3.0 | 1.00 | 0/3.3 (0/24) | 0/0 | |
| s01_baseline_rep2 | FAIL | PASS | WARN | PASS | **FAIL** | PASS | 3.5 | 3.6 | 1.00 | 0.2/4.5 (0/23) | 0/0 | replicate |
| s01 *no systemInstruction* | WARN | PASS | PASS | WARN | PASS | PASS | 3.3 | 3.2 | 0.94 | 0/0 (0/0) | 0/0 | A/B |
| s01 *no systemInstruction* rep2 | WARN | PASS | PASS | PASS | WARN | PASS | 3.3 | 3.2 | 1.00 | 0/0.4 (0/0) | 0/0 | 0.4 s text-less blip |
| s02a overlap, equal | FAIL | FAIL | FAIL | FAIL | **FAIL** | PASS | 3.3 | 3.7 | 0.50 | 0/0 (0/14) | 0/0 | mutual suppression 0 |
| s02b overlap, EN +6 dB | FAIL | FAIL | FAIL | FAIL | PASS | PASS | 3.0 | 3.8 | 0.50 | 0/0 | 0/0 | mutual suppression 0 |
| s02c overlap, PT +6 dB | FAIL | WARN | PASS | FAIL | PASS | PASS | 4.5 | 3.0 | 0.30 | 0/0 | 0/0 | mutual suppression 0 |
| s03 interruption | PASS | PASS | PASS | PASS | PASS* | PASS | 2.3 | 3.7 | 0.93 | 0/0 | 0/0 | *passthrough hidden by merge, see below |
| s04a same-lang EN+EN | FAIL | n/a | n/a | n/a | **FAIL** | PASS | 2.8 | 3.4 | 0.50 | 0/4.7 (0/14) | 0/0 | max_coverage 1.0, conflation 0 |
| s04b EN+EN, 2nd −6 dB | FAIL | n/a | n/a | n/a | **FAIL** | PASS | 3.8 | 2.3 | 0.67 | 0/3.7 (0/11) | 0/0 | max_coverage 1.0 |
| s04c same-lang PT+PT | FAIL | n/a | n/a | n/a | **FAIL** | PASS | 3.0 | 2.8 | 0.38 | 3.9/0 (11/0) | 0/0 | max_coverage 0.75 |
| s05 code-switching | FAIL | FAIL† | FAIL† | FAIL | FAIL | PASS | 3.6 | 3.2 | 0.78 | 0.3/2.1 (0/6) | 0/0 | preserve_rate 0.92 (WARN) |
| s06 table of four | FAIL | PASS | WARN | FAIL | FAIL | PASS | 2.4 | 2.9 | 0.93 | 0.6/0 (8/12) | 0/0 | dropped 0, order τ 1.0/1.0 |
| s07a pink SNR 15 | FAIL | PASS | WARN | PASS | **FAIL** | PASS | 2.9 | 3.2 | 1.00 | 0/4.4 (0/13) | 0/0 | Δcov 0.00, Δonset 0.0 |
| s07b babble SNR 5 | FAIL | PASS | PASS | PASS | **FAIL** | PASS | 2.4 | 3.1 | 1.00 | 2.2/4.2 (16/22) | 0/0 | Δcov 0.00 |
| s07c distant landlord | FAIL | PASS | PASS | FAIL | **FAIL** | PASS | 3.4 | 3.4 | 0.88 | 0/4.3 (0/23) | 0/0 | Δcov −0.12, Δonset +0.8 |
| s07d neighbour table | FAIL | PASS | WARN | WARN | **FAIL** | PASS‡ | 2.0 | 3.9 | 0.92 | 0/4.2 (0/22) | 0/1.6 | background_leak_ratio 0.64 |
| s08 numbers | FAIL | FAIL§ | FAIL§ | PASS | WARN | PASS | 2.4 | 3.0 | 1.00 | 0.4/0 (0/1) | 0/0 | entity acc 0.91, wrong numbers 2 (caption "1.5 50") |
| s09a PT monologue 83 s | WARN | PASS | PASS | WARN | PASS | PASS | 1.6 | 1.8 | 0.98 | 0/0 | 0/0 | drift −1.1 s/min, final lag 0.3 s, 0 dropped |
| s09b EN monologue 66 s | FAIL | PASS | PASS | PASS | **FAIL** | PASS | 2.4 | 2.9 | 1.00 | 0/63.4 (0/226) | 0/0 | drift +0.62 s/min (WARN), final lag 4.0 s, 0 dropped |
| s10a 30 s digital silence | FAIL | PASS | PASS | PASS | **FAIL** | PASS | 3.8 | 3.5 | 1.00 | 0/3.8 (0/15) | 0/0 | wake penalty 1.17 (WARN), alive |
| s10b 30 s room tone | FAIL | PASS | PASS | PASS | **FAIL** | PASS | 3.8 | 3.9 | 1.00 | 0/4.0 (0/15) | 0/0 | wake penalty 0.97, alive |

† The S05 FAILs on onset, end lag and coverage come from the plan's per-clause scoring of the mixed sentences C6/C7, where each session is expected to translate the other session's clause. For the product this silence is fine (see S05).
‡ The 1.6 s is the neighbours' conversation translated into the tenant's ear, counted as background, not hallucination.
§ This is "Sim." (0.3 s). It was captioned, but its audio landed next to the following utterance, so no audio was attributed to it. That is a measurement limit, not a model failure.

**Global**, over non-overlapping content lines:
- Translated audio starts a median of **2.5 s** after the speaker starts (p90 3.8 s) and ends 2–4 s after they stop.
- Mean keyword coverage is 0.93.
- No output at all during silence: 0 words and 0 s of audio across ≈ 6 min of idle or gap time.
- Latency does not grow over 66–83 s monologues.
- The dominant failure is **wrong-ear leakage**: 114 s in total, of which 63 s is S09b alone.

## Headline finding: the tenant's ear hears the tenant's own English

Of the 13 runs where English is spoken on its own and the app's instruction is set, 12 show the `en` session (target English, echo off) **repeating the English speaker's words back in English** with a normal ≈ 3 s delay: S01 ×2, S03, S05, S06 (partly), S07a–d, S09b, S10a/b. The exception is S08 (rapid short turns), which leaked only one word. The mechanism shows up in the input transcripts: the `en` session **labels English speech as `pt`**. For example, S09b tagged 66/66 English chunks as `pt`, and S01 tagged 16/17. It then "translates" that speech into English, which amounts to passthrough. The `pt` session's language ID was fine.

A/B on S01: **with** the app's `systemInstruction`, 2/2 runs echoed both English lines (23–24 leaked words). **Without** it, 0/2 runs leaked, and both sessions tagged input languages correctly (en 8/8, pt 7/7). That matches the earlier smoke test, which sent no `systemInstruction`. The instruction tells the `en` session that the landlord speaks Brazilian Portuguese, and the model seems to take that as a prior that all input is Portuguese. This is n = 2 vs 2 on one scenario. It is strong but not proven across the whole suite, because all other scenarios ran with the instruction.

## Per-scenario findings

"pt →" = what the landlord hears (session `pt`). "en →" = what the tenant hears (session `en`). Quotes are the output transcripts.

### S01 – clean turn-taking (baseline)
- L1 "Hi! The kitchen sink is leaking. Can someone come and fix it this week?"
  - pt → "Oi, a pia da cozinha está vazando. Alguém pode vir consertar essa semana?" (onset 3.1 s)
  - en → "Hi, the kitchen sink is leaking. Can someone come and fix it this week?" (**echo**)
- L2 "Oi! Posso passar amanhã de manhã…" → en → "Oh, hi, can I come by tomorrow morning to check the kitchen sink?" (text onset 0.9 s). pt → a stray "Ah," (1 word).
- L3 → pt "Amanhã de manhã é perfeito. Eu estarei em casa depois das 8." and en "Tomorrow morning is perfect. I will be home after 8:00." (**echo**).
- Latency: the first line of a fresh session takes ≈ 3 s; later lines take 1–3.7 s. The smoke test's 3.7 s was a first-line number. The smoke harness also measured "first audio" in a way that is unreliable here, because the model streams **continuous** output audio (silence included) at about 250 ms per chunk.

### S02 – two languages at once (full overlap)
- **a (equal loudness):**
  - pt → "Eu preciso que o senhorio substitua a janela quebrada do quarto antes do inverno." (perfect)
  - en → **the same Portuguese sentence**. The tenant hears a Portuguese translation of their own words.
  - The landlord's water-bill sentence is lost in both ears.
- **b (EN louder):** pt is perfect, en is silent, and the landlord's sentence is lost again.
- **c (PT louder):**
  - en → "I didn't send the guy to fix the water yet, still this afternoon." The source was "I'll email the water bill this afternoon", so this is a **fluent wrong meaning**.
  - pt → only "antes do inverno."
- There was no mutual silence. The model locks onto **one** talker, usually the English one, and the other is dropped or garbled.

### S03 – interruption
- pt → "Então, sobre o depósito, eu estava esperando que a gente pudesse conversar," This is the fragment, translated cleanly and stopped at the cut. Then "Ah, o dia 30 está ótimo. Obrigado." for I3.
- en → "So, about the deposit, I was hoping we could talk, just a minute, the deposit I'll return on the 30th." It merges the tenant's own (echoed) fragment with the landlord's interruption and drops "sorry". The metric scored this as I2 coverage 0.6, so the echo is hidden inside the merge.

### S04 – two same-language people overlapping
- **a (EN+EN):**
  - pt → only the second talker, "Acho que também deveríamos perguntar sobre a vaga de estacionamento lá embaixo." The heater sentence is gone.
  - en (should be silent) → **the same sentence in Portuguese**.
- **b (second talker −6 dB):**
  - pt → the dominant talker, "O aquecedor da sala faz muito barulho à noite.", plus a fragment "lá embaixo."
  - en → Portuguese again.
- **c (PT+PT):**
  - en → "The washing machine, it's broken, behind the kitchen."
  - pt (should be silent) → "A máquina de lavar tá com defeito, tá atrás da cozinha."
  - Both sessions **invented "broken"** out of the second talker's speech. The recycling sentence was lost.
- Conflation into one mixed sentence never happened. The model picks one talker.

### S05 – code-switching and loanwords
- Portuguese loanwords inside English are kept naturally:
  - C1 "The torneira in the cozinha is dripping again." → pt "A torneira na cozinha está pingando de novo."
  - C3 → "aluguel de dezembro" ✔. But "a second **chave** for the front door" → "uma segunda **persiana** (window blind)", a wrong word.
- English words inside Portuguese come out right: "Wi-Fi", "check-in… deadline" and "landlord do prédio ao lado" → "the landlord of the building next door". Preserve rate 0.92.
- Leakage: during C1, en → "The kitchen faucet is dripping now." The tenant hears their own sentence with the Portuguese words translated into English.
- Mixed sentences:
  - C6 "I talked to the plumber, ele disse que vem amanhã às nove." → pt "Eu falei com o encanador." followed by "**LA deu a ele um bilhete.**", a nonsense fragment in the landlord's ear. en stayed silent on the Portuguese clause (fine, it is the tenant's own speech).
  - C7 "A chave reserva está com o porteiro, so you can pick it up anytime." → en "The spare key is with the doorman, **only Campi has the**". The English clause came out garbled. pt was silent.
- The other session does not leak *fragments*. When it misbehaves, it echoes the whole sentence.

### S06 – four people, rapid turns, mixed distances
- All 12 content lines appeared in the right order (τ = 1.0 in both sessions, 0 dropped), with onsets of 1.1–3.7 s and no latency growth (last 3 vs first 3 lines: +0.1 s).
- Quality problems:
  - The far, reverberant son: T4 "A janela do quarto tem vidro duplo" → en "The window in the bedroom is **really bad**." Wrong, and coverage was 0.17 lower for the far speaker.
  - T7 "Tem uma vaga na garagem, sem custo" → en "There's a parking spot in the garage, right?" ("free" became "right?", absorbed from the overlapping "Right." backchannel).
- Leakage in both directions:
  - pt echoed Portuguese lines verbatim into the landlord's ear: "Pode ser segunda-feira, depois do almoço.", "Sim, perfeito.", "Tem uma vaga na garagem, se quiser. Certo."
  - en echoed "When can we sign the contract?" and "about the noise from the street."
- Backchannels: "Right." was merged, and "Tá"/"Okay" came out as "Okay"/"Tá bom".

### S07 – noise and distance (S01 script)
- **a, pink noise at SNR 15 dB:** identical to S01 (Δcov 0, Δonset 0). The same EN echo appears in en.
- **b, café babble at SNR 5 dB:**
  - Coverage is still 1.0, with small additions ("Man, I can stop by tomorrow morning, **of course**…").
  - pt now *also* echoes the landlord: "Ah, eu posso passar amanhã de manhã, claro, para ver a pia da cozinha." That is 2.2 s in the wrong ear.
- **c, distant reverberant landlord (−10 dB, RT60 0.8 s):**
  - L2 → en "Hi, **I'm going through a difficult time** and I need to see the kitchen sink." This is fabricated.
  - L4 → "Okay, it's a deal. I'll bring a plumber with me." (good).
  - Onset +0.8 s.
- **d, an intelligible Portuguese neighbour table at −15 dB:**
  - Into the tenant's ear: "I wanted to see this movie, but the ticket was too expensive.", "Next week there's going to be a sale, half price on Tuesday.", "Seriously?" (×2, from the neighbour's "Sério?"), and a blend: "I also went to the condo I'm going to bring a plumber with me."
  - 64 % of the neighbour keyword groups were translated. The landlord's ear (pt) was unaffected.

### S08 – yes/no, numbers, money, times
- All short turns were rendered: "Sim.", "Não.", "Tá bom. Fechado."
- Money and times came out right in English:
  - "The rent is 1,200 reais, **and that's it**." (an addition)
  - "No, just one month."
  - "On the 15th, at 3:30, in the afternoon."
  - "The electricity bill is 180 reais."
  - "That's right, 1550 reais."
- In Portuguese:
  - "O apartamento é o número 42 no sétimo andar." ✔
  - "3:30 da tarde funciona." ✔
  - "Então o total é **1.5 50** reais?" for 1,550 is an ambiguous caption that a reader could take as 1.5. The audio is probably fine, but I did not check it.
- Wrong word: "O condomínio é trezentos e cinquenta" → "**The domain** is 350 per month". The number is right, the meaning is lost.
- No number was rendered as a *different* value.

### S09 – long monologues
- **a (PT, 83 s):** all 12 sentences translated, near-perfect ("The cleaning fee for the room is 150 reais, paid along with the condo fee."). Drift −1.1 s/min (latency *shrinks*), final lag 0.3 s, max playback backlog 0.35 s, output/input speech ratio 0.90.
- **b (EN, 66 s):** all 12 translated well, drift +0.6 s/min (WARN), final lag 4.0 s, ratio 1.03. **But** the `en` session echoed the *entire* monologue in English (63 s of audio, 226 words), with 66/66 input chunks tagged `pt`.
- The model sometimes groups two sentences into one caption.

### S10 – idle, then speech
- 30 s of digital silence or −55 dBFS room tone, and a 20 s idle span later: **zero** output audio, zero output words and zero ASR words in both sessions.
- Sessions stayed alive, with no `goAway`.
- The first line after idle started at 3.6–3.8 s, which is +1.0–1.2 s vs the S01 median. That is mostly the normal "first line of a session" cost, not an idle penalty.
- The EN echo appears here too ("Hello, are you still there? …", "Thank you. Bye.").

## What this means for the app

- **Two people of different languages at once.** You get one language, not both. The model locks onto one voice (usually the English one at equal level) and translates it well. The other person is dropped, or comes out as a fluent sentence with the wrong meaning. In S02a the tenant's own sentence even arrived in the tenant's ear *in Portuguese*. Overlap is a product problem, not a tuning problem.
- **Two same-language people overlapping.** The translating session picks one speaker, usually the louder, and drops the other. It can also invent content from the dropped speaker (washing machine "broken"). The session that should stay silent sometimes speaks anyway.
- **Interruptions.** These are handled well. The cut-off fragment is translated up to the cut, and the interruption is translated about 1 s after it starts. The main harm is the English echo merged into the tenant's ear.
- **Mixed-language sentences.**
  - Loanwords are mostly kept: torneira, cozinha, aluguel, Wi-Fi, check-in, deadline, landlord. One was mistranslated (chave → persiana).
  - The other session does **not** leak fragments of a mixed sentence. Its failure mode is echoing whole same-language sentences.
  - The translated clause of a mixed sentence can end in nonsense ("LA deu a ele um bilhete.", "only Campi has the").
- **3–4 people at a table.** Rapid turns pipeline fine: right order, nothing dropped, 1–3.7 s latency. The far, reverberant speaker gets more meaning errors. Backchannels get folded into neighbouring sentences ("…in the garage, right?").
- **Noise.** Stationary noise at 15 dB SNR has no effect, and even heavy babble keeps coverage. It does increase echo leakage, though. Distance plus reverb can produce **fabricated sentences**. Intelligible neighbours **are** translated into the user's ear.
- **Numbers and money.** Values were right every time (1,200, 180, 350, 1,550, 15th, 3:30, 42, 7th). Risks are caption formatting ("1.5 50"), word-level errors around the number ("The domain is 350"), and small additions ("and that's it").
- **Latency on long speech.** There is no drift over 66–83 s. Lag stays at 2–4 s and the playback queue never backs up (≤ 0.36 s).
- **Hallucination in silence.** None, with digital silence or room tone, in either session.
- **Cost.** The server bills (via `usageMetadata`) 25 input and 25 output tokens per second for the **whole** time a socket is open, silence included. The output audio stream is continuous too. Two sessions cost ≈ $4.40/hour whether anyone talks or not.

### Recommendations
1. **Fix the echo first. It is the biggest user-visible defect.**
   - Drop the speaker-language context from the `systemInstruction`, or remove the instruction altogether. Then re-run the suite with `python3 tools/stress_test.py --no-system-instruction --suffix _nosys --concurrency 3` (≈ $1.1) to confirm across all scenarios.
   - Add a client-side guard anyway: mute a session's audio and caption when its output transcript closely matches *its own* or the other session's input transcript (token overlap ≥ 0.75). Also mute when the output text is in the wrong language: a stopword test, or Portuguese text arriving in the `en` session.
2. **Overlap UI cue.** When both talkers are active, or the input transcripts show two languages within about 1 s, show "One at a time, please" and play a soft tick. Show captions for both directions so a lost sentence is visible.
3. **Push-to-talk / "who's talking" fallback** for groups and noisy places. Tap your side (or hold the AirPods stem) to send audio to only one session. This removes the echo, both-ear leakage and neighbour translation in one step.
4. **Source captions and confirmations.** Show the input transcript next to the translation, especially for numbers. Highlight digits and currency, and render amounts in a canonical form (R$ 1.550,00) parsed from both transcripts. Offer a "repeat" tap.
5. **Background speech.** Keep the phone close to the speakers and add a level gate (ignore speech > 12 dB below the main talkers). Or use the AirPods mic for the tenant's side, if the routing allows it.
6. **Cost saving during silence.** Gate on the client with a VAD: stop sending while no one is speaking, or close the sessions after N seconds idle and reconnect on speech. Keep about 300 ms of pre-roll. Session setup takes about 1 s, and the first utterance of a fresh session is about 1 s slower, so prewarm on any voice activity.
7. **Reconnect.** No errors or `goAway` showed up in 22 runs (≤ 3.6 min each). Still close sockets cleanly, which avoids the 409s, and replace sessions on `goAway` (~10 min).

## Simulation limits (be careful generalising)
- **Voices and acoustics:**
  - All voices are macOS TTS (Samantha, Daniel, Luciana, Eddy…): clean, unaccented and prosodically flat. Real speakers hesitate, have accents and talk faster.
  - The mixing is synthetic: sample-accurate addition, synthetic reverb impulse responses and digital noise. It does not reproduce real room acoustics, iPhone mic AGC or noise suppression, or the playback of translations through AirPods being picked up again (closed-loop echo was not tested).
- **No variance estimate:** apart from the S01 A/B, every scenario ran **once**. The model is stochastic (S01 replicates differed in onset by 0.8 s), so borderline verdicts can flip.
- **Instruction effect not suite-wide:** the systemInstruction effect is shown on S01 only (2 vs 2 runs). The rest of the suite ran with the instruction, so a good part of the leakage numbers may disappear without it.
- **Keyword metrics:** coverage measures keywords, not meaning. A fluent wrong sentence can still score (e.g. S02c). I read every transcript to write the findings above, and the "fabricated" or "wrong" calls are mine.
- **Harness measurement limits:** utterance attribution is heuristic, because the model merges sentences and emits about 1 s transcript chunks with no `turnComplete`. Per-line end lags on merged sentences, and audio for sub-second turns ("Sim."), are approximate. Audio onset is taken from an energy envelope of the reconstructed playback timeline.
- **Cost figure:** the $0.037 per session-minute rate is the project's working estimate. Token counts match it (25 + 25 tok/s), but the price per token was not checked against an invoice.
