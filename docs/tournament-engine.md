# Tournament engine

Migration order: apply migrations 0001 through 0007, then 0008.

## Round generation
- Organizers start a tournament from the CRM. Starting creates the first round automatically.
- Use **Generate next round** after every pairing in the current round is complete.
- Swiss pairings group players by current score, avoid repeat opponents where possible, award no more than one bye per player, and balance colours heuristically. Planned Swiss rounds are derived from the capacity (minimum 3, maximum 9).
- Knockout round one uses seed order and bracket byes. Later rounds advance decisive game winners. Drawn knockout matches block progression until a decisive result is recorded; no unapproved automatic tie-break is applied.
- Every non-bye pairing creates an authoritative row in chess_games, chess_game_players and chess_game_events, so existing authenticated game APIs and live Socket.IO transport are reused.
- Standings are derived from tournament pairings and immutable chess_game_results. Swiss scoring is win=1, draw=0.5, loss=0, bye=1. Knockout ordering reflects wins and losses.
- Round and pairing records are retained for auditability.

## Endpoints
- POST /admin/tournaments/:id/rounds/generate
- GET /admin/tournaments/:id/rounds
- GET /admin/tournaments/:id/standings
- GET /tournaments/:id/rounds (authenticated)
- GET /tournaments/:id/standings (authenticated)

No cash entry fees or prize payouts are implemented. Knockout draw adjudication and advanced Swiss tie-break systems remain future work.
