-- Chess Underground: durable game-session foundation.
-- Apply with a PostgreSQL migration runner. All time values are integer milliseconds.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS app_users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE,
  username TEXT UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (email IS NOT NULL OR username IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS chess_games (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'completed', 'abandoned', 'disputed')),
  initial_time_ms BIGINT NOT NULL CHECK (initial_time_ms > 0),
  increment_ms BIGINT NOT NULL CHECK (increment_ms >= 0),
  white_remaining_ms BIGINT NOT NULL CHECK (white_remaining_ms >= 0),
  black_remaining_ms BIGINT NOT NULL CHECK (black_remaining_ms >= 0),
  active_color CHAR(1) CHECK (active_color IN ('w', 'b')),
  clock_started_at TIMESTAMPTZ,
  current_fen TEXT NOT NULL,
  version BIGINT NOT NULL DEFAULT 1 CHECK (version > 0),
  draw_offer_by UUID REFERENCES app_users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (status = 'active' AND active_color IS NOT NULL AND clock_started_at IS NOT NULL)
    OR status <> 'active'
  )
);

CREATE TABLE IF NOT EXISTS chess_game_players (
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  color CHAR(1) NOT NULL CHECK (color IN ('w', 'b')),
  joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (game_id, user_id),
  UNIQUE (game_id, color)
);
CREATE INDEX IF NOT EXISTS chess_game_players_user_idx ON chess_game_players(user_id, joined_at DESC);

CREATE TABLE IF NOT EXISTS chess_moves (
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  ply INTEGER NOT NULL CHECK (ply > 0),
  player_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  color CHAR(1) NOT NULL CHECK (color IN ('w', 'b')),
  from_square CHAR(2) NOT NULL,
  to_square CHAR(2) NOT NULL,
  san TEXT NOT NULL,
  lan TEXT NOT NULL,
  piece CHAR(1) NOT NULL,
  captured_piece CHAR(1),
  promotion_piece CHAR(1),
  move_flags TEXT NOT NULL,
  resulting_fen TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (game_id, ply),
  FOREIGN KEY (game_id, player_id) REFERENCES chess_game_players(game_id, user_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS chess_game_results (
  game_id UUID PRIMARY KEY REFERENCES chess_games(id) ON DELETE RESTRICT,
  winner_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  outcome TEXT NOT NULL CHECK (outcome IN ('white_win', 'black_win', 'draw')),
  reason TEXT NOT NULL CHECK (reason IN (
    'checkmate', 'stalemate', 'automatic_draw', 'draw_agreed', 'resignation', 'timeout',
    'abandoned', 'adjudication'
  )),
  completed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((outcome = 'draw' AND winner_user_id IS NULL) OR
         (outcome <> 'draw' AND winner_user_id IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS chess_game_events (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  event_type TEXT NOT NULL,
  actor_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  game_version BIGINT NOT NULL CHECK (game_version > 0),
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (game_id, game_version, event_type)
);
CREATE INDEX IF NOT EXISTS chess_game_events_game_idx ON chess_game_events(game_id, id);

-- A game result is immutable once recorded. Corrections must be explicit
-- adjudication events, never silent updates to the original result.
CREATE OR REPLACE FUNCTION prevent_chess_result_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'chess_game_results are immutable';
END;
$$;
DROP TRIGGER IF EXISTS chess_game_result_immutable ON chess_game_results;
CREATE TRIGGER chess_game_result_immutable
BEFORE UPDATE OR DELETE ON chess_game_results
FOR EACH ROW EXECUTE FUNCTION prevent_chess_result_mutation();
