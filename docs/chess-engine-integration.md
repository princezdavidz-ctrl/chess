# Chess Engine Integration Plan

## Objective

Use a proven chess rules implementation without coupling chess logic to Flutter widgets, matchmaking, or wallet settlement. The same ruleset must be enforced by the backend, which is authoritative for competitive games.

## Evaluation approach

### Flutter board and interaction

Evaluate `chess_interface` first as a Flutter board / interaction candidate. Before adding it as a dependency, verify:
- Current published version and supported Flutter/Dart SDK range.
- Legal move generation and promotion behavior.
- Castling and en-passant support.
- Position import/export (FEN) and move notation (SAN/PGN), if required.
- License compatibility with the intended commercial distribution.
- Accessibility, board orientation, animation, and maintenance status.

Do not assume a visual board widget is itself a trusted game engine.

### Backend rules engine

Use a server-side Node.js chess rules library such as `chess.js` as the initial candidate. Verify the current version, license, rule coverage, and API before implementation. Wrap it behind an internal `ChessRulesEngine` interface so the implementation can be replaced without changing match, wallet, or API modules.

The backend must validate every competitive move. Flutter may perform local validation for responsiveness, but the server response is canonical.

## Domain interface

The engine adapter should expose operations equivalent to:
- Create a standard starting position.
- Load and serialize a position (FEN).
- List legal moves.
- Validate and apply a move.
- Return SAN and UCI move representations.
- Return check, checkmate, stalemate, and terminal status.
- Return claimable and automatic draw conditions separately.
- Export move history (PGN where supported).

Do not let the engine package's types leak into feature modules. Convert them into app-owned DTOs.

## Rules acceptance checklist

- [ ] Standard legal movement and king safety.
- [ ] Castling rights and attacked transit squares.
- [ ] En passant, including discovered-check legality.
- [ ] Pawn promotion to queen, rook, bishop, or knight.
- [ ] Check, checkmate, and stalemate.
- [ ] Threefold repetition claim and fivefold repetition automatic draw.
- [ ] Fifty-move claim and seventy-five-move automatic draw.
- [ ] Insufficient material.
- [ ] Resignation and draw by agreement.
- [ ] Timeout adjudication, including mating-possibility handling.
- [ ] FEN import/export and move-history consistency.
- [ ] Reconnect restores the authoritative position and remaining clocks.

## AI practice

AI is a separate practice opponent service. It may use a local or server-side engine, but AI matches must be tagged `practice`, have no stake reservation, and be excluded from competitive rating changes unless a separate practice rating is explicitly introduced.

## Integration phases

1. Add app-owned chess domain models and the engine interface.
2. Implement an adapter around the selected backend rules library.
3. Add deterministic unit coverage for special moves and terminal states.
4. Add the Flutter board adapter and auto-orientation.
5. Add server-authoritative clocks and move sequencing.
6. Run client/server position parity checks using shared FEN and move fixtures.

## Important

Package selection is not final until version, API, licence, and SDK compatibility are verified. Keep the first implementation behind an adapter and do not copy code from unrelated chess applications without reviewing its licence and provenance.
