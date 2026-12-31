# 0020. This Mac hears first

Status: accepted by the owner, 2026-12-31

## Context

Control sent the sound of every sentence to Flisk's Whisper, which gives 40 minutes a day for each person and 60 for everybody. Since [flisk-inference ADR 0010](https://github.com/flisk-sh/flisk-inference/blob/main/docs/adr/0010-speech-to-text-runs-in-the-browser-first.md), the web pages hear on the visitor's own computer with [tinyasr](https://github.com/dkaraush/tinyasr), and named its native library as a later step for the Mac. The owner asked for it.

tinyasr is AI too: a small neural network, about 33 MB a language pack. It differs in where it runs.

```
you talk -> this Mac finds the speech
              |-- language pack here --> tinyasr, on this Mac      sound stays
              '-- not yet, or no pack -> Flisk /v1/guest/transcribe (Whisper)
Flisk Inference serves the pack; the app checks its checksum
```

## Decision

1. The library is built from one pinned tinyasr commit, the one inference serves, and linked into the app. It needs Rust to build and nothing to run.
2. The pack for the Mac's first language that has one downloads by itself, with no question. Settings can change the language, or choose Flisk for any language.
3. Flisk's Whisper stays as the backup.
4. Reading answers aloud does not change: macOS does it.

## Consequences

- No daily limit and no sound leaving the Mac for the 27 languages with a pack.
- tinyasr hears one language at a time. A person who mixes languages picks "Any language, through Flisk".
- About 35 MB on disk and about 120 MB of memory while the app runs.
