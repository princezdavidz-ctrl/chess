# Human Quick Play matchmaking

Quick Play is a human-only queue. It does not use the computer practice engine and does not create a stake or wallet reservation.

## API

All routes require a valid access token.

- `POST /matchmaking/join` with `{ "initialTimeMs": 300000, "incrementMs": 0 }`.
- `GET /matchmaking/status` returns `idle`, `waiting`, `matching`, or `matched` with a game ID.
- `POST /matchmaking/cancel` cancels a waiting entry. Once a match is being created, cancellation is rejected to avoid leaving an orphan game.

## Pairing policy

- Time controls and increments must match exactly.
- Rating category is derived from the initial time plus 40 increments.
- Candidate rating must be within 200 points of the joining player's rating.
- The closest-rated waiting opponent is preferred; older queue entries break ties.
- Candidate rows are locked with `FOR UPDATE SKIP LOCKED` so concurrent joins do not select the same opponent.
- Both queue records transition to `matching` before the game is created. The created game is the same authoritative game used by challenge matches and live Socket.IO play.
- Completed Quick Play and tournament matches are eligible for their independent rating category. Practice games are not persisted or rated.

## Migration

Apply `0009_human_matchmaking_queue.sql` after migrations `0001` through `0008`.

## Current boundaries

- The first implementation uses a fixed ±200 rating window; wait-time widening and regional/latency preferences are future refinements.
- There is no AI fallback in Quick Play.
- Queue expiry and recovery of a process crash while an entry is in `matching` need operational recovery work before public launch.
- The mobile screen polls queue status every two seconds. Production should consider push/realtime queue events.
- Apply per-user and per-IP API rate limits before public release.
