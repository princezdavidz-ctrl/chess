-- Tournament rounds, pairings and authoritative chess game links.
CREATE TABLE IF NOT EXISTS chess_tournament_rounds (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id UUID NOT NULL REFERENCES chess_tournaments(id) ON DELETE RESTRICT,
  round_number INTEGER NOT NULL CHECK (round_number > 0),
  status TEXT NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','in_progress','completed','cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at TIMESTAMPTZ,
  UNIQUE(tournament_id,round_number)
);
CREATE INDEX IF NOT EXISTS chess_tournament_rounds_tournament_idx
  ON chess_tournament_rounds(tournament_id,round_number);

CREATE TABLE IF NOT EXISTS chess_tournament_pairings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  round_id UUID NOT NULL REFERENCES chess_tournament_rounds(id) ON DELETE RESTRICT,
  board_number INTEGER NOT NULL CHECK (board_number > 0),
  white_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  black_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  bye_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  game_id UUID UNIQUE REFERENCES chess_games(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','in_progress','completed','cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(round_id,board_number),
  CHECK (
    (bye_user_id IS NOT NULL AND black_user_id IS NULL AND game_id IS NULL AND status='completed' AND bye_user_id=white_user_id)
    OR
    (bye_user_id IS NULL AND black_user_id IS NOT NULL AND black_user_id<>white_user_id AND game_id IS NOT NULL)
  )
);
CREATE INDEX IF NOT EXISTS chess_tournament_pairings_round_idx
  ON chess_tournament_pairings(round_id,status,board_number);
CREATE INDEX IF NOT EXISTS chess_tournament_pairings_game_idx
  ON chess_tournament_pairings(game_id) WHERE game_id IS NOT NULL;
