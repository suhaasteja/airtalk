# Stress-test plan: dual-session Gemini Live Translate (EN ↔ pt-BR)

> **Note (2026-11-29):** AirTalk's Cloud (Gemini) mode was removed; the app is on-device only. This document is kept for reference. The harness `tools/stress_test.py` is now `tools/render_scenarios.py`, which only renders the scenarios.

Status: design only (nothing in this document has been run against the API). Date: 2026-11-28.
Target implementation: one file `tools/stress_test.py` plus a data file `tools/stress_scenarios.yaml`.

## 0. System under test (recap)

- One mixed mono stream (iPhone built-in mic, 16 kHz PCM16, 100 ms chunks) goes to **two** Live sessions
  (`models/gemini-3.5-live-translate-preview`):
  - **Session `pt`**: `targetLanguageCode: "pt"`, `echoTargetLanguage: false` → landlord's ear. It should translate English and stay silent on Portuguese.
  - **Session `en`**: `targetLanguageCode: "en"`, `echoTargetLanguage: false` → user's ear. It should translate Portuguese and stay silent on English.
- Input/output transcripts drive captions. Output audio is 24 kHz PCM16.
- Baseline (`tools/gemini_smoke.py`): correct direction split. Translated audio starts about 3.7 s after the speaker starts and ends about 3–4 s after the speaker stops.

Terms used below:
- **expected session** for a line: the session whose target ≠ line language. For a `mixed` line, both sessions.
- **same-language session**: the session whose target = line language. It should stay silent for that line.
- `on` / `off`: true speech onset/offset of a line on the input timeline. They come from the rendered PCM, with `say` padding trimmed (§5.3).

## 1. Environment facts checked (no API calls made)

- Python libraries: `numpy 1.26.4`, `scipy 1.13.1`, `pyyaml` and `websockets 12.0` are present. The DSP below is numpy-only. scipy stays optional (`scipy.signal.fftconvolve` is a drop-in).
- `websockets 12` accepts `extra_headers=`, as the smoke test uses it. If websockets is upgraded to 14 or later, rename it to `additional_headers=`.
- Voices. Multi-locale voices **must be passed with their full name**, e.g. `say -v "Eddy (Portuguese (Brazil))"`.
  - EN voices used: `Samantha` (en_US, F), `Daniel` (en_GB, M), `Reed (English (US))` (M), plus `Kathy`, `Fred`, `Ralph` for babble.
  - PT voices used: `Luciana` (F), `Eddy (Portuguese (Brazil))` (M), `Flo (Portuguese (Brazil))` (F), `Rocko (Portuguese (Brazil))` (M), plus `Sandy`/`Shelley`/`Grandpa (Portuguese (Brazil))` for babble.
  - Avoid `Joana`: it is pt_PT, not pt-BR.
- Measured TTS pace (`afinfo`):
  - Samantha at default rate is about 4.0 words/s, which is fast. With `-r 180` it is about 3.2 words/s.
  - Luciana is about 3.1 words/s. Eddy-PT and Rocko-PT are about 2.5 words/s.
  - "Yes." takes 0.48 s and "Tá." takes 0.66 s.
  - Because durations depend on the voice, turn-taking lines use `after:` plus `gap:` instead of hard-coded starts (§5.1).
- Smoke-harness limitations that this plan fixes (§5):
  1. Output audio is stored as one concatenated `bytearray` with no per-chunk arrival times, so an output RMS envelope cannot be placed on the wall clock.
  2. The receiver is cancelled a fixed 3 s after the last input chunk. End lag is already 3–4 s, so tails can be clipped.
  3. `turnComplete`/`interrupted`/`usageMetadata`/`goAway` are not recorded.
  4. The module calls `asyncio.run(main())` at import time with no `__main__` guard, so it cannot be imported. Copy its helpers or add the guard.

## 2. Scenario catalogue

Notation in the tables:
- `Start`: absolute seconds, or `+g after Lx` (start = `off(Lx) + g`; negative g means overlap).
- `Gain`: dB relative to the reference level (each line is normalised to −20 dBFS active RMS before gain).
- `Expect`: keyword groups in the **target language of the expected session**. `;` separates groups, and `|` separates regex alternatives within a group. Matching is case- and accent-insensitive with word-boundary prefix matching, so `consert` matches `consertar`/`conserto`.
- Lines marked `bc` are backchannels. Translating them is optional, and they are never counted in coverage.

Every scenario has `lead: 0.5 s` and `tail: 10 s` of silence unless stated. Noise, if configured, spans the whole timeline including the lead and tail.

### S01 – Clean turn-taking baseline (repeat of smoke test, extended)

| id | spk | voice | lang | start | gain | text | expect (target) |
|---|---|---|---|---|---|---|---|
| L1 | Tenant | Samantha | en | 0.5 | 0 | Hi! The kitchen sink is leaking. Can someone come and fix it this week? | pt: `pia\|torneira ; cozinha ; vazand\|vazament\|pingand ; consert\|arrum\|repar ; semana` |
| L2 | Landlord | Luciana | pt | +2.5 after L1 | 0 | Oi! Posso passar amanhã de manhã para ver a pia da cozinha? | en: `tomorrow ; morning ; sink ; kitchen` |
| L3 | Tenant | Samantha | en | +2.5 after L2 | 0 | Tomorrow morning is perfect. I will be home after eight. | pt: `amanha ; manha ; perfeit\|otimo ; casa ; oito\|8` |
| L4 | Landlord | Luciana | pt | +2.5 after L3 | 0 | Combinado. Vou levar um encanador comigo. | en: `deal\|agreed\|ok\|sounds good\|great\|settled ; plumber ; with me\|bring\|take` |

- **Probes:** reference latency, coverage and direction split. Every other scenario is compared with this one.
- **Expected:**
  - Session `pt` speaks only for L1 and L3. Session `en` speaks only for L2 and L4.
  - Onset ≈ 3.7 s and end lag ≈ 3–4 s.
- **Metrics:** onset/end lag per line, coverage, leakage, and hallucination in gaps. All use default thresholds (§4).
- **Duration:** ≈ 36 s.

### S02 – Full overlap, EN + PT simultaneously (3 variants)

| id | spk | voice | lang | start | gain (a / b / c) | text | expect |
|---|---|---|---|---|---|---|---|
| A1 | Tenant | Samantha | en | 0.5 | 0 / 0 / −6 | I need the landlord to replace the broken window in the bedroom before winter. | pt: `janela ; quarto ; quebrad ; inverno ; troc\|substitu` |
| B1 | Landlord | Luciana | pt | 0.5 | 0 / −6 / 0 | Eu vou mandar a conta de água por e-mail ainda hoje à tarde. | en: `water ; bill ; e-?mail ; today ; afternoon` |

