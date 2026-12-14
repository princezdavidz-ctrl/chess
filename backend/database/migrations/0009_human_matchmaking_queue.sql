-- Human-only rating-based quick-play queue.
CREATE TABLE IF NOT EXISTS chess_matchmaking_queue (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  rating_category TEXT NOT NULL CHECK (rating_category IN ('bullet','blitz','rapid','classical')),
  initial_time_ms INTEGER NOT NULL CHECK (initial_time_ms > 0),
  increment_ms INTEGER NOT NULL CHECK (increment_ms >= 0),
  rating_at_join INTEGER NOT NULL DEFAULT 1200 CHECK (rating_at_join >= 0),
  status TEXT NOT NULL CHECK (status IN ('waiting','matching','matched','cancelled','expired')),
  matched_game_id UUID REFERENCES chess_games(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((status = 'matched') = (matched_game_id IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS chess_matchmaking_one_active_per_user
  ON chess_matchmaking_queue(user_id) WHERE status IN ('waiting','matching');
CREATE INDEX IF NOT EXISTS chess_matchmaking_candidates
  ON chess_matchmaking_queue(rating_category,initial_time_ms,increment_ms,status,created_at)
  WHERE status='waiting';
CREATE INDEX IF NOT EXISTS chess_matchmaking_user_recent
  ON chess_matchmaking_queue(user_id,created_at DESC);
