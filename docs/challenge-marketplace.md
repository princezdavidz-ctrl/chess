# Challenge marketplace and simulated-credit rules

## Current scope

The marketplace is designed for human-versus-human challenges. A challenge advertises:
- stake amount in integer minor units;
- ISO 4217 currency code;
- initial clock time and increment;
- creator and expiry time.

Only challenges with the same currency, stake and selected time-control terms should be eligible for a direct match. A player cannot accept their own challenge. AI practice games are not listed and cannot use this flow.

## Lifecycle

`open -> matched`
`open -> cancelled`
`open -> expired`

Acceptance must be one database transaction:
1. Lock the challenge row and verify it is still open and unexpired.
2. Lock both players' wallets for the challenge currency in a stable order.
3. Verify both simulated-credit balances can cover the stake.
4. Move each stake from available to reserved and append immutable ledger entries.
5. Create the authoritative chess game and both player seats.
6. Create one reservation record for each player.
7. Mark the challenge matched and attach the game ID.
8. Commit; any failure rolls the entire operation back.

A unique reservation per challenge/player, ledger idempotency keys, row locks and the challenge status transition prevent duplicate acceptance and double-reservation.

## Settlement rules

- Win: the winner receives both reserved stakes less the disclosed platform commission.
- Draw: each player receives their original reserved stake in full; no draw commission.
- Cancelled or expired before acceptance: no reservation exists and no balance changes.
- Disputed or interrupted match: keep reservations frozen until a documented resolution path is applied.

Amounts are `BIGINT` minor units, never floating point. Wallets are currency-specific. A wallet row is always `simulated`; the migration intentionally prevents another wallet mode. Ledger entries are append-only.

## Security and operational constraints

- Never accept a balance, wallet owner, stake settlement, winner or commission amount from a client as authoritative.
- Use authenticated identity from the verified session.
- Enforce challenge acceptance and wallet reservation in one PostgreSQL transaction.
- Add rate limits, idempotency, audit events and dispute handling.
- Do not create a deposit, withdrawal, cash-out or real-money wallet path from this schema.
- Do not enable real-money play until Kenyan regulatory classification, licensing, compliant payment/custody arrangements and legal review are complete.

## Implementation status

The backend now exposes authenticated wallet and challenge routes. Challenge acceptance, stake reservation and game creation share one PostgreSQL transaction. Completed challenge games trigger settlement through the authoritative game API and Socket.IO path. Development credit issuance is disabled unless `ALLOW_DEVELOPMENT_CREDITS=true` and `NODE_ENV` is not `production`.

Apply migrations `0001` through `0004` in order. Migration 0003 adds the simulated wallet and challenge tables; migration 0004 adds the immutable simulated platform-fee ledger. The Flutter client currently supports KES marketplace browsing and challenge creation/acceptance. OTP verification, expanded currency selection, dispute handling and production hardening remain outstanding.


## Online match client integration

The Flutter marketplace now opens `OnlineMatchScreen` immediately after the server accepts a challenge and returns its `gameId`. The screen loads the authoritative snapshot from `GET /games/:id`, authenticates a Socket.IO connection with the access token, joins the participant-only game room, and applies versioned `game:state` snapshots. Moves, draw offers/acceptance, and resignation are sent as server actions with the current `expectedVersion`; the client board is rebuilt from the returned FEN and is not authoritative. Board orientation follows the signed-in player's assigned seat, keeping that player's pieces at the bottom. The screen displays server clock values and refreshes its display each second.

This integration is committed but has not yet been compiled or exercised against a running PostgreSQL/API environment. Reconnect snapshot recovery, token refresh during a long match, move promotion UX, player display names, and robust timeout adjudication remain follow-up work. The app must continue to treat balances as simulated credits only.


## Active matches

Authenticated `GET /games?limit=50` returns active games for the signed-in player only. Both the in-memory development service and PostgreSQL-backed service implement `listActiveForUser`; the persistent implementation reloads each snapshot through the authoritative session service so clock expiry can be adjudicated while the list is requested. The Flutter marketplace loads this list alongside the wallet and open challenges, and each active match opens the shared online match screen. This gives both the challenge creator and accepter a route back into the same game after leaving the board. The list can be refreshed manually or by pull-to-refresh.
