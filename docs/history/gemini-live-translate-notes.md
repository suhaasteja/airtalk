# Gemini 3.5 Live Translate: research notes (2026-11-28)

> **Note (2026-11-29):** AirTalk's Cloud (Gemini) mode was removed; the app is on-device only. This document is kept for reference.

Key: **[DOC]** = official Google doc/blog · **[COMM]** = community report · **[INF]** = my inference

## 1. Multiple / overlapping speakers, voice
- [DOC] No diarization or speaker separation is documented. Limitations say voice replication "can be inconsistent. Voices might shift after long pauses, assign the wrong gender based on how the speech starts, or get stuck on one voice during rapid multi-speaker conversations." https://ai.google.dev/gemini-api/docs/live-api/live-translate#limitations
- [DOC] Vertex best practices: "strong background chatter or overlapping speakers can introduce translation ambiguity." https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/3-5-live-translate
- [DOC] Blog: output "preserves the speakers' intonation, pacing and pitch" and stays "just a few seconds behind the speaker" (June 9 2026). https://blog.google/innovation-and-ai/models-and-research/gemini-models/gemini-live-3-5-translate/
- [COMM] `speechConfig` voiceName (e.g. "Kore") is accepted but silently ignored, and the speaker's voice is style-transferred. Voice also drifts within one ~10 min session. https://discuss.ai.google.dev/t/173369
- [INF] With one mixed table mic, expect a single blended "voice" that may stick on whoever spoke first. Two people talking at once will give merged or garbled translation.

## 2. Code-switching / mixed language
- [DOC] "Language detection struggles with heavy accents, similar languages (e.g., Spanish vs. Portuguese), or rapid language switches. This should only impact the input transcript. Language codes and the final translation should still be accurate." (live-translate#limitations)
- [DOC] `echoTargetLanguage:false` means the model "will stay silent when the input speech is already in the target language". Default is false. Staff: it only suppresses output for target-language portions and does not mute other output. https://discuss.ai.google.dev/t/172292
- [DOC] With echo=true, noise/music can cause artifacts.
- [COMM] About 50% of short utterances came out in English instead of the target `es` (echo=false, ephemeral token). https://discuss.ai.google.dev/t/174290
- [INF] Not documented: what happens to a mixed EN/PT sentence. Expect partial silence or partial output per segment. Test this specifically.

## 3. Latency and knobs
- [DOC] No numeric latency is published. The eval PDF defines "initial latency" and "word-level latency" but gives no figures. https://storage.googleapis.com/deepmind-media/gemini/gemini_3-5_live-translate_model_evaluation.pdf. The blog only says "a few seconds".
- [DOC] Send 100 ms chunks. The model uses "continuous stream processing… without waiting for turns". The config is limited to `targetLanguageCode`, `echoTargetLanguage` and `systemInstruction` (setup only).
- [DOC] The VAD knobs (`automaticActivityDetection`, `audioStreamEnd`, hybrid VAD) are documented for the Live models, but the translate model is **not** in that comparison table. https://ai.google.dev/gemini-api/docs/live-api/capabilities
- [COMM] Users do run it with automatic VAD. There is a first-word audio distortion on fresh sessions, made worse by bursting the first ~2 s faster than realtime (https://discuss.ai.google.dev/t/179033). Last-word truncation shows up in ~90% of sentences on a tab-capture route (https://discuss.ai.google.dev/t/177110).
- [COMM] Docs/runtime mismatch: input/outputAudioTranscription must be top-level in `setup`, not in generationConfig (1007 otherwise). https://discuss.ai.google.dev/t/173369

## 4. Session limits
- [DOC] Generic Live: audio-only sessions are 15 min without compression. Connections last about 10 min. GoAway carries `timeLeft`. Resumption handles are valid for 2 h. https://ai.google.dev/gemini-api/docs/live-api/session-management. Translate-specific applicability is not stated. Token limits are 131,072 in / 65,536 out. https://ai.google.dev/gemini-api/docs/models/gemini-3.5-live-translate-preview
- [COMM] sessionResumption/contextWindowCompression were rejected (1007) at launch and accepted from about 2026-07-02 (173369). goAway arrives at ~9:00 with ~50 s left and close 1008 at ~10:00. One production team replaces sessions on goAway instead of resuming, because resumption degraded quality (98%→65% pass, per kazunori279/live-translator). https://discuss.ai.google.dev/t/180489
- [COMM] Staff confirmed a compression bug on 3.1-flash-live where disabling compression is the workaround. https://discuss.ai.google.dev/t/175234

## 5. Rate limits and pricing
- [DOC] Limits apply per project, not per key, and are tighter for preview models. No Live-translate concurrency table is published. Tier 1 has a $10/10-min spend cap. https://ai.google.dev/gemini-api/docs/rate-limits
- [COMM] 60 concurrent sessions held on one Tier 2 project. Abrupt exits leave orphan sessions, and the WS handshake then returns 409. The dashboard logs normal end-of-life closes as "409". (180489)
- [DOC] Paid: input $3.50/1M tokens (~$0.0053/min), output $21/1M (~$0.0315/min). "Billing is based on total input and output audio token consumption… 25 tokens per second of audio", which works out to about $0.0368/min. The free tier is free of charge but data is used to improve products. https://ai.google.dev/gemini-api/docs/pricing
- [INF] Input is billed for every streamed second, silence included (25 tok/s). Output is billed only for generated audio. With two sessions on one stream you pay input twice. Gating silence client-side saves input cost but may hurt context.

## 6. Audio formats
- [DOC] In: 16-bit PCM 16 kHz mono LE (`audio/pcm;rate=16000`). Out: 16-bit PCM 24 kHz mono. Chunks of 100 ms. Vertex: "strictly adheres to 16kHz mono PCM to prevent pitch shifts and audio artifacts". The model filters "moderate ambient noise". (Generic Live docs say other rates are resampled, but follow the translate guidance.)

## 7. Known issues (community)
- Free tier: from Aug 25 2026, stalls and >1 min delays with no error. Not reproducible on paid. https://discuss.ai.google.dev/t/179803
- Paid: per-session silent stalls of 8–51 s, then a burst flush. Some fresh sessions never translate. (180489)
- Wrong-language (English) output (174290). Addressee/plural register errors (https://discuss.ai.google.dev/t/181669).
- Fabricated input transcripts in unspoken languages (3.1-flash-live, related tech). https://github.com/google-gemini/gemini-live-api-examples/issues/45
- No reports found specifically of hallucinated output during silence.
