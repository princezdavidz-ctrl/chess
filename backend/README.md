# Chess Underground API

## Chess engine

The chess rules adapter is in `src/modules/chess`.

- `ChessRulesEngine` is the application-owned contract.
- `ChessJsAdapter` wraps `chess.js`.
- Do not use client-submitted FEN or game-over claims as authoritative state.
- Persist the accepted move record and resulting FEN after each server-validated move.

Install and type-check:

```bash
npm install
npm run typecheck
npm run build
```

The adapter distinguishes claimable draws (threefold repetition and 50-move rule) from automatic endings (fivefold repetition, 75-move rule, stalemate, and insufficient material). The match service must implement a player's draw claim explicitly.


## Game-session API preview

The current API exposes an in-memory game-session prototype:

- `POST /games` — create a game. Body: `{ "whiteUserId": "...", "blackUserId": "...", "timeControl": { "initialTimeMs": 300000, "incrementMs": 0 } }`.
- `GET /games/:gameId` — read the authoritative snapshot and current clock.
- `POST /games/:gameId/moves` — submit `{ "userId": "...", "expectedVersion": 1, "move": { "from": "e2", "to": "e4" } }`.
- `POST /games/:gameId/resign` — resign using `userId` and `expectedVersion`.
- `POST /games/:gameId/draw-offers` — offer a draw.
- `POST /games/:gameId/draw-acceptance` — accept the opponent's pending draw offer.

Every successful mutation returns a new snapshot and increments its version. Clients must submit the version they last observed; stale writes are rejected with HTTP 409.

**Prototype limitations — do not deploy this as a production competition server yet:**

1. Games live only in process memory and disappear on restart. A transactional PostgreSQL repository and concurrency-safe updates are required before horizontal scaling.
2. The preview accepts `userId` in request bodies. This is not authentication. Replace it with verified session/JWT identity and authorization before exposing the API publicly.
3. Clock adjudication is server-side, but timeout mating-possibility adjudication needs a complete FIDE-compliant implementation and fixtures.
4. WebSocket delivery, reconnect/resume, rate limits, anti-cheat telemetry, audit logs and dispute workflows remain to be implemented.
5. The API has no wallet, stake reservation, deposit, withdrawal or settlement endpoints. Real-money features remain disabled.


## PostgreSQL game-session schema

Migration: `database/migrations/0001_chess_game_sessions.sql`

It creates:
- `app_users` — stable UUID identity placeholder for the authentication phase.
- `chess_games` — current FEN, version, clock state and game lifecycle.
- `chess_game_players` — player-to-colour assignments.
- `chess_moves` — ordered, immutable move records with resulting FEN.
- `chess_game_results` — one immutable final result per game.
- `chess_game_events` — versioned audit/event history.

The TypeScript `GameRepository` port defines the persistence boundary. Its PostgreSQL adapter is not yet connected to the HTTP service. The current HTTP preview still stores games in memory. The repository implementation must use transactions and row locking / compare-and-swap version checks so a move, clock update, result and event cannot partially commit.