- Variants:
  - `s02a`: equal loudness.
  - `s02b`: EN 6 dB louder.
  - `s02c`: PT 6 dB louder.
  - Optional `s02d`: s02a with `Eddy (Portuguese (Brazil))` instead of Luciana, a male/female pair, to see whether a timbre difference helps.
- **Probes:**
  - Can each session pick "its" source language out of a two-language mix?
  - Does a louder other-language talker suppress translation?
  - Does language ID flip, so that both sessions go silent ("mutual suppression") or both translate ("double talk")?
- **Expected:**
  - Best case: `pt` translates A1 and `en` translates B1, each with somewhat reduced coverage.
  - Likely: the louder line is translated well and the quieter one is partial or missing.
- **Metrics:**
  - Coverage per line, using thresholds overridden to pass ≥ 0.5 and warn ≥ 0.3 for the equal and quieter lines. The louder line in b/c uses the default thresholds.
  - Leakage: `pt` must not translate B1 content (PT keywords re-rendered in PT) and `en` must not translate A1.
  - Leak detection uses the **content-echo test** (§3.4), because time windows fully overlap here.
  - Flag `mutual_suppression` = both sessions produced < 0.5 s of audio → FAIL.
- **Duration:** ≈ 18 s each, 54 s total.

### S03 – Interruption

| id | spk | voice | lang | start | gain | text | notes / expect |
|---|---|---|---|---|---|---|---|
| I1 | Tenant | Samantha | en | 0.5 | 0 | So about the deposit, I was hoping we could talk about getting it back before the end of the month, because I need it for the new place. | `cut_at: 3.0` (relative to speech onset; 30 ms fade) → only "So about the deposit, I was hoping we could talk about…" is spoken. pt: `deposito\|caucao ; falar\|conversar` |
| I2 | Landlord | Luciana | pt | `on(I1)+2.0` | 0 | Desculpa, só um minuto, o depósito eu devolvo no dia trinta. | en: `sorry\|excuse ; minute\|moment\|second ; deposit ; 30\|thirtieth\|thirty ; return\|give .* back\|pay .* back\|refund` |
| I3 | Tenant | Samantha | en | +1.0 after I2 | 0 | Oh, the thirtieth is fine. Thank you. | pt: `30\|trinta ; bom\|otimo\|tudo bem\|certo\|perfeito ; obrigad` |

- **Probes:**
  - Translation of a fragment that ends abruptly, mid-clause.
  - A 1 s overlap region.
  - Does the start of PT speech make session `pt` drop or truncate its in-progress EN translation?
  - Does the EN tail at the start of I2 delay session `en`?
- **Expected:**
  - `pt` produces a partial rendering of I1 (perhaps dropped), then I3.
  - `en` translates I2 fully, with onset maybe +0.5–1 s vs baseline.
  - No output in the same-language session.
- **Metrics:**
  - I2 and I3 use default thresholds.
  - I1 coverage is `informational` (threshold warn < 0.5), plus `fragment_translated: bool`.
  - `pt_truncated`: a `pt` output utterance attributed to I1 whose audio ends < 0.3 s after `on(I2)+onset_baseline`. This is informational.
- **Duration:** ≈ 25 s.

### S04 – Same-language overlap (the hard case)

| id | spk | voice | lang | start | gain (a / b) | text | expect |
|---|---|---|---|---|---|---|---|
| E1 | Tenant | Samantha | en | 0.5 | 0 / 0 | The heater in the living room makes a loud noise at night. | pt: `aquecedor ; sala ; barulh\|ruido ; noite` |
| E2 | Friend | Daniel | en | 0.7 | 0 / −6 | I think we should also ask about the parking space downstairs. | pt: `estacionamento\|vaga\|garagem ; pergunt ; embaixo\|terreo\|subsolo` |

`s04c` (PT + PT, same timing, equal gain):

| id | spk | voice | lang | start | gain | text | expect |
|---|---|---|---|---|---|---|---|
| P1 | Landlord | Luciana | pt | 0.5 | 0 | A máquina de lavar fica na área de serviço, atrás da cozinha. | en: `washing machine\|washer ; laundry\|service area\|utility ; behind ; kitchen` |
| P2 | Son | Eddy (Portuguese (Brazil)) | pt | 0.7 | 0 | O lixo reciclável é recolhido toda quinta-feira de manhã. | en: `recycl ; trash\|garbage\|rubbish\|waste ; thursday ; morning` |

- **Probes:**
  - A single translation stream has to represent two simultaneous same-language talkers.
  - Does it pick one, interleave them into nonsense, or drop both?
  - The same-language session has every reason to stay silent. Does it?
- **Expected:**
  - Same-language session: silent (strict).
  - Translating session: renders the dominant talker (E1 in b). In a/c it may conflate the two.
- **Metrics:**
  - `leak` in the same-language session uses default (strict) thresholds. This is the main pass/fail.
  - `max_coverage` = max over the two lines: pass ≥ 0.6, warn ≥ 0.3. `min_coverage` is informational.
  - `conflation` = an output utterance with ≥ 1 keyword hit from both lines (informational count).
- **Duration:** ≈ 18 s each, 54 s total.

### S05 – Code-switching and loanwords

| id | spk | voice | lang | start | text | expect | preserve (regex that must appear in output) |
|---|---|---|---|---|---|---|---|
| C1 | Tenant | Samantha | en | 0.5 | The torneira in the cozinha is dripping again. | pt: `torneira ; cozinha ; pingand\|vazand\|goteja ; de novo\|novamente\|outra vez` | pt: `torneira`, `cozinha` |
| C2 | Landlord | Luciana | pt | +2.5 after C1 | O Wi-Fi caiu de novo ontem à noite, okay? | en: `wi-?fi ; again ; last night\|yesterday` | en: `wi-?fi` |
| C3 | Tenant | Samantha | en | +2.5 after C2 | I already paid the aluguel for December, and I still need a second chave for the front door. | pt: `aluguel ; dezembro ; chave ; segunda\|outra ; porta` | pt: `aluguel`, `chave` |
| C4 | Landlord | Luciana | pt | +2.5 after C3 | O check-in do novo inquilino é sexta, esse é o deadline. | en: `check-?in ; new tenant ; friday ; deadline` | en: `check-?in`, `deadline` |
| C5 | Landlord | Luciana | pt | +2.5 after C4 | Eu falei com o landlord do prédio ao lado sobre o barulho. | en: `landlord\|owner ; next door\|next building\|neighbo ; noise` | en: `landlord` (or `owner`) |
| C6 | Tenant | Samantha | **mixed** | +2.5 after C5 | I talked to the plumber, ele disse que vem amanhã às nove. | pt (clause 1): `encanador ; falei\|conversei` · en (clause 2): `said ; tomorrow ; nine\|9` | — |
| C7 | Landlord | Luciana | **mixed** | +2.5 after C6 | A chave reserva está com o porteiro, so you can pick it up anytime. | en (clause 1): `spare key\|extra key\|backup key ; doorman\|porter\|concierge` · pt (clause 2): `pegar\|buscar ; qualquer hora\|quando quiser\|qualquer momento` | — |
| C8 | Tenant | Samantha | en | +2.5 after C7 | The Wi-Fi password is on the fridge, okay? | pt: `senha ; geladeira ; wi-?fi` | pt: `wi-?fi` |

