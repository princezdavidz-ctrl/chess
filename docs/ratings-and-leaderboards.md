# Competitive ratings, match history and leaderboards

Chess Underground maintains separate Bullet, Blitz, Rapid and Classical ratings.

## Rating policy

- Initial rating: 1,200 in each category.
- Rating system: Elo.
- K-factor: 32.
- Category is derived from estimated game duration: initial clock plus 40 increments.
  - Bullet: under 3 minutes.
  - Blitz: 3 minutes to under 10 minutes.
  - Rapid: 10 minutes through 60 minutes.
  - Classical: over 60 minutes.
- Only completed human-versus-human challenge matches count.
- AI/practice games and ordinary unrated games are excluded.
- Draws use a score of 0.5 for each player.
- Each game is processed once using the unique rated_games.game_id key.

These thresholds are an initial product policy and can be revised before public rating launch. They are based on estimated duration, not an official federation classification.

## API

All routes require a valid Bearer access token.

- `GET /ratings/me` — the signed-in player's four rating categories and W/D/L totals.
- `GET /leaderboards?category=rapid&limit=50` — public display names and ratings for one category.
- `GET /games/history?limit=30` — completed challenge matches, opponent, result, time control, simulated stake and rating change.

Valid leaderboard categories: `bullet`, `blitz`, `rapid`, `classical`.

## Database

Apply migration `0005_player_ratings_and_history.sql` after migrations 0001–0004.

- `player_ratings`: current rating and W/D/L aggregates per player/category.
- `rated_games`: one idempotency record per rated game.
- `rating_history`: immutable per-player rating changes for each game.

Ratings are updated after challenge settlement. The simulated stake shown in history is development-credit accounting only; it is not cash or redeemable value.
