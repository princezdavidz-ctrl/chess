# Practice chess engine

Chess Underground exposes a free, non-rated practice engine endpoint backed by `chess.js`.

## Endpoint

`POST /practice/engine-move` accepts JSON:

```json
{
  "fen": "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
  "difficulty": "beginner"
}
```

Difficulty values are `beginner`, `intermediate`, and `advanced`. The service validates the FEN, generates legal moves, applies a minimax material evaluation with alpha-beta pruning, and returns the selected move plus resulting FEN. The search depths are 1, 2 and 3 plies respectively.

Example response:

```json
{
  "move": { "from": "e7", "to": "e5", "san": "e5" },
  "fen": "...",
  "difficulty": "beginner",
  "engine": "chess.js minimax"
}
```

## Safety and product boundaries

- Practice games are not rated and cannot enter matchmaking or tournament pairings.
- The endpoint accepts a FEN, not a user identity or wallet instruction.
- Invalid positions and already-completed positions return HTTP 400.
- This is a lightweight baseline engine, not Stockfish strength. Advanced is deeper search, not a calibrated Elo level.
- The Flutter practice screen now sends its current FEN to this endpoint after each human move, applies the returned FEN, and exposes Beginner, Intermediate and Advanced difficulty selection.
- Apply normal API rate limiting before exposing this endpoint publicly at scale.
