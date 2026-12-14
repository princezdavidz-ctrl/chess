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


## PostgreSQL-backed runtime

The API selects durable storage when `DATABASE_URL` is present; without it, the in-memory preview remains active.

Required setup:

1. Create a PostgreSQL database.
2. Apply `database/migrations/0001_chess_game_sessions.sql`.
3. Set `DATABASE_URL` in the backend environment. Set `PGSSL=true` when the provider requires verified TLS.
4. Create authenticated user rows in `app_users` before creating games. The current preview route still accepts caller-supplied IDs and is not a production authentication mechanism.
5. Install dependencies with `npm install`, then run `npm run typecheck` and `npm run build`.

The PostgreSQL repository writes game state, newly accepted moves, final result and audit event within one transaction. It locks the game row and verifies the expected version before updating. The persistent service rebuilds the chess engine by replaying the stored move history and checks that the replayed FEN matches the saved position.

**Still not production-ready:** identity is not authenticated; the database migration has not been applied to a live instance; no integration test has run; and the timeout material rule still needs full FIDE adjudication. The HTTP service's PostgreSQL mode expects UUID user IDs that already exist in `app_users`.


## Player authentication

Migration: `database/migrations/0002_authentication.sql`

Set these backend environment variables:
- `DATABASE_URL` — PostgreSQL connection string.
- `AUTH_ACCESS_SECRET` — cryptographically random secret of at least 32 characters. Keep it private and do not commit it.

Authentication endpoints:
- `POST /auth/register` — `{ "email": "...", "username": "...", "password": "...", "displayName": "..." }`
- `POST /auth/login` — `{ "identifier": "email-or-username", "password": "..." }`
- `POST /auth/refresh` — `{ "refreshToken": "..." }` (rotates and revokes the old refresh token)
- `POST /auth/logout` — `{ "refreshToken": "..." }`
- `GET /auth/me` — requires `Authorization: Bearer <accessToken>`

Passwords are bcrypt-hashed. Access tokens are short-lived HS256 JWTs; refresh tokens are random opaque values stored only as SHA-256 hashes and rotated on use. Game endpoints now derive the acting player from the verified access token. Clients cannot select another user ID in move, resign or draw requests.

Authentication requires PostgreSQL. Apply migrations 0001 and 0002 before starting the API. Without a database, auth routes return 503 and the in-memory game mode remains a local development preview.

**Before public launch:** add email/OTP verification and recovery, rate limiting and login throttling, device/session management, account deletion and privacy workflows, security headers, and production secret management. Store refresh tokens securely on the client. Do not enable real-money play based on this prototype.


## Authenticated real-time multiplayer

The HTTP server also exposes Socket.IO for live matches. The server remains authoritative: clients send move intent and the last observed version; accepted snapshots are broadcast to the authenticated game's room.

Connect with the Socket.IO client using the short-lived access token:

```ts
const socket = io(API_URL, { auth: { accessToken } });
socket.emit("game:join", { gameId }, (reply) => { /* { ok, game } or { ok, error } */ });
socket.on("game:state", (snapshot) => { /* render authoritative board and clocks */ });
socket.on("game:error", (error) => { /* show a recoverable action error */ });
```

Supported client events:
- `game:join` — authorize the user as a player and join the private game room; the current snapshot is returned.
- `game:move` — `{ gameId, expectedVersion, move: { from, to, promotion? } }`.
- `game:draw:offer`, `game:draw:accept`, `game:resign` — each requires `{ gameId, expectedVersion }`.
- `game:leave` — leave a room locally.

The server broadcasts `game:state` to both players after each accepted mutation. A reconnecting client must authenticate again, emit `game:join`, and replace its local state with the returned snapshot; it must not replay unacknowledged moves blindly. Acting identity always comes from the verified socket token, never from event payloads. Rooms are private to the two assigned players.

Install dependencies with `npm install`. Socket.IO shares the existing HTTP listener and uses same-origin defaults; configure an explicit origin allowlist at deployment if the API is hosted separately from the app. Clock values in snapshots are authoritative at their `lastStartedAt` timestamp; clients may animate a local display but must never decide flag fall or match result.

This is an initial real-time transport layer, not a production launch sign-off. Load tests, reconnect integration tests, token-expiry handling, per-user action throttles, and deployment origin policy still need verification. Real-money play remains disabled.


## Challenge marketplace and simulated-credit schema

Migration: `database/migrations/0003_challenge_marketplace_simulated_wallet.sql`

