# Chess Underground Tournament CRM

The first Tournament Operations CRM is a browser-based admin console in `crm/index.html`.

## Capabilities

- Sign in with an existing Chess Underground account.
- Admin-only access enforced by the backend, not by hiding UI controls.
- Create tournament drafts with name, description, Swiss or knockout format, start time, registration deadline, player capacity and chess clock.
- Open or close registration, start, complete or cancel a tournament using validated status transitions.
- View participant roster and registered-player totals.
- Players can register and withdraw through authenticated API routes.
- Organizers can check players in, withdraw them from the roster or mark them eliminated.
- Administrative actions are recorded in `tournament_admin_audit`; audit rows are protected against update/delete.

## Backend setup

1. Apply database migrations in order through `0007_tournament_management.sql`.
2. Configure `DATABASE_URL` and `AUTH_ACCESS_SECRET`.
3. Provision the first organizer account out of band:

```sql
UPDATE app_users
SET is_admin = TRUE
WHERE email_normalized = 'verified-organizer@example.com';
```

4. Host `crm/index.html` on HTTPS. The CRM is a static file and does not host its own API.
5. If the CRM is served from a different origin than the API, set `CRM_ORIGIN` to that exact origin (scheme + host + optional port), for example `https://chess-crm.example.com`. Do not use a wildcard. If reverse-proxied from the same origin, this variable is unnecessary.
6. Open the CRM, enter the API base URL, and sign in with the provisioned admin account.

Access tokens are kept in browser session storage and are cleared when the organizer signs out or the browser session ends. Use HTTPS for both CRM and API.

## API

- `GET /admin/tournaments` — admin tournament list.
- `POST /admin/tournaments` — create a draft.
- `GET /admin/tournaments/:id` — tournament and roster.
- `GET /admin/tournaments/:id/roster` — roster.
- `PATCH /admin/tournaments/:id/status` — validated lifecycle transition.
- `PATCH /admin/tournaments/:id/players/:playerId` — update participant status.
- `GET /tournaments` — public list of published/non-cancelled tournaments.
- `GET /tournaments/:id` — authenticated tournament detail.
- `POST /tournaments/:id/register` — authenticated player registration.
- `POST /tournaments/:id/withdraw` — authenticated player withdrawal.

## Tournament engine

Migration `0008_tournament_rounds_and_pairings.sql` adds round and pairing records. Starting a tournament creates its first round automatically. The CRM's **Rounds & standings** view displays boards, game IDs, round state and standings; organizers can generate the next round once all games in the current round finish.

See [Tournament engine](tournament-engine.md) for Swiss pairing rules, knockout progression, standings and API details.

No real-money entry fees or prize payments are supported; the CRM does not collect money. Tournament games use the authoritative chess game service and remain separate from stake challenges.


## Global tournaments, duration, prizes and platform-fee accounting

Migration: `0012_global_tournament_financials.sql` (apply after `0011_mpesa_sandbox_payment_intents.sql`).

The CRM now configures:
- Global visibility (published in the app) or private visibility (not publicly discoverable).
- Start, end and registration-close timestamps, interpreted in the organizer-selected IANA timezone.
- Free or paid entry. Paid entry currently deducts non-redeemable simulated credits from the player's KES/selected-currency wallet.
- A fixed prize commitment in the tournament currency.
- Platform transaction fee percentage (0–20%) and a platform destination ledger account code.
- Tournament financial summary with gross entries, refunds, net entry proceeds, fee allocations, configured prize, winner and prize status.

For every paid registration, the service transactionally debits the player's simulated wallet, writes an immutable wallet entry, records the gross entry, calculates the platform fee in basis points, and allocates that fee to the configured platform account code in the immutable tournament financial ledger. Player withdrawals and tournament cancellation refund simulated entry credits and reverse the corresponding platform-fee allocation.

When an organizer completes a tournament, the backend requires all pairings to be complete, determines the winner from tournament results, and records a prize-winner allocation. The prize status becomes `payout_pending_approval`. This is an accounting commitment only, not a cash transfer or actual prize payment.

Admin endpoint:
- `GET /admin/tournaments/:id/finance` — summary of simulated entry, fee, refund and prize records.
- `GET /admin/tournament-finance/accounts` — cross-tournament platform fee totals grouped by destination ledger account code and currency.

Player app:
- Global tournaments show schedule, duration, entry type, entry amount and configured prize.
- Paid-entry registration shows the simulated fee and platform allocation.
- Private tournaments are not listed or accessible through public player registration routes.

### Financial and legal boundary

The platform account code is an internal ledger destination, not a connected bank, M-Pesa or payment-provider account. The current financial workflow does not collect real money, hold cash, pay prizes or convert simulated credits into value. Daraja sandbox callbacks do not fund tournament entries. Real-money entry and prize payment require legal/regulatory clearance for the relevant jurisdictions, approved payment/custody arrangements, KYC/age controls, AML/fraud safeguards, refunds, disputes, tax and payout reconciliation. Keep all cash collection and cash payout disabled until those controls are approved.


Swiss tournaments with unresolved ties among the leading players are not automatically completed or awarded. The organizer must resolve a playoff or tie-break before marking the event complete. The current release does not provide an automated Swiss tie-break round generator.