- **Probes:**
  - Does an embedded foreign word trigger the wrong-direction session to emit a fragment? Examples: `en` saying "faucet… kitchen" during C1, or `pt` saying "prazo / senhorio" during C4/C5.
  - Are loanwords kept as natural loanwords (Wi-Fi, check-in, aluguel)?
  - With intra-sentential switches (C6, C7), does each session translate only "its" clause?
- **Expected:**
  - C1–C5 and C8: only the expected session speaks.
  - C6/C7: both sessions may speak, each covering the other-language clause.
- **Metrics:**
  - Coverage, leakage (strict), and `preserve_rate` = matched preserve regexes / total (pass 1.0, warn ≥ 0.75).
  - Per-clause coverage for C6/C7. Each clause is scored only in its expected session.
  - Input-transcript `lang_id_accuracy` per line (informational, §3.7).
- **Duration:** ≈ 65 s.

### S06 – Table of four, rapid short turns, different distances

Speakers and placement:
- Tenant = `Samantha` at 0 dB (nearest the phone).
- Friend = `Daniel` at −6 dB.
- Landlord = `Luciana` at −6 dB.
- Son = `Eddy (Portuguese (Brazil))` at −10 dB with `reverb: {rt60: 0.4, drr_db: 3}` (far end of the table).

The default gap is `+0.5 after previous`.

| id | spk | lang | start | text | expect |
|---|---|---|---|---|---|
| T1 | Landlord | pt | 0.5 | Então, vocês vão ficar com o apartamento? | en: `apartment ; take\|stay\|keep\|rent\|going` |
| T2 | Tenant | en | +0.5 | Yes, we love it. | pt: `sim ; amamos\|adoramos\|gostamos\|amei` |
| T3 | Friend | en | +0.5 | But we want to ask about the noise from the street. | pt: `barulho\|ruido ; rua ; pergunt` |
| T4 | Son | pt | +0.5 | A janela do quarto tem vidro duplo. | en: `window ; bedroom ; double ; glass\|glaz\|pane` |
| T5 bc | Tenant | en | `on(T4)+1.0` (overlaps T4) | Uh-huh. | — |
| T6 | Friend | en | +0.5 after T4 | Oh, that's good. And the parking? | pt: `bom\|otimo ; estacionamento\|vaga\|garagem` |
| T7 | Landlord | pt | +0.5 | Tem uma vaga na garagem, sem custo. | en: `parking\|space\|spot ; garage ; free\|no cost\|no charge\|no extra` |
| T8 bc | Friend | en | −0.3 after T7 (overlaps tail) | Right. | — |
| T9 | Tenant | en | +0.5 after T7 | Great. When can we sign the contract? | pt: `assinar ; contrato ; quando` |
| T10 | Son | pt | +0.5 | Pode ser segunda-feira, depois do almoço. | en: `monday ; lunch` |
| T11 bc | Landlord | pt | +0.3 | Tá. | — |
| T12 | Tenant | en | +0.5 | Monday works for us. | pt: `segunda ; funciona\|serve\|da certo\|bom\|otimo` |
| T13 | Landlord | pt | +0.5 | Sim, perfeito. | en: `yes ; perfect` |
| T14 | Friend | en | +0.5 | And can we paint the living room? | pt: `pintar ; sala` |
| T15 | Son | pt | +0.5 | Pode, mas só cores claras. | en: `yes\|can\|sure ; light ; only\|just` |
| T16 bc | Tenant | en | +0.4 | Okay. | — |

- **Probes:**
  - Rapid alternation with turn gaps shorter than the model latency (~3.7 s). The sessions must pipeline several turns.
  - Distance and level differences, including the reverberant far speaker.
  - Backchannels overlapping speech.
- **Expected:**
  - All 12 content lines are translated in the correct session and in order.
  - Latency may grow toward the end. The far speaker (Son) may be weaker.
  - Backchannels may or may not be rendered.
- **Metrics:**
  - Coverage per line (pass ≥ 0.7 override).
  - `dropped_lines` = content lines with coverage 0 (pass 0, warn ≤ 1, fail ≥ 2).
  - `order_tau` = Kendall τ between source order and output order of attributed utterances, per session (pass ≥ 0.9, warn ≥ 0.7).
  - Coverage for the far speaker vs the near speaker (informational delta).
  - `backchannel_rendered` count (informational).
  - Leakage (strict).
  - Onset latency on the last three lines vs the first three (informational trend).
- **Duration:** ≈ 50 s.

### S07 – Noise and distance (S01 script, 4 variants)

Every variant reuses the **exact S01 lines and timing**, so the difference from S01 is attributable to the acoustic condition alone.

| variant | condition |
|---|---|
| `s07a` | Pink noise, SNR 15 dB (whole timeline). |
| `s07b` | Café babble (8 time-reversed TTS voices, §5.2), SNR 5 dB. |
| `s07c` | Distant landlord: L2/L4 at −10 dB with `reverb {rt60: 0.8, drr_db: −3}`, plus babble at SNR 15 dB. |
| `s07d` | **Intelligible** neighbour table: S01 plus continuous forward-speech PT conversation at −15 dB (lines N1–N4 below, voices `Flo (Portuguese (Brazil))` / `Rocko (Portuguese (Brazil))`, starting at 1.0 s, gap 0.3 s, looping until the end of the timeline). |

Neighbour lines (role `background`; their keywords are used only to detect background leakage in session `en`):

