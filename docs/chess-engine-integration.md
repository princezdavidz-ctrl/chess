# Chess Engine Integration

## Selected initial candidates

- Flutter board: `chess_interface 1.2.1` (MIT). It provides a themed Flutter board widget and uses `chess_interface_dart` for local move interaction.
- Backend rules: `chess.js 1.4.0` (BSD-2-Clause). It provides legal move generation, FEN/PGN support, and check/checkmate/stalemate/draw detection.
- Both sit behind application-owned interfaces. The backend is authoritative for competitive games.

References:
- https://pub.dev/packages/chess_interface
- https://pub.dev/documentation/chess_interface/latest/
- https://www.npmjs.com/package/chess.js

## Backend adapter

`backend/src/modules/chess/domain/chess-rules-engine.ts` defines the app-owned contract.
`backend/src/modules/chess/engine/chess-js.adapter.ts` wraps chess.js and converts package moves into app-owned records.

The adapter keeps draw claims distinct from automatic endings. Threefold repetition and the 50-move rule are claimable; fivefold repetition and the 75-move rule are automatic. The match service must process claims and agreed draws explicitly.

## Flutter board integration

The mobile dependency is pinned to the published 1.2.1 package line. Its documented setup uses a `ChessBoardProvider`, `ChessBoardInterface`, and `ChessBoardWidget`. The board integration must:
- set `playAs` from the assigned match colour;
- enable `rotateBoard` for automatic player-relative orientation;
- render the server FEN as the canonical position;
- send move intents to the backend and reconcile only server-accepted moves;
- disable stake eligibility for AI practice matches.

The widget's local arbiter must not control online clocks, official match results, or settlement.

## Acceptance requirements before competitive play

- [ ] Legal movement and king safety.
- [ ] Castling rights and attacked transit squares.
- [ ] En passant, including discovered-check legality.
- [ ] Promotion to queen, rook, bishop, or knight.
- [ ] Check, checkmate, and stalemate.
- [ ] Threefold claim and fivefold automatic draw.
- [ ] Fifty-move claim and seventy-five-move automatic draw.
- [ ] Insufficient material.
- [ ] Resignation and agreed draw.
- [ ] Timeout adjudication, including mating-possibility handling.
- [ ] Reconnect restores canonical position, history, and clocks.
- [ ] Flutter and backend position parity using shared FEN/move fixtures.

The engine adapter is the first integration layer, not the full match adjudicator. The match service still owns clocks, resignation, draw offers, disconnections, timeout rules, and final results.
