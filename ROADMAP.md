# Roadmap

What's next for AirTalk, roughly in order. The day-by-day build log is in [docs/history/TASKS.md](docs/history/TASKS.md).

## Testing in real life
- A real two-person conversation (so far most testing used recorded voices played to the phone).
- Battery and heat over a 15-minute session, unplugged.
- Keeps working with the screen locked.

## Better conversations
- Short replies ("yes", "okay") are sometimes missed.
- Words borrowed from the other language get misheard (a Portuguese word inside an English sentence).
- A warning when both people talk at once, and quick-reply buttons.
- More natural voices (use Apple's Enhanced/Premium voices when installed).
- Save or share a conversation as text.

## For developers
- Tests for the app layer (today only `Packages/AirTalkCore` has tests).
- Split the larger SwiftUI files into smaller views.

## Ideas, not planned yet
- Group conversations: each person runs AirTalk on their own phone and the phones share what was said, so three or more languages can join.