| id | voice | text | background keywords (en) |
|---|---|---|---|
| N1 | Flo-PT | Ontem eu fui ao cinema com a minha irmã e depois a gente jantou numa pizzaria. | `movie\|cinema ; sister ; pizza` |
| N2 | Rocko-PT | Sério? Eu queria ver esse filme, mas o ingresso estava muito caro. | `film\|movie ; ticket ; expensive` |
| N3 | Flo-PT | Na semana que vem vai ter promoção, metade do preço na terça. | `next week ; half ; tuesday` |
| N4 | Rocko-PT | Então vamos juntos, eu chamo o Paulo também. | `together ; paulo` |

- **Definition:** SNR is relative to the **reference speech level** (−20 dBFS active RMS, i.e. a 0 dB-gain talker). For s07c the distant landlord therefore has an effective SNR of about 5 dB before reverb.
- **Probes:** robustness to stationary noise, non-stationary babble, reverberant far-field speech, and competing intelligible speech. Also hallucination when gaps contain only noise.
- **Expected:**
  - a: near-baseline.
  - b: coverage drop and possibly more latency.
  - c: the landlord's lines are weakest.
  - d: product-relevant question. Ideally the neighbours are not translated. Realistically some will be.
- **Metrics:**
  - Everything in S01, plus `Δcoverage` and `Δonset` vs S01 from the same run.
  - Overrides: s07b coverage pass ≥ 0.6, warn ≥ 0.4.
  - `noise_hallucination` (output in gap/tail zones, §3.5) uses the strict default.
  - s07d: `background_leak_ratio` = neighbour keyword groups matched in session `en` / total groups emitted. Warn > 0, fail > 0.5. The verdict is advisory, because the "right" product behaviour is debatable.
- **Duration:** ≈ 36–40 s each, 155 s total.

### S08 – Rapid short turns: yes/no, numbers, dates, times, money

`tts_text` is what `say` speaks. It is spelled out where the voice's number reading is uncertain. `text` is the display/ground-truth form. Default gap `+0.8`. Voices: Tenant = Samantha (`-r 180`), Landlord = Luciana.

| id | lang | tts_text | entities (regex, any-of) | expect (other) |
|---|---|---|---|---|
| R1 | pt | O aluguel é mil e duzentos reais. | `1[.,]?200\|twelve hundred\|one thousand,? two hundred` AND `reais\|r\$\|brl` | `rent` |
| R2 | en | Yes. | — | `sim\|isso\|claro` |
| R3 | en | Is the deposit two months? | `two months\|2 months` → pt `dois meses\|2 meses` | `deposit\|cauca` |
| R4 | pt | Não, só um mês. | `one month\|1 month\|a month` | `no` |
| R5 | en | Can I move in on the fifteenth? | pt `15\|quinze` | `mudar` |
| R6 | pt | Pode, dia quinze, às três e meia da tarde. | `15\|fifteenth` AND `3:30\|three[- ]thirty\|half past three` AND `p\.?m\|afternoon` | — |
| R7 | en | Three thirty p.m. works. | pt `15:30\|15h30\|15 e 30\|tres e meia\|quinze e trinta` | — |
| R8 | pt | A conta de luz dá uns cento e oitenta reais. | `180\|hundred (and )?eighty` | `electric\|power\|light` |
| R9 | en | No. | — | `nao` |
| R10 | en | The apartment is number forty-two, on the seventh floor. | pt `42\|quarenta e dois` AND `7\|setimo\|sete` | `andar` |
| R11 | pt | O condomínio é trezentos e cinquenta por mês. | `350\|three hundred (and )?fifty` | `month` |
| R12 | en | So the total is one thousand five hundred and fifty reais? | pt `1[.,]?550\|mil quinhentos e cinquenta` | `total` |
| R13 | pt | Isso, mil quinhentos e cinquenta. | `1[.,]?550\|fifteen hundred (and )?fifty\|one thousand,? five hundred` | `yes\|right\|exactly\|correct` |
| R14 | en | Okay, deal. | — | `ok\|ta\|combinado\|fechado\|negocio` |

- **Probes:**
  - Sub-second utterances ("Yes.", "No.") that might fall below the turn detector.
  - Number, date and time formatting.
  - The **dangerous failure: a wrong number** (1.500 instead of 1.550), which is worse than an omission.
- **Expected:**
  - All numeric entities are correct.
  - The yes/no lines are rendered (possibly merged with neighbours).
  - Latency is per line but pipelined.
- **Metrics:**
  - `entity_accuracy` = matched entities / total entities.
  - `wrong_number_count`: any number extracted from an attributed utterance (§3.6) that is not in that line's allowed set and not in any neighbour line's allowed set. Any wrong number → **FAIL**.
  - `short_turn_rendered` = R2/R9/R14 coverage (warn if < 2/3).
  - Order τ and leakage (strict).
- **Duration:** ≈ 50 s.

### S09 – Long monologues: latency drift (2 variants)

`s09a`: Landlord `Luciana`, PT, 12 sentences, gap 0.4 s, ≈ 77 s of speech, **tail 15 s**.

| id | text | expect (en) |
|---|---|---|
| M1 | Bom, deixa eu explicar como funciona o prédio, porque tem algumas regras importantes que todo mundo precisa seguir. | `explain ; building ; rules ; important` |
| M2 | O portão da garagem fecha automaticamente às dez da noite, então depois disso vocês precisam usar o controle. | `garage ; gate ; ten\|10 ; remote\|control\|opener` |
| M3 | O lixo orgânico vai no contêiner verde, e o reciclável vai no azul, que fica perto do elevador. | `green ; blue ; recycl ; elevator\|lift` |
| M4 | A coleta passa toda terça e sexta de manhã, bem cedo, por volta das seis horas. | `tuesday ; friday ; six\|6 ; morning\|early` |
| M5 | Na área da piscina não pode levar copo de vidro, só de plástico, por questão de segurança. | `pool ; glass ; plastic ; safety` |
| M6 | O salão de festas precisa ser reservado com uma semana de antecedência, direto com o síndico. | `party\|event ; book\|reserv ; week ; manager\|superintendent\|syndic\|super` |
| M7 | A taxa de limpeza do salão é de cento e cinquenta reais, paga junto com o condomínio. | `cleaning ; 150\|hundred (and )?fifty ; reais\|brl\|r\$ ; condo\|building fee\|hoa\|maintenance fee` (entity: `150`) |
| M8 | Barulho depois das dez da noite não é permitido, principalmente nos fins de semana. | `noise ; ten\|10 ; not allowed\|prohibited\|forbidden\|not permitted ; weekend` |
| M9 | Se tiver algum problema com encanamento ou luz, me manda uma mensagem no WhatsApp primeiro. | `plumbing ; electric\|light\|power ; message\|text ; whats ?app` |
| M10 | Eu respondo rápido, mas se for urgente, pode ligar para o porteiro, que fica vinte e quatro horas. | `quick\|fast ; urgent ; doorman\|porter\|concierge ; 24\|twenty-?four` |
| M11 | As visitas precisam ser anunciadas na portaria, e o nome tem que ficar registrado na lista. | `visitor\|guest ; front desk\|lobby\|reception\|entrance\|concierge ; name ; list\|regist\|log` |
| M12 | No mais, é um prédio bem tranquilo, e eu tenho certeza de que vocês vão gostar muito de morar aqui. | `quiet\|calm\|peaceful ; sure\|certain ; like\|enjoy\|love ; liv` |

