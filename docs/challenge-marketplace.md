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

## Migration

Apply `database/migrations/0003_challenge_marketplace_simulated_wallet.sql` after migrations 0001 and 0002. This adds schema only; the marketplace API and transactional wallet service are subsequent implementation tasks. No simulated credits are issued by this migration.
