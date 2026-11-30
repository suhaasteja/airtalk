# AirTalk competitor feature analysis

Researched 2026-11-28 with web search and App Store listings. Prices are US list prices on the research date and change often. A "?" means no public source was found. "Reported" means a secondary source said it and it was not confirmed.

## 0. Products compared (short profiles)

| Product | What it is | Price | Languages | Offline | Platforms | Sources |
|---|---|---|---|---|---|---|
| **AirTalk** | iPhone app. One shared AirPods pair, one bud per person, iPhone mic, per-ear stereo panning | Free (Local). Cloud costs about $4.40/h in API fees | 2 (EN and pt-BR). More Apple on-device pairs planned | Yes (Local engine) | iOS 26+ | this repo |
| **Apple Live Translation (AirPods)** | Built in. Press both stems, then translated speech plays in *your* AirPods. Transcript in the Translate app "Live" tab | Free (requires the hardware) | 9 (EN, FR, DE, IT, JA, KO, zh, PT, ES) | Yes, fully on-device | iPhone 15 Pro or later, Apple Intelligence on, AirPods 4 ANC, AirPods 5, AirPods Pro 2/3 or AirPods Max 2 | [support.apple.com/123185](https://support.apple.com/en-us/123185), [AirPods guide](https://support.apple.com/guide/airpods/dev9c215ca94/web), [livefromalounge iOS 27](https://livefromalounge.com/apple-live-translation-gets-more-useful-for-travellers-with-ios-27/) |
| **Apple Translate app, Conversation / Face-to-Face** | Split-screen conversation view with optional auto language detection and on-device mode | Free | About 30 languages and accents in iOS 27 (up from 21) | Yes (downloaded languages) | iOS, iPadOS, macOS | [MacTrast iOS 27](https://www.mactrast.com/2026/07/ios-27-adds-new-languages-and-accents-to-apple-translate/amp/) |
| **AirTranslator** (id1530719983) | Third-party app. Modes: **Split AirPods** (one AirPod each, each hears own language), AirPods + Speaker, AirPods + Earpiece | Subscription: $7.99–8.99/wk, $14.99/mo, $17.99–29.99/yr, $49.99 lifetime | 100+ | Not stated (cloud implied) | iPhone, iPad, Vision Pro | [App Store](https://apps.apple.com/us/app/id1530719983) |
| **Cabin AI: Live Translation** (id6760929972, new 2026) | "Share one earbud with the person across from you", "separate audio channels", "automatic speech detection with no buttons to hold" | $9.99/mo for 60 min up to $49.99/mo; lifetime $99.99–499.99 | 11 | No sign of offline | iPhone, iPad, Mac, Vision, Watch | [App Store](https://apps.apple.com/app/id6760929972) |
| **Talking Translator: AI Earbuds** (id6760577511) | "Split-channel mode" puts the *original* in one ear and the *translation* in the other (a one-listener interpreter feature, not two people sharing) | IAP $4.99–79.99 | 110+ claimed | Yes, offline packs | iPhone, Mac, Vision | [App Store](https://apps.apple.com/us/app/id6760577511) |
| **EarPal Translator** (id6761786603) | On-device (Apple models), auto source-language detection, a distinct synthetic voice per speaker in AirPods | Free for 60 min/mo; $2.99/mo, $19.99/yr, $49.99 lifetime | 12 | Yes, on-device | iPhone | [App Store](https://apps.apple.com/ca/app/id6761786603) |
| **Echo: In-Ear Voice Translator** (id6742157123) | On-device in-ear translator, manual language selection | $8.99/mo up to $99.99 | 14 | Yes | iPhone | [App Store](https://apps.apple.com/us/app/-/id6742157123) |
| **Google Translate: Live Translate with headphones + Conversation** | Gemini speech-to-speech that keeps the speaker's tone and cadence. Works with any headphones. Two-way mode plays your side on the phone speaker | Free | 70+ (headphones mode); Conversation about 40 with automatic direction | Cloud (some offline text and voice packs) | Android (2025), iOS (Mar 2026) | [MacRumors](https://www.macrumors.com/2026/03/26/google-translate-gemini-ai/), [Google blog](https://blog.google/products-and-platforms/products/search/gemini-capabilities-translation-upgrades/), [TechCrunch](https://techcrunch.com/2025/12/12/google-translate-now-lets-you-hear-real-time-translations-in-your-headphones/) |
| **Pixel Buds (Oct 2026 update)** | Press and hold to start Translate. Conversation mode: your words play on the phone speaker, theirs in your buds | Free (requires the buds) | 70+ | Cloud | Android | [BGR](https://www.bgr.com/2280322/google-pixel-buds-update-features-october-2026/) |
| **Samsung Galaxy AI Interpreter (Buds3/Buds3 Pro)** | Listening mode (one-way) and Conversation mode (split screen on the phone, your buds) | Free (requires Galaxy hardware) | 22 | Mostly on-device on Galaxy phones; Buds interpreter relies on cloud per Samsung AE | Galaxy only | [Samsung AE](https://www.samsung.com/ae/support/mobile-devices/what-is-the-real-time-interpreter-feature-on-galaxy-buds3buds3-pro-and-how-does-it-work/), [Samsung news](https://news.samsung.com/global/samsung-expands-language-support-across-ai-experiences-on-galaxy) |
| **Microsoft Translator** | Text, voice, camera. Split-screen conversation. Multi-device conversation for up to 250 people **reported retired (Converse mode to end 2026-06-30)**, not confirmed on Microsoft's FAQ | Free | 129 text, fewer for speech | Offline text and camera packs | iOS, Android | [MS features](https://www.microsoft.com/en-us/translator/apps/features/) |
| **iTranslate Converse** | One-button conversation with auto-detection between 2 chosen languages | $4.99/wk, $69.99/yr, Pro $7.99 | 38 | No (cloud) | iOS, watchOS | [App Store](https://apps.apple.com/US/app/id1241264761) |
| **SayHi (Amazon)** | **Discontinued Aug 2024.** Servers are offline | n/a | n/a | n/a | n/a | [rblind](https://rblind.com/post/6611706) |
| **Timekettle W4 / W4 Plus / W4 Pro** | Dedicated earbuds. One-on-One mode: **each person wears one earbud**. Also Listen & Play and Media modes; W4 Pro adds phone calls | W4 about $244; W4 Plus $399 (launched Sep 2026); W4 Pro $449 list | 52 online (106 accents); 13 offline pairs (2 free, then about $10/pair or subscription) | Partial (paid pairs) | Earbuds + iOS/Android app | [Timekettle W4 Pro](https://timekettle.co/products/w4-pro-ai-interpreter-earbuds-s), [Notebookcheck](https://www.notebookcheck.net/Business-earbuds-interpreter-Timekettle-W4-Pro-with-AI-tested-Star-Trek%27s-tricorder-or-the-babel-fish-at-last.926005.0.html), [Digital Trends W4 Plus](https://www.digitaltrends.com/home-theater/timekettles-new-w4-plus-ai-earbuds-want-to-be-your-personal-interpreter-everywhere/) |
| **Waverly Labs Ambassador** | Over-ear interpreter. Converse mode: each person wears one unit | $179 (2 units) | 20 languages + 42 dialects | No | Device + app | [waverlylabs.com/ambassador](https://waverlylabs.com/ambassador), [Converse mode](https://support.waverlylabs.com/article/101-converse-mode) |
| **Vasco Translator E1** | Earbuds. "One for you, one to share". Pair with a V4 for more languages and free lifetime data | $389 ($310 sale); $589 with V4 | 50+ (85 with V4) | No (but free data with V4) | Earbuds + app | [Vasco E1](https://vasco-translator.com/translators/vasco-translator-e1), [B&H](https://www.bhphotovideo.com/c/product/1881507-REG/vasco_ecb_translator_e1_classic_black.html) |
| **DeepL Voice for Conversations** | Enterprise. Mobile and web, no app install needed. Voice-to-voice with voice preservation | Sales-quoted (business plans) | 40+ (voice-to-voice 30+, voice preservation in 14) | No | iOS, Android, web | [DeepL press](https://www.deepl.com/en/press-release/deepl-voice-now-preserves-your-voice-in-real-time-multilingual-conversations) |

## 1. Feature matrix

Legend: ✅ yes · ◐ partial or with caveats · ❌ no · ? unknown

| Feature | **AirTalk** | Apple Live Transl. (AirPods) | Apple Translate Face-to-Face | AirTranslator | Cabin AI | Google Translate (Live + Conv.) | Samsung Interpreter | MS Translator | iTranslate Converse | Timekettle W4 family | Ambassador | Vasco E1 | DeepL Voice |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **One shared pair of earbuds, per-ear routing** | ✅ (L/R hard pan, ear check) | ❌ each person needs their own AirPods | ❌ phone speaker only | ✅ "Split AirPods" | ✅ "separate channels" | ❌ (your buds + phone speaker) | ❌ | ❌ | ❌ | ✅ (hardware pair, one each) | ✅ (2 units) | ✅ | ❌ |
| **Earbud brand lock-in** | Any stereo BT (tested on AirPods Pro 2) | Recent Apple AirPods only | None | Any (AirPods-branded) | Any BT | Any headphones | Galaxy Buds3 | None | None | Timekettle buds ($244–449) | Ambassador unit | Vasco buds | None |
| **On-device / offline** | ✅ Local engine, full offline | ✅ | ✅ (on-device mode) | ? (cloud implied) | ❌ | ◐ cloud for Gemini live | ◐ | ◐ text/camera only | ❌ | ◐ 13 paid pairs | ❌ | ❌ (V4 data) | ❌ |
| **Cost to user** | Free (cloud is opt-in, ~$4.40/h) | Free (requires hardware) | Free | $8–9/wk sub | $10–50/mo, minute-capped | Free | Free (requires hardware) | Free | $70/yr | $244–449 device | $179 | $310–589 | Enterprise |
| **Latency / mode** | Consecutive, ~1.0–1.2 s after speaker stops; Cloud is simultaneous, ~3.7 s lag | Simultaneous-ish (translates while speaking) | Consecutive | Consecutive (detects end of speech) | ? | Simultaneous (Live), 2–4 s/turn (Pixel Buds) | Consecutive | Consecutive | Consecutive | Simultaneous on W4 Pro / Plus | Consecutive / continuous | Consecutive | Simultaneous |
| **Auto language ID, no buttons** | ✅ per utterance (93–100% in tests) | ✅ (fixed pair) | ✅ "Detect language" + auto-translate | ✅ hands-free | ✅ | ✅ | ◐ | ◐ | ✅ between 2 | ✅ | ✅ | ✅ | ✅ |
| **Number of languages** | **2** | 9 | ~30 | 100+ | 11 | 70+ | 22 | 129 (text) | 38 | 52 online | 20 | 50–85 | 40+ |
| **Face-to-face display** | ✅ split screen | ◐ Live tab transcript | ✅ | ? | ? | ✅ | ✅ | ✅ | ✅ | ✅ app | ◐ | ✅ | ✅ |
| **Upside-down half for partner** | ✅ (in partner's language) | ❌ | ✅ | ? | ? | ◐ | ✅ | ✅ | ? | ? | ❌ | ? | ? |
| **Captions / live transcript** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ (+ AI summaries) | ✅ | ✅ | ✅ |
| **History / export** | ❌ (planned) | ◐ in Translate app | ◐ favourites | ? | ? | ◐ history | ◐ | ✅ transcript share | ◐ | ✅ | ✅ | ✅ | ✅ |
| **Correction tools** | ✅ long-press: swap language, edit & resend; tap to replay | ❌ | ◐ retype | ? | ? | ◐ edit text | ◐ | ◐ | ◐ | ◐ | ❌ | ◐ | ? |
| **Push-to-talk** | ❌ (planned) | ✅ stem gesture | ✅ mic button | ✅ | ❌ (by design) | ✅ | ✅ | ✅ | ✅ | ✅ tap bud | ✅ | ✅ | ? |
| **Group / multi-speaker (>2)** | ❌ | ◐ | ❌ | ◐ speaker mode | ❌ | ❌ | ❌ | ◐ reported retired (was 250 people) | ❌ | ✅ (multi-device) | ✅ (up to 4) | ✅ (2+ people) | ✅ |
| **Voice cloning / preserving** | ❌ (system TTS voices) | ❌ | ❌ | ? | ? | ✅ tone/cadence | ❌ | ❌ | ❌ | ◐ voice clone claims (W4 Pro) | ❌ | ❌ | ✅ 14 langs |
| **Privacy** | On-device, no account, local logs | On-device | On-device mode | Cloud | Cloud | Cloud | Mixed | Cloud | Cloud | Cloud (offline pairs local) | Cloud | Cloud | Enterprise cloud |
| **Platforms** | iOS only | iOS only | Apple only | Apple only | Apple only | iOS + Android | Galaxy only | iOS + Android | iOS | iOS + Android | iOS + Android | iOS + Android | iOS, Android, web |

## 2. Honest positioning

### Genuine edge
- **No one else found combines all five:** (1) one shared pair of ordinary AirPods with per-ear routing, (2) **fully offline / on-device**, (3) **free with no minute caps or subscription**, (4) **hands-free per-utterance auto language ID**, and (5) **no self-echo** (you never hear your own translation). The shared-pair apps (AirTranslator, Cabin AI) are cloud services with subscriptions ($8–9/wk or $10–50/mo with minute caps). The offline apps (EarPal, Echo, Talking Translator) do not offer one-bud-per-person routing. Hardware rivals (Timekettle, Vasco, Ambassador) cost $179–449 and lock you into their buds.
- **It solves Apple's own gap.** Apple Live Translation needs *both* people to own recent AirPods. Otherwise the partner reads the screen or hears the phone speaker. SoundGuys called this "an audio privilege", and 71% of its poll said sharing one pair should be essential ([SoundGuys, Sep 2025](https://www.soundguys.com/apples-airpods-pro-3-live-translation-has-a-sharing-problem-144132/)). Google's Pixel Buds and Translate two-way mode have the same asymmetry.
- **Correction UX.** Wrong-language swap, edit & resend, and tap to replay are richer than any consumer competitor found.
- **Partner-first onboarding.** The partner's half of the screen is upside-down and in Portuguese, there is a Portuguese welcome card, and ear-check chimes. This polish is uncommon outside Apple.
- **Works on older AirPods and non-Apple-Intelligence iPhones?** Probably. SpeechTranscriber and Translation framework requirements are lower than Apple Intelligence. **To verify:** if AirTalk runs on a non-Pro iPhone 15 or on AirPods 2/3, that is a large audience Apple excludes.

### Behind
- **Language count:** 2 against 9 to 100+. This is the biggest gap. Every competitor lets you pick your pair.
- **Voice quality:** AVSpeechSynthesizer compact voices against Gemini or DeepL voices that keep the speaker's tone. Enhanced or Premium voices help somewhat.
- **Simultaneous mode offline:** Apple and Google translate while the person is still speaking. AirTalk Local waits about 1 s after the speaker stops. That is fine for turn-taking but slow for monologues.
- **Platforms:** iOS only (no Android, no Watch, no web partner view).
- **History/export, push-to-talk, group mode:** competitors have them, and AirTalk has them only as plans.
- **Noisy places:** the iPhone mic only, against dedicated earbud mics with beamforming (Timekettle, Vasco). AirPods mics cannot be used without losing the stereo split (HFP is mono).

### Parity
Live captions, face-to-face split screen, auto language detection, on-device privacy (matches Apple), replay, and free cost (matches Apple and Google).

## 3. Feature ideas to adopt (ranked by value/effort, solo dev)

| # | Idea | Seen in | Value | Effort | Note |
|---|---|---|---|---|---|
| 1 | **Any Apple on-device language pair** (picker + download checklist) | Everyone | Very high | Low–Med | Mostly config: SpeechTranscriber/Translation locales, TTS voice pick, auto-ID vote already generic |
| 2 | **Auto-download Enhanced/Premium voices + per-ear voice choice** | Google, DeepL (quality) | High | Low | Biggest perceived-quality jump per hour |
| 3 | **Conversation history + share/export (text, PDF)** | Timekettle, Vasco, MS | High | Low | Landlord/medical/legal use-case; SwiftData + ShareLink |
| 4 | **Partner-without-earbud fallback**: play partner's translation on iPhone speaker or receiver ("earpiece mode") | AirTranslator, Google, Apple | High | Low | Covers "they won't wear an AirPod" |
| 5 | **Push-to-talk / hold-to-talk override** (incl. AirPods stem press via remote commands if feasible) | Apple, Timekettle | Med–High | Low–Med | Escape hatch for noisy rooms and auto-ID failures |
| 6 | **AI summary of conversation** (on-device Foundation Models) | Timekettle W4 Pro | Med | Low–Med | "What did we agree?" after a landlord chat, still offline |
| 7 | **Listen mode** (one-way: lecture, tour, TV → both ears) | Apple, Google, Samsung | Med | Low | Reuses pipeline, single direction |
| 8 | **Phrasebook / quick replies** big-tap cards ("Can you repeat?", "Slower please") spoken in partner's language | Translate apps | Med | Low | Great for turn-taking breakdowns |
| 9 | **Live partial-text "simultaneous" captions** before final (already designed in ux-review §2.3) | Apple, Google | Med | Med | Perceived latency drop |
| 10 | **Watch / Live Activity controls** (pause, repeat, swap) | Cabin AI, Apple | Low–Med | Med | |
| 11 | **3+ person mode** (each extra person via phone speaker or second device) | Timekettle, Vasco, Ambassador | Low (for target user) | High | Skip for now |
| 12 | **Voice preservation** | Google, DeepL | Med | Very high (cloud only) | Only via Cloud engine; not worth it solo |

## 4. Risks

### Apple sherlocking
- **Current state (iOS 26 → 27, checked 2026-11-28):** Apple Live Translation **does not** split one pair between two people. It needs **both participants to wear their own supported AirPods**. Without that, the partner gets on-screen text or iPhone speaker playback in the Translate app Live tab ([Apple support 123185](https://support.apple.com/en-us/123185), [AirPods guide](https://support.apple.com/guide/airpods/dev9c215ca94/web)). No iOS 27 report found adds shared-pair support. iOS 27 coverage mentions more Translate app languages (about 30) and AirPods features such as custom EQ, GymKit and name-call alerts ([9to5Mac](https://9to5mac.com/2026/06/10/airpods-keep-getting-better-and-ios-27s-biggest-upgrade-is-siri), [MacTrast](https://www.mactrast.com/2026/07/ios-27-adds-new-languages-and-accents-to-apple-translate/amp/)).
- **Risk level: medium.** The gap is publicly documented (SoundGuys poll), and Apple already has every building block (on-device STT, translation, per-ear audio). A "share one AirPod" toggle in iOS 28 is plausible. Mitigations: ship broad language support fast, target devices Apple excludes (non-Apple-Intelligence iPhones, older AirPods, any BT buds), and lean on what Apple won't do (correction tools, history/export, earpiece fallback, Android later).
- **Also note:** Google now offers free headphone live translation on iOS with 70+ languages. That is a strong free cloud alternative, though asymmetric.

### Naming and trademark: "AirTalk"
- Apple's trademark list contains **AirDrop, AirMac, AirPlay, AirPods (Max/Pro), AirPort, AirPrint, AirTag**. "Air" alone is not listed, and "AirTalk" is not an Apple mark ([Apple TM list](https://www.apple.com/legal/intellectual-property/trademark/appletmlist.html)).
- However, Apple's guidelines forbid using "a variation, phonetic equivalent, foreign language equivalent, takeoff, or abbreviation of an Apple trademark" ([Apple third-party guidelines](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html)). App Review **5.2.5** forbids apps that appear "confusingly similar to an existing Apple product" ([App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)). "AirTalk" + AirPods marketing + Apple-like UI could be read as an AirPods/AirPlay takeoff. Precedent: AirTranslator, Air Translate and AirBuddy exist on the store. This is tolerated in practice but not safe.
- **Allowed pattern:** mention AirPods only referentially in the subtitle or description ("for AirPods", "works with AirPods"). Don't use "AirPods" in the app name or icon, and don't use AirPods imagery that mimics Apple marketing.
- **Existing "AirTalk" apps:** AirTalk VoIP (id1531682790, Kenya calls), AIRTALK ROAM (id1268977872, AIRSIM), **AirTalk Wireless** (id1624702357, a US Lifeline/ACP carrier, which likely holds a US trademark in telecom classes), and AirTalkie (P2P chat, id6740217268). App Store names must be unique, and "AirTalk" in telecom/communication classes collides with AirTalk Wireless. **Recommendation:** treat "AirTalk" as a working name. Before submitting, run a USPTO/EUIPO search (classes 9 and 38). Consider a distinct store name with a descriptive subtitle, e.g. "Two-Ear Translator: for AirPods" (placeholder only, not vetted).