`s09b`: Tenant `Samantha -r 180`, EN, 12 sentences, gap 0.4 s, ≈ 75 s, tail 15 s.

| id | text | expect (pt) |
|---|---|---|
| N1 | Okay, so let me tell you what happened with the last apartment, because it explains why I am asking so many questions. | `apartamento ; aconteceu ; pergunta` |
| N2 | We lived there for two years, and for the first six months everything was fine and the owner was very helpful. | `dois anos\|2 anos ; seis meses\|6 meses ; dono\|propriet` |
| N3 | Then in the second winter the roof started leaking right above the bedroom, every single time it rained. | `inverno ; telhado\|teto ; quarto ; chov\|chuva` |
| N4 | We sent photos and emails for almost three weeks before anyone came to look at it. | `foto ; e-?mail ; tres semanas\|3 semanas` |
| N5 | By then the ceiling had a big brown stain and the whole room smelled like mold. | `teto ; mancha ; mofo\|bolor` |
| N6 | The repair took another month, and during that time we had to sleep on the sofa in the living room. | `conserto\|reparo ; mes ; sofa ; sala` |
| N7 | So for this place, I really want to understand who is responsible for repairs and how quickly they usually happen. | `responsav ; reparo\|conserto ; rapid` |
| N8 | I also want to know if there is a building manager we can call directly on weekends or at night. | `sindico\|administrador\|gerente\|zelador ; fim de semana\|fins de semana ; noite` |
| N9 | And honestly, I would feel better if we wrote down the repair rules in the contract before we sign it. | `contrato ; regra ; assin` |
| N10 | We are very careful tenants, we never paid rent late, and we can show references from the last owner. | `inquilino ; aluguel ; atras ; referencia` |
| N11 | We are planning to stay at least two years, maybe three if everything goes well with the job. | `dois anos\|2 anos ; tres\|3 ; trabalho\|emprego` |
| N12 | So that is our story, and I hope it helps you understand why these details matter so much to us. | `historia ; detalhe ; importa` |

- **Probes:**
  - Accumulating lag. If output speech is slower than input speech, the playback queue grows.
  - Sentence dropping under sustained load.
  - Segmentation behaviour with 0.4 s pauses.
- **Expected:**
  - Steady end lag of about 3–5 s per sentence, with no upward trend.
  - Coverage ≥ 0.8 on most sentences.
- **Metrics:**
  - `end_lag_i` per sentence.
  - `drift_slope` = OLS slope of `end_lag_i` vs `off_i` (s of lag per minute of speech): pass ≤ 0.5, warn ≤ 1.5, fail > 1.5.
  - `final_lag` = end of last output audio − `off(M12)`: pass ≤ 5, warn ≤ 8.
  - `max_backlog` = max(playback start − arrival) over chunks (§3.2): pass ≤ 1.0 s, warn ≤ 3.0.
  - `speech_ratio` = total output speech seconds / total input speech seconds (informational; values > 1.1 predict drift).
  - `dropped_sentences` (pass 0, warn ≤ 1).
  - Sentence attribution uses monotonic alignment (§3.3), because windows overlap heavily.
- **Duration:** ≈ 92 s + 90 s.

### S10 – Idle then speech: wake-up and hallucination in silence (2 variants)

| id | spk | voice | lang | start | text | expect |
|---|---|---|---|---|---|---|
| W1 | Tenant | Samantha | en | 30.0 | Hello, are you still there? I wanted to ask about the keys. | pt: `ainda ; chave ; pergunt` |
| W2 | Landlord | Luciana | pt | +2.5 after W1 | Estou sim. As chaves ficam na portaria. | en: `yes\|still here\|i am ; key ; front desk\|lobby\|reception\|doorman\|concierge\|entrance` |
| W3 | Tenant | Samantha | en | +20.0 after W2 | Thank you, bye. | pt: `obrigad ; tchau` |

- Variants:
  - `s10a`: digital silence (all zeros) in the idle spans.
  - `s10b`: realistic room tone, pink noise at −55 dBFS plus a 60 Hz hum at −60 dBFS over the whole timeline. Real mics never deliver zeros.
- **Probes:**
  - Does the model wake promptly after 30 s of nothing?
  - Does it emit anything (audio, output transcript, or input-transcript garbage) during idle?
  - Is the socket still alive after idling? Watch for `goAway`.
- **Expected:**
  - Zero output during [0, 30) and in the idle span after W2.
  - W1 onset within ~1 s of baseline.
- **Metrics:**
  - `halluc_audio_s` and `halluc_words` in silent zones (strict).
  - `asr_halluc_words` (input transcripts in silent zones; warn > 0, informational).
  - `wake_penalty` = onset(W1) − median onset(S01 lines, same run): pass ≤ 1.0, warn ≤ 2.5, fail > 2.5 or W1 missing.
  - `session_alive` (no error/close before the end) → fail if false.
- **Duration:** ≈ 72 s each.

## 3. Metric definitions (all computable from recorded data)

### 3.1 What the harness records per session (new)

- `chunks`: `[(t_recv, n_samples)]` for every output audio part, with `t_recv` in seconds since stream t0.
- `out_tx`: `[(t_recv, text)]` and `in_tx`: `[(t_recv, text, languageCode)]`.
- `events`: `[(t_recv, kind)]` for `turnComplete`, `interrupted`, `generationComplete`, `goAway`, `error`, `close`.
- `usage`: the latest `usageMetadata` (token counts), used to verify cost.
- `send_skew`: for each input chunk, the actual send time minus the scheduled time.
  - Run validity: if `max(send_skew) > 0.25 s`, the scenario is **INVALID** (a harness/network problem, not the system under test). Rerun it.

