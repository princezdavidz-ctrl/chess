# Chess Underground — System Architecture

## Product decisions

- Board orientation: automatic; the current player's pieces appear at the bottom.
- Opponents: human opponents and computer AI. AI games are practice-only and never stake-eligible.
- Ratings: independent Bullet, Blitz, Rapid, and Classical ratings.
- Development currency: simulated credits only.
- Match draw: return each player's full reserved stake. No commission is charged on a draw.

## System boundaries

### Flutter client

Responsible for presentation and player interaction:
- Authentication and player profile.
- Challenge discovery and creation.
- Chessboard rendering, move input, clocks, and move history.
- Wallet display for simulated credits.
- Match history, ratings, and notifications.

The client is not trusted to decide legal moves, elapsed time, match outcome, or settlement.

### Node.js / TypeScript backend

Responsible for authoritative operations:
- Authentication and authorization.
- Challenge lifecycle and matchmaking.
- Chess rules validation and canonical game state.
- Server-side clocks and timeout adjudication.
- WebSocket event delivery and reconnect recovery.
- Wallet ledger, stake reservations, refunds, and settlement simulation.
- Rating updates and audit events.

### PostgreSQL

Stores durable user, challenge, match, move, wallet-ledger, reservation, result, rating, and audit records. Money-like values use integer minor units (or integer simulated-credit units) and an explicit ISO currency code; do not use floating-point arithmetic for balances.

## Match lifecycle

`OPEN → ACCEPTED → FUNDS_RESERVED → READY → IN_PROGRESS → COMPLETED → SETTLED`

Additional terminal or recovery states must include expiry, cancellation, dispute, and refund. Every transition is validated by the backend and recorded.

## Match integrity

1. The backend creates the match and assigns colours.
2. Both players' simulated stakes are reserved atomically.
3. Clients send move intents with a match version / sequence number.
4. The backend validates each move against the authoritative position and clock.
5. The backend broadcasts the accepted move and updated state.
6. The backend adjudicates the result and records it immutably.
7. Settlement runs idempotently: winner receives the eligible pot less the configured commission; a draw refunds each player's original stake in full.

A client must never be able to submit a claimed result or directly release a reservation.

## Chess rules

Support legal movement, check, checkmate, stalemate, castling, en passant, promotion, repetition, move-count draws, insufficient material, resignation, agreed draws, and timeout. Implement claim-based and automatic draw rules distinctly. Timeout adjudication must account for whether the opponent has mating possibility under the selected ruleset.

## Security and compliance boundary

Real-money features remain disabled. Before enabling them, obtain qualified Kenyan legal advice and confirmation from the relevant regulator on classification and licensing; approve the payment and custody/escrow model; implement KYC, age assurance, AML/fraud controls, dispute handling, auditability, and responsible-play controls. Do not hold customer funds in an ordinary application database or describe simulated credits as cash.
