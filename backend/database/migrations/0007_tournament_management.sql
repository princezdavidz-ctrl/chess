-- Tournament management for Chess Underground organizer CRM.
CREATE TABLE IF NOT EXISTS chess_tournaments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL CHECK (length(name) BETWEEN 3 AND 100),
  description TEXT NOT NULL DEFAULT '' CHECK (length(description) <= 2000),
  format TEXT NOT NULL CHECK (format IN ('swiss','knockout')),
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft','registration_open','registration_closed','in_progress','completed','cancelled')),
  starts_at TIMESTAMPTZ NOT NULL,
  registration_closes_at TIMESTAMPTZ NOT NULL,
  max_players INTEGER NOT NULL CHECK (max_players BETWEEN 2 AND 512),
  initial_time_ms BIGINT NOT NULL CHECK (initial_time_ms > 0),
  increment_ms BIGINT NOT NULL DEFAULT 0 CHECK (increment_ms >= 0),
  currency_code CHAR(3) NOT NULL DEFAULT 'KES',
  entry_fee_minor BIGINT NOT NULL DEFAULT 0 CHECK (entry_fee_minor >= 0),
  created_by UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (registration_closes_at <= starts_at)
);
CREATE INDEX IF NOT EXISTS chess_tournaments_public_idx
  ON chess_tournaments(status, starts_at);

CREATE TABLE IF NOT EXISTS chess_tournament_players (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id UUID NOT NULL REFERENCES chess_tournaments(id) ON DELETE RESTRICT,
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'registered'
    CHECK (status IN ('registered','checked_in','withdrawn','eliminated')),
  seed INTEGER,
  registered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(tournament_id,user_id)
);
CREATE INDEX IF NOT EXISTS chess_tournament_players_roster_idx
  ON chess_tournament_players(tournament_id,status,registered_at);

CREATE TABLE IF NOT EXISTS tournament_admin_audit (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tournament_id UUID NOT NULL REFERENCES chess_tournaments(id) ON DELETE RESTRICT,
  admin_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  action TEXT NOT NULL,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tournament_admin_audit_tournament_idx
  ON tournament_admin_audit(tournament_id,created_at DESC);

CREATE OR REPLACE FUNCTION prevent_tournament_audit_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'tournament_admin_audit records are immutable';
END;
$$;
DROP TRIGGER IF EXISTS tournament_admin_audit_immutable ON tournament_admin_audit;
CREATE TRIGGER tournament_admin_audit_immutable
BEFORE UPDATE OR DELETE ON tournament_admin_audit
FOR EACH ROW EXECUTE FUNCTION prevent_tournament_audit_mutation();