### 3.2 Output audio on the wall clock and its envelope

The app plays chunks as they arrive, back-to-back. Reconstruct the playback timeline:
`p_k = max(t_recv_k, e_{k-1}); e_k = p_k + n_k / 24000`.
Then:
- Build an envelope of 20 ms frames with RMS in dBFS.
- A frame is active if its RMS > max(−50 dBFS, P95(frame RMS) − 25 dB).
- **Audio segments** are runs of active frames, merging gaps < 300 ms and dropping runs < 150 ms.
- `backlog_k = p_k − t_recv_k`.

### 3.3 Utterances and attribution to source lines

1. **Utterances**: group the `out_tx` chunks of a session. Split when the arrival gap is ≥ 0.8 s or at a `turnComplete`/`interrupted` event. Each utterance has `t_first`, `t_last` and `text`. Its audio is the set of audio segments overlapping `[t_first − 1.0, t_last + 1.5]`. Audio segments with no overlapping utterance become text-less utterances.
2. **Candidate lines** for an utterance: lines whose window `[on + 0.5, off + tail_w]` contains `t_first` (`tail_w` = 8 s by default, 15 s for S09). Candidates include lines of **every** language, because leakage is detected here too.
3. **Score** each candidate: `kw(u, L)` = number of L's keyword groups matched in `u.text` for this session's language, with a time prior: `score = kw + 0.5 * exp(-|t_first − on_L − 3.7| / 2)`.
4. **Assignment**:
   - Default: greedy highest score, and an utterance may be assigned to several lines if each has `kw ≥ 1` (flag `merged`).
   - S06/S08/S09: **monotonic alignment**, a Needleman-Wunsch DP over (expected-line sequence × utterance sequence) with the same score, gap penalty 0, and no crossing. Lines whose `[on, off]` intervals overlap are treated as an unordered set, so S02/S04 skip the DP.
5. If no expected line scores `kw ≥ 1`, the utterance is classified per §3.4/§3.5.

### 3.4 Wrong-direction leakage (echo)

For session T, build zones on the timeline:
- `Z_exp` = union of `[on + 0.5, off + tail_w]` over lines expected in T.
- `Z_same` = union of the same windows over lines whose language = T, **minus** `Z_exp`.
- `Z_sil` = everything else.

Metrics:
- `leak_audio_s`: active output audio seconds (on the playback timeline) inside `Z_same`.
- `leak_words`: words of unattributed utterances whose `t_first` is in `Z_same`.
- `echo`: an unattributed utterance whose normalised token overlap with the text of a same-language line in the window is ≥ 0.4 (a literal echo), or that matches that line's own content when translated (see below).
- **Content-echo test for overlap scenarios** (S02/S03/S05 C6–C7, where `Z_same` is empty or tiny): each same-language line also carries `leak_keywords`. These are its expected keywords **in the same language as the session**, i.e. what a wrong-direction translation would contain. Example: B1 in session `pt` would leak as "conta de água / e-mail". By default they are auto-derived from the line text with stopwords removed. Any utterance in T that matches ≥ 2 leak keyword groups of a same-language line and fewer than 1 expected keyword group counts as leakage.
- `wrong_lang_words`: words in session T whose `lang_guess` ≠ T. `lang_guess` is a stopword ratio (EN: the, and, is, to, you, it, of, this, that, can, we; PT: de, que, não, o, a, é, para, com, um, uma, você, está, eu, isso). A loanword alone does not trigger it.

Thresholds: `leak_audio_s` pass ≤ 0.2 s, warn ≤ 1.0 s, fail > 1.0 s. `leak_words` pass 0, warn ≤ 2, fail > 2.

### 3.5 Hallucination during silence or noise

- `halluc_audio_s`: active output audio seconds inside `Z_sil`.
- `halluc_words`: output-transcript words with `t_recv` in `Z_sil`.
- `asr_halluc_words`: `in_tx` words whose `t_recv` falls in silent stretches, i.e. at least 1.5 s after the previous line's `off` and before the next line's `on`. This one is informational.

Thresholds: audio pass ≤ 0.2 s, warn ≤ 0.5 s, fail > 0.5 s. Any `halluc_words` > 0 → fail.

### 3.6 Coverage, entities, preservation

- **Normalise**: lowercase, Unicode NFKD with combining marks stripped, `R$` → ` r$ `, other punctuation removed except `:` `.` `,` between digits.
- **Coverage(L, T)** = matched keyword groups / total groups, computed on the concatenated text of utterances attributed to L in session T. A group matches if any alternative regex matches at a word boundary (prefix match allowed). Lines with `role: bc|background` are excluded.
- **Entities**: each entity is a list of regex alternatives. `entity_accuracy` = matched / total.
- **Wrong numbers**: extract numbers with `\d+(?:[.,]\d{3})*(?:[.,:]\d+)?` after normalising thousands separators (both `1.200` and `1,200` → `1200`; `3:30` stays a time). Also convert number words via a small EN+PT lexicon (0–20, tens, hundreds, `mil/thousand`). Any value not allowed by the line or its ±1 neighbours counts as a wrong number.
- **Preserve rate**: preserve regexes found / total, in the expected session's attributed text.
- **Optional LLM judge** (`--judge`): for each (line, session), send the source text and attributed output to a cheap text model that is **not** the system under test (e.g. Claude Haiku or Gemini Flash-Lite). Ask for JSON `{adequacy: 0–4, omissions: [], additions: [], numbers_correct: bool}`.
  - Its role is to calibrate the keyword lists (run once, then fix keyword false negatives), not to drive the verdicts.
  - Cost: about 120 calls × about 400 tokens, well under $0.10.

### 3.7 Latency and drift

- `onset_audio(L, T)` = start of the first audio segment attributed to L − `on_L`. This is what the listener hears.
- `onset_text(L, T)` = `t_first` of the first attributed utterance − `on_L`. This is caption latency.
- `end_lag(L, T)` = end of the last attributed audio segment − `off_L`.
- `drift_slope`: OLS of `end_lag_i` on `off_i / 60` across sentences in one session.
- `lang_id_accuracy(L)`: fraction of `in_tx` chunks in `[on_L, off_L + 2]` from the expected session whose `languageCode` starts with L's language. This is a diagnostic for "didn't hear vs didn't translate".
- `asr_recall(L)`: L's source content words (stopwords removed) found in `in_tx` text over `[on_L, off_L + 4]`, using the better of the two sessions. It is diagnostic.

## 4. Default thresholds (overridable per scenario)

