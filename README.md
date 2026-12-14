# Chess Underground

Chess Underground is a Flutter-based online chess competition platform. Players can create or accept human challenges, practise against a server-side computer opponent, use human-only Quick Play matchmaking, and compete across Bullet, Blitz, Rapid, and Classical formats.

## Development safety

- Development uses simulated credits only.
- No real deposits, withdrawals, or cash-value balances are enabled.
- Real-money competition remains disabled until legal classification, licensing, payment, custody/escrow, KYC/age, AML, and consumer-protection requirements have been reviewed and approved.
- The backend is authoritative for legal moves, clocks, match results, and all wallet/settlement operations.
- AI opponents are practice-only and cannot enter stake-based matches.

## Repository layout

- `mobile/`: Flutter client.
- `backend/`: Node.js/TypeScript API and real-time game server.
- `database/`: database migrations and seed data.
- `admin/`: future administration console.
- `docs/`: architecture, game rules, engine integration, and settlement specifications.

## Initial product decisions

- Board orientation automatically follows the player's colour.
- Opponents include human players and computer AI; AI is practice-only.
- Ratings are separate for Bullet, Blitz, Rapid, and Classical.
- Drawn stake matches refund both players' reserved simulated credits in full.
- Commission rules will be configurable and disclosed before any real-money launch.

## Planned implementation sequence

1. Repository foundation and Flutter app shell.
2. Chess engine evaluation and integration behind a domain interface.
3. Server-authoritative chess validation and clocks.
4. Online matchmaking and reconnect handling.
5. Challenge marketplace and simulated wallet reservations.
6. Ratings, history, leaderboard, and practice AI.
7. Admin, dispute, anti-cheat, and compliance readiness.
8. Integration verification and merge.

See [Architecture](docs/architecture.md) and [Chess engine integration plan](docs/chess-engine-integration.md).


## Tournament CRM

The organizer console is in [`crm/index.html`](crm/index.html). Setup, admin provisioning, API routes and current boundaries are documented in [`docs/tournament-crm.md`](docs/tournament-crm.md). Database migration: `backend/database/migrations/0007_tournament_management.sql`.

## Tournament engine

Swiss and knockout round generation, authoritative tournament games, and standings are implemented in [`backend/src/modules/tournaments/tournament-engine.service.ts`](backend/src/modules/tournaments/tournament-engine.service.ts). Organizer controls are in the Tournament CRM. Apply database migrations `0001` through `0008` in order; see [`docs/tournament-engine.md`](docs/tournament-engine.md) and [`docs/tournament-crm.md`](docs/tournament-crm.md).

## Player tournament experience

The Flutter app includes tournament discovery, registration, rounds, standings and links into assigned live games. See [Player tournament experience](docs/player-tournament-experience.md).


## Practice engine

A free server-side chess practice engine endpoint is available at `POST /practice/engine-move`; see [Practice engine](docs/practice-engine.md). The Flutter board adapter and difficulty selector are connected.

## Main navigation

The Flutter app now uses a persistent bottom navigation shell for Home, Play, Tournaments, Ratings and Account. Quick Play is currently a lobby entry point; rating-based matchmaking is still pending.


## Human Quick Play

Rating-based, human-only matchmaking is available through the Quick Play mobile screen. See [Matchmaking](docs/matchmaking.md). Apply migration `0009_human_matchmaking_queue.sql` after the previous migrations before enabling the feature.


## Draw claims

Live matches support server-validated current-position threefold-repetition and fifty-move draw claims. See [Draw claims and clock rules](docs/draw-claims-and-clock-rules.md). Apply migration `0010_draw_claims.sql` after the matchmaking migration.

## Authentication UX

The Account tab displays the signed-in player profile and supports sign-out. Authenticated API requests recover expired access tokens through serialized refresh-token rotation. Email OTP, password recovery and account deletion remain pending. See [Authentication UX](docs/authentication-ux.md).


## M-Pesa sandbox

An isolated Safaricom Daraja sandbox STK Push adapter is implemented for integration testing. It records sandbox payment attempts but does not credit player wallets or enable cash stakes/withdrawals. Configure sandbox credentials only through backend environment secrets and apply migration `0011_mpesa_sandbox_payment_intents.sql`. See [Daraja sandbox setup](docs/mpesa-daraja-sandbox.md).


## Global tournaments and prize administration

The Tournament CRM now supports global schedules, free/paid entry configuration, fixed prize commitments, configurable platform transaction-fee allocations and a tournament finance report. Paid entries and platform fees currently use simulated development credits only. Winner selection is recorded after tournament completion as payout pending approval; no cash prize is transferred. See [Global tournament finance and CRM](docs/tournament-crm.md). Apply database migrations through `0012_global_tournament_financials.sql`.