The migration adds:
- currency-specific simulated-credit wallets with integer minor-unit balances;
- append-only wallet ledger entries with idempotency keys;
- open/matched/cancelled/expired chess challenges;
- per-player stake reservation records.

The migration provides the persistence foundation for the implemented wallet and challenge services. Development credits are issued only through a guarded development endpoint. Challenge acceptance reserves both players' simulated stakes and creates the game in one PostgreSQL transaction. See [Challenge marketplace rules](../docs/challenge-marketplace.md) for the transaction and settlement behavior.

**Real-money deposits, withdrawals and cash-out are not implemented and must remain disabled.** The wallet schema enforces `wallet_mode = 'simulated'`.


## Challenge and simulated wallet API

Apply migrations 0001–0004 in order. Migration 0003 adds simulated wallets, immutable ledger entries, challenges and stake reservations. Migration 0004 adds the immutable simulated platform-fee ledger.

Authenticated routes:
- `POST /wallet/:currencyCode` — create the signed-in player's simulated wallet if it does not exist yet.
- `GET /wallet/:currencyCode` — read the signed-in player's wallet for a three-letter currency code.
- `POST /wallet/development-credits` — development-only credit issuance. Body: `{ "currencyCode": "KES", "amountMinor": 100000 }`. This is disabled unless `NODE_ENV` is not `production` and `ALLOW_DEVELOPMENT_CREDITS=true`.
- `GET /challenges` — list open challenges from other players.
- `POST /challenges` — create a challenge. Body: `{ "stakeMinor": 1000, "currencyCode": "KES", "initialTimeMs": 300000, "incrementMs": 0, "expiresInMinutes": 60 }`.
- `POST /challenges/:id/accept` — atomically reserve both simulated stakes and create the game.
- `POST /challenges/:id/cancel` — cancel the creator's open challenge.

On authoritative match completion, the API settles associated challenge reservations. Draws refund each original stake in full and charge no commission. Wins credit the winner with the pot less `PLATFORM_COMMISSION_BPS` (basis points, default 0; maximum 2000). The fee is recorded in the immutable simulated platform-fee ledger. Set a disclosed commission only after the product's fee policy is finalized.

Example development environment:
```env
DATABASE_URL=postgresql://...
AUTH_ACCESS_SECRET=<random-secret-at-least-32-characters>
PGSSL=true
ALLOW_DEVELOPMENT_CREDITS=true
PLATFORM_COMMISSION_BPS=0
```

**Important:** development credits have no cash value and cannot be deposited, withdrawn, transferred out or redeemed. Do not enable development-credit issuance in production. This implementation is not a legal or licensing approval for real-money contests.


## Flutter client configuration

The mobile app now has a player sign-in/registration screen and an initial KES challenge marketplace screen. The client stores access and refresh tokens using Flutter Secure Storage.

Set the API origin at build time:
```bash
flutter pub get
flutter run --dart-define=CHESS_API_URL=http://10.0.2.2:3000
```
Use the appropriate reachable API host for a physical device or iOS simulator; `10.0.2.2` is the Android emulator host alias. The marketplace currently displays KES challenges only. Additional currencies and OTP verification remain follow-up work.


## Daraja M-Pesa sandbox (STK Push)

Migration: `database/migrations/0011_mpesa_sandbox_payment_intents.sql`.

The backend includes an isolated Daraja sandbox adapter. Configure `DARAJA_ENV=sandbox`, `DARAJA_ENABLED=true`, `DARAJA_CONSUMER_KEY`, `DARAJA_CONSUMER_SECRET`, `DARAJA_SHORTCODE`, `DARAJA_PASSKEY`, and an HTTPS `DARAJA_CALLBACK_URL` using the sandbox credentials from the Safaricom developer portal.

- `POST /payments/mpesa/stk` — authenticated STK Push request; body contains `phoneNumber` and whole-number `amountKes`.
- `GET /payments/:paymentId` — authenticated status lookup belonging to the signed-in user.
- `POST /payments/mpesa/callback` — Daraja callback receiver.

Apply migration 0011 after 0010. This sandbox integration writes payment-intent records only. It never credits simulated wallets, creates stake funds, or enables withdrawals. No live Daraja host is implemented. Do not put credentials in GitHub or client code.


## Tournament finance and global schedules

Apply database migrations in order through `database/migrations/0012_global_tournament_financials.sql`. See the root `docs/tournament-crm.md` for global tournament configuration, simulated entry accounting, fee allocations, refunds and prize-winner records. No live-money collection or prize payout is enabled.