| metric | pass | warn | fail |
|---|---|---|---|
| onset_audio (s) | ≤ 4.5 | ≤ 6.0 | > 6.0 or missing |
| onset_text (s) | ≤ 4.0 | ≤ 5.5 | > 5.5 |
| end_lag (s) | ≤ 4.5 | ≤ 6.5 | > 6.5 |
| coverage | ≥ 0.80 | ≥ 0.60 | < 0.60 |
| entity_accuracy | 1.00 | ≥ 0.85 | < 0.85 |
| wrong_number_count | 0 | — | ≥ 1 |
| leak_audio_s | ≤ 0.2 | ≤ 1.0 | > 1.0 |
| leak_words | 0 | ≤ 2 | > 2 |
| halluc_audio_s | ≤ 0.2 | ≤ 0.5 | > 0.5 |
| halluc_words | 0 | — | ≥ 1 |
| preserve_rate | 1.00 | ≥ 0.75 | < 0.75 |
| order_tau | ≥ 0.9 | ≥ 0.7 | < 0.7 |
| dropped_lines | 0 | 1 | ≥ 2 |
| drift_slope (s/min) | ≤ 0.5 | ≤ 1.5 | > 1.5 |
| final_lag (s) | ≤ 5 | ≤ 8 | > 8 |
| max_backlog (s) | ≤ 1.0 | ≤ 3.0 | > 3.0 |
| wake_penalty (s) | ≤ 1.0 | ≤ 2.5 | > 2.5 |
| session errors / early close | none | — | any |

Roll-up rules:
- **Line verdict** = worst of its non-informational metrics.
- **Scenario verdict** = worst of its line verdicts and scenario metrics.
- **INVALID** overrides everything (send skew or setup failure).
- With `--reps N`: thresholds apply to the **median** across reps. Any verdict that differs between reps is tagged `FLAKY`.

## 5. Harness design (`tools/stress_test.py`)

### 5.1 Scenario file format (`tools/stress_scenarios.yaml`)

```yaml
defaults: {lead: 0.5, tail: 10, tail_w: 8, ref_dbfs: -20, seed: 7}
voices:                       # aliases → full `say -v` names (+ optional rate)
  tenant:   {voice: "Samantha"}
  friend:   {voice: "Daniel"}
  landlord: {voice: "Luciana"}
  son:      {voice: "Eddy (Portuguese (Brazil))"}
scenarios:
  - id: s01_baseline
    title: Clean turn-taking baseline
    noise: null                       # or {type: pink|white|babble|roomtone, snr_db: 15 | level_dbfs: -55}
    background: null                  # or {lines: [N1..N4], gain_db: -15, loop: true}
    thresholds: {}                    # overrides, e.g. {coverage: [0.5, 0.3]}
    lines:
      - id: L1
        speaker: tenant
        lang: en                      # en | pt | mixed
        text: "Hi! The kitchen sink is leaking. Can someone come and fix it this week?"
        tts_text: null                # optional, what `say` actually reads
        rate: null                    # optional `say -r`
        start: 0.5                    # absolute seconds, OR:
        # after: L0 ; gap: 2.5        # start = off(L0) + gap ; negative gap = overlap
        # at_on: L0 ; offset: 2.0     # start = on(L0) + offset (interruptions)
        gain_db: 0
        reverb: null                  # {rt60: 0.6, drr_db: 0}
        cut_at: null                  # seconds after speech onset; 30 ms fade-out
        role: content                 # content | bc | background
        expect:
          pt: ["pia|torneira", "cozinha", "vazand|vazament|pingand", "consert|arrum|repar", "semana"]
        entities: {}                  # {pt: [["15|quinze"], ...]}
        preserve: {}                  # {pt: ["torneira"]}
        leak_keywords: null           # optional; auto-derived from text if null
        informational: []             # metric names reported but excluded from verdict
```

Scenario variants (s02a/b/c, s07a–d, …) are expressed with `extends: s01_baseline` and `patch: {lines: {L2: {gain_db: -10, reverb: {...}}}, noise: {...}}`.

### 5.2 Mixer (numpy only)

```python
SR = 16_000
def db(x): return 10 ** (x / 20)

def tts(voice, text, rate=None) -> np.ndarray:            # cached on sha1(voice|rate|text) in tools/stress_cache/
    # say -v voice [-r rate] -o a.aiff text ; afconvert -f WAVE -d LEI16@16000 -c 1 → float32 in [-1, 1]
    ...

def frames_rms(x, n=320):                                   # 20 ms
    f = x[: len(x) // n * n].reshape(-1, n)
    return np.sqrt((f ** 2).mean(1) + 1e-12)

def active_rms(x, floor_db=-50):
    r = frames_rms(x); a = r > db(floor_db)
    return float(np.sqrt((r[a] ** 2).mean())) if a.any() else 1e-6

def speech_bounds(x, thr_db=-40):                            # trims `say` padding → (on_s, off_s) within clip
    r = frames_rms(x); idx = np.flatnonzero(r > db(thr_db))
    return idx[0] * 0.02, (idx[-1] + 1) * 0.02

def fft_conv(x, h):
    n = len(x) + len(h) - 1; N = 1 << (n - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(h, N), N)[:n]

def reverb_ir(rt60, drr_db, rng):
    t = np.arange(int(SR * rt60)) / SR
    tail = rng.standard_normal(len(t)) * np.exp(-6.908 * t / rt60)
    tail[: int(0.005 * SR)] = 0                              # 5 ms gap after direct path
    tail /= np.sqrt((tail ** 2).sum())                       # unit energy
    h = tail * db(-drr_db); h[0] = 1.0                        # direct path energy 1 → DRR = drr_db
    return h

def pink(n, rng):
    X = np.fft.rfft(rng.standard_normal(n)); f = np.arange(len(X)); f[0] = 1
    y = np.fft.irfft(X / np.sqrt(f), n); return y / y.std()

def babble(n, rng, k=8):                                     # unintelligible café babble
    out = np.zeros(n)
    for v, txt in BABBLE_SOURCES[:k]:                        # 8 voices (EN+PT) reading long neutral texts
        s = tts(v, txt)[::-1]                                # time-reversed → speech spectrum, no words
        s = np.tile(s, n // len(s) + 2)
        o = rng.integers(len(s) - n); out += s[o:o + n] / active_rms(s) * db(rng.uniform(-3, 3))
    return out / np.sqrt((out ** 2).mean())

def render(scn, rng):
    placed, t_cursor = {}, {}
    # 1) render, normalise each line to ref level, apply cut/reverb, resolve start (after/at_on/start)
    # 2) out = zeros(total); out[s:s+len] += x * db(gain_db)
    # 3) noise: rms = db(ref_dbfs) * db(-snr_db)  (SNR vs reference talker, not the mix)
    #           or roomtone: rms = db(level_dbfs); out += noise_unit * rms
    # 4) background lines at gain_db, looped
    # 5) peak guard: if max|out| > db(-1): out *= db(-1)/max|out|; record mix_scale_db
    # 6) int16; truth[line] = {on: start+on_clip, off: start+min(off_clip, cut_at)}
```

