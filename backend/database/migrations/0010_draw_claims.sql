-- Add explicit claimable-draw result reasons.
ALTER TABLE chess_game_results
  DROP CONSTRAINT IF EXISTS chess_game_results_reason_check;
ALTER TABLE chess_game_results
  ADD CONSTRAINT chess_game_results_reason_check CHECK (reason IN (
    'checkmate', 'stalemate', 'automatic_draw', 'draw_agreed',
    'draw_claim_threefold', 'draw_claim_fifty_move',
    'resignation', 'timeout', 'abandoned', 'adjudication'
  ));
