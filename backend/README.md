# Chess Underground API

## Chess engine

The chess rules adapter is in `src/modules/chess`.

- `ChessRulesEngine` is the application-owned contract.
- `ChessJsAdapter` wraps `chess.js`.
- Do not use client-submitted FEN or game-over claims as authoritative state.
- Persist the accepted move record and resulting FEN after each server-validated move.

Install and type-check:

```bash
npm install
npm run typecheck
npm run build
```

The adapter distinguishes claimable draws (threefold repetition and 50-move rule) from automatic endings (fivefold repetition, 75-move rule, stalemate, and insufficient material). The match service must implement a player's draw claim explicitly.
