# Player profiles and match replay

## Player profiles

Authenticated clients can view public player profiles.

- `GET /players/:playerId/profile`
- Returns the player's public display name, username, join date, Bullet/Blitz/Rapid/Classical ratings and aggregate record.
- Private account data such as email, password hashes and session tokens is never returned.
- Inactive or unknown accounts return `404 PLAYER_NOT_FOUND`.

## Completed match replay

- `GET /games/:gameId/replay`
- Requires authentication.
- Returns a replay only for a completed human challenge match.
- Includes white/black display names, result, termination reason, initial time control, initial FEN, ordered SAN moves, and the resulting FEN after every ply.
- Includes a PGN export string with standard headers and the final result.
- Active, practice-only, AI and unknown games are not exposed by this endpoint.

The replay viewer can step to any ply, jump to the first/final position, select individual moves, and copy PGN. Replays use stored authoritative move records; the client does not recalculate or adjudicate results.
