# Draw claims and clock adjudication

## Claimable draws

The authoritative game services now expose a player action for claiming a draw in the current position:

- Threefold repetition: the current position (including side to move, castling rights and en-passant state) has occurred at least three times.
- Fifty-move rule: at least 100 half-moves have elapsed since the last pawn move or capture.

The server rebuilds the position from the persisted move history before checking claims. A client cannot supply a claim reason or force a draw. If neither condition is currently claimable, the server rejects the claim. The live match screen exposes a claim action and displays the server's response.

This implementation covers claims based on the current position. Claims based on an announced move that would create the condition are not yet implemented.

## Automatic draws

Fivefold repetition, the seventy-five-move rule, stalemate and insufficient material remain automatic-draw conditions in the engine adapter.

## Migration

Apply `0010_draw_claims.sql` after migrations `0001` through `0009`. It expands the immutable result reason constraint for the two explicit draw-claim outcomes.

## Remaining adjudication work

- Complete FIDE timeout adjudication: determine whether any legal sequence can produce checkmate for the player who did not flag, rather than relying only on the engine's insufficient-material shortcut.
- Add comprehensive edge-case tests for repetition identity, en-passant rights, castling rights, half-move counters, clock flag fall and concurrent claims.
- Implement claims based on an announced intended move.
