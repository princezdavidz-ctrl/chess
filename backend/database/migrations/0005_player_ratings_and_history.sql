-- Competitive ratings and match-history records for human challenge matches.
CREATE TABLE IF NOT EXISTS player_ratings (
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  category TEXT NOT NULL CHECK (category IN ('bullet','blitz','rapid','classical')),
  rating INTEGER NOT NULL DEFAULT 1200 CHECK (rating >= 0),
  games_played INTEGER NOT NULL DEFAULT 0 CHECK (games_played >= 0),
  wins INTEGER NOT NULL DEFAULT 0 CHECK (wins >= 0),
  draws INTEGER NOT NULL DEFAULT 0 CHECK (draws >= 0),
  losses INTEGER NOT NULL DEFAULT 0 CHECK (losses >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY(user_id, category),
  CHECK (wins + draws + losses = games_played)
);
CREATE INDEX IF NOT EXISTS player_ratings_leaderboard_idx
  ON player_ratings(category, rating DESC, games_played DESC);

CREATE TABLE IF NOT EXISTS rated_games (
  game_id UUID PRIMARY KEY REFERENCES chess_games(id) ON DELETE RESTRICT,
  category TEXT NOT NULL CHECK (category IN ('bullet','blitz','rapid','classical')),
  processed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS rating_history (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  game_id UUID NOT NULL REFERENCES rated_games(game_id) ON DELETE RESTRICT,
  opponent_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  category TEXT NOT NULL CHECK (category IN ('bullet','blitz','rapid','classical')),
  rating_before INTEGER NOT NULL,
  rating_after INTEGER NOT NULL,
  rating_delta INTEGER NOT NULL,
  result TEXT NOT NULL CHECK (result IN ('win','draw','loss')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(user_id, game_id)
);
CREATE INDEX IF NOT EXISTS rating_history_user_idx
  ON rating_history(user_id, created_at DESC);

CREATE OR REPLACE FUNCTION prevent_rating_audit_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'rating audit records are immutable';
END;
$$;
DROP TRIGGER IF EXISTS rated_games_immutable ON rated_games;
CREATE TRIGGER rated_games_immutable
BEFORE UPDATE OR DELETE ON rated_games
FOR EACH ROW EXECUTE FUNCTION prevent_rating_audit_mutation();
DROP TRIGGER IF EXISTS rating_history_immutable ON rating_history;
CREATE TRIGGER rating_history_immutable
BEFORE UPDATE OR DELETE ON rating_history
FOR EACH ROW EXECUTE FUNCTION prevent_rating_audit_mutation();