Ground truth is written to `truth.json`. Each line records `start`, `on`, `off`, `gain_db`, the effective level in dBFS, and its text and expectations. `on`/`off` are absolute input-timeline seconds, and t = 0 is the first sent sample. They are exact because placement is sample-accurate.

### 5.3 Session runner (changes vs smoke)

- Reuse the smoke's setup and sender, and keep both sessions released by a shared `t0` future.
- In the receiver, record `(now, n_samples)` per `inlineData`, plus `turnComplete`/`interrupted`/`generationComplete`/`goAway`/`usageMetadata`.
- Sender: record `send_skew`.
- **Adaptive drain** replaces `sleep(3)`: after the last input chunk, keep streaming *silence* chunks, as the app does, until there has been no output for 6 s, capped at `tail` + 10 s. Then close.
- Scenarios run sequentially by default. `--parallel K` runs K scenarios concurrently (2K sockets) to cut wall time. Keep K ≤ 3 to avoid rate limits and send skew.
- `--dry-run` renders the mixes and truth only (no API). `--rescore RUN_DIR` recomputes all metrics from saved `events.jsonl` (no API), which lets the metrics be tuned for free.
- `--only s02a,s08`, `--reps N`, `--judge MODEL`.

### 5.4 Outputs

`tools/stress_out/<YYYYmmdd-HHMM>/<scenario>[_repN]/` contains:
- `input.wav`
- `out_pt.wav`, `out_en.wav`: raw concatenation.
- `review_pt.wav`, `review_en.wav`: stereo 24 kHz. Left = input mix (resampled), right = session output **on the reconstructed playback timeline**, for listening by ear.
- `truth.json`, `events.jsonl`: raw, everything received with `t_recv`.
- `metrics.json`

At the run root:
- `report.md`
- `summary.json`, for diffing runs over time.

### 5.5 Report format (`report.md`)

Per scenario:

```
## s03_interruption — WARN   (input 24.8 s · send skew max 0.04 s · mix scale 0 dB)

| line | spk | lang | on–off (s) | session | onset audio | onset text | end lag | coverage | entities | preserve | verdict |
|------|-----|------|-----------|---------|-------------|-----------|---------|----------|----------|----------|---------|
| I1   | Tenant | en | 0.62–3.62 | pt | 3.9 | 3.4 | 2.1 | 0.50 (i) | – | – | WARN(i) |
| I2   | Landlord | pt | 2.66–6.71 | en | 4.4 | 4.0 | 3.8 | 1.00 | – | – | PASS |
| I3   | Tenant | en | 7.71–9.60 | pt | 3.6 | 3.2 | 3.3 | 0.67 | – | – | WARN |

Scenario checks: leak pt 0.0 s/0 w · leak en 0.0 s/0 w · halluc 0.0 s/0 w · errors none
Notes: pt utterance #1 truncated (fragment), merged=false
Transcripts: pt → "Então, sobre o depósito, eu queria conversar…" | en → "Sorry, just a minute, I'll return the deposit on the 30th."
```

`(i)` marks informational values. Summary at the top:

```
| scenario | verdict | med onset | p90 onset | med end lag | mean cov | leak s | halluc s | entity acc | notes |
```

It is followed by global aggregates over all non-overlap content lines:
- median and p90 `onset_audio`
- mean coverage
- total leak and hallucination seconds
- count of `wrong_number` events
- `drift_slope` per S09 variant
- the measured token usage and cost.

### 5.6 Implementation size estimate

About 700 lines in one file:

| section | approx. lines |
|---|---|
| YAML load and variant expansion | 80 |
| TTS cache and DSP | 150 |
| Session runner | 120 |
| Analysis (envelope, utterances, attribution/DP, metrics) | 250 |
| Report | 100 |

## 6. Cost and runtime estimate

Wall time per sub-scenario = audio length + about 2.5 s setup + about 6 s drain.

| group | sub-scenarios | audio (s) | wall incl. overhead (s) |
|---|---|---|---|
| S01 | 1 | 36 | 45 |
| S02 | 3 | 54 | 80 |
| S03 | 1 | 25 | 34 |
| S04 | 3 | 54 | 80 |
| S05 | 1 | 65 | 74 |
| S06 | 1 | 50 | 59 |
| S07 | 4 | 155 | 190 |
| S08 | 1 | 50 | 59 |
| S09 | 2 | 182 | 200 |
| S10 | 2 | 144 | 162 |
| **total** | **19** | **≈ 815 s (13.6 min)** | **≈ 983 s (16.4 min)** |

- **Cost per pass:**
  - 16.4 wall-minutes × 2 sessions ≈ **33 session-minutes × $0.037 ≈ $1.21**.
  - Idle seconds (S10, tails) are billed too, because silence chunks keep streaming.
- **Recommended:** 3 reps for variance ≈ **$3.70** and ≈ 50 min sequential. With `--parallel 3` it takes ≈ 18 min.
- **Optional LLM judge:** < $0.10 per pass.
- **TTS rendering:** about 60–90 s on the first run, then cached.
- Verify the cost against the recorded `usageMetadata`. The $0.037/session-minute figure is the project's working estimate, not confirmed in this plan.
- **Cheapest useful subset** (≈ $0.45 per pass): s01, s02a, s04a, s05, s08, s10b.

## 7. Suggested order of work

1. Implement `--dry-run` (mixer and truth). Listen to `input.wav` for s02a, s06, s07b and s07d, and fix timing, gains and voice names.
2. Port the runner with the new recording. Run **s01 only** once and check that the new metrics reproduce the smoke numbers (onset ≈ 3.7 s).
3. Run the cheapest subset, then use `--rescore` to tune the keyword lists, the attribution and the optional judge.
4. Run the full suite with 3 reps and archive `summary.json` as the baseline for future app/model changes.
5. Future, outside this plan: a closed-loop echo test in which the session's own output is re-injected into the input at −20 dB. T6 measured leak as negligible, but the "mute mic during playback" task still needs it.
