#!/bin/sh
# Runs the on-device language-ID pipeline (Packages/AirTalkCore, target local-lid) over stress clips.
# TRANSCRIBER=dictation compares Apple's DictationTranscriber.
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
[ $# -gt 0 ] || set -- s01_baseline s03_interruption s05_code_switch s06_table_of_four s07a_pink_snr15 s07b_babble_snr5 s07c_distant_landlord s08_numbers s09b_monologue_en s09a_monologue_pt s11_single_words
swift run --package-path "$ROOT/Packages/AirTalkCore" -c release local-lid "$ROOT/tools/stress_out/run1" "$@"
