# Fair play, reports, disputes and administration

## Player reports

Authenticated participants may submit one report per match using:

- `POST /games/:gameId/reports`
- Body: `{ "category": "suspected_engine_use|collusion|abusive_behavior|stalling|other", "details": "..." }`
- Only a player seated in the match can report the opponent.
- Details must be 10–2,000 characters.
- A report enters a human review queue; it does not automatically change a result or sanction a player.

## Match disputes

- `POST /games/:gameId/disputes`
- Body: `{ "category": "result_error|clock_issue|disconnect|conduct|other", "details": "..." }`
- Only a participant in a completed match may dispute it, within seven days.
- One dispute per player per game.
- Dispute outcomes are recorded as upheld, rejected or closed. This workflow does not silently modify the immutable original game result. Any future result correction needs a separately designed, audited adjudication workflow.

## Fair-play signals

The backend records low-confidence review signals for:
- unusually dense very-fast move intervals for an individual player;
- repeated matches between the same pair with a strong one-sided winner pattern.

These heuristics are not proof of cheating. Premoves, accessibility needs, network timing and legitimate play can produce unusual timing patterns. Signals never automatically change a result, rating or account status. A human moderator must review evidence.

## Player sanctions

Supported actions:
- warning;
- temporary competitive-play suspension (1 hour to 90 days);
- permanent competitive-play suspension.

Suspensions block new challenge creation, challenge acceptance and direct game creation. Existing matches can still be completed. Moderators must supply a written reason. Sanctions can be revoked by an administrator. Players can inspect notices through `GET /moderation/me`.

## Admin access and endpoints

Admin routes require an authenticated account with `app_users.is_admin=true`.

- `GET /admin/moderation/queue`
- `PATCH /admin/reports/:id` — `reviewing|resolved|dismissed`
- `PATCH /admin/disputes/:id` — `reviewing|upheld|rejected|closed`
- `PATCH /admin/signals/:id` — `reviewing|cleared|actioned`
- `POST /admin/players/:id/sanctions`
- `POST /admin/sanctions/:id/revoke`

Grant the first administrator manually through a trusted database operator after verifying the account:

```sql
UPDATE app_users
SET is_admin = TRUE
WHERE email_normalized = 'verified-admin@example.com';
```

Do not expose admin promotion through a public registration or client API. Use a verified account and rotate administrative access through controlled operations.

All admin decisions are written to the append-only `moderation_action_log`. Migration `0006_fair_play_and_moderation.sql` must be applied after migrations 0001–0005.

## Current limits

This is a first moderation workflow. It does not include evidence-file uploads, a formal appeal process, automatic suspension expiry notifications, staff assignment, or independent adjudicator separation. These should be added before a public competitive launch. Real-money play remains disabled.
