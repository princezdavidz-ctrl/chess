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
