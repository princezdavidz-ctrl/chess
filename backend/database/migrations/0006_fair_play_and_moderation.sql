-- Fair-play reporting, disputes, review signals and admin actions.
ALTER TABLE app_users
  ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS game_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  reporter_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  reported_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  category TEXT NOT NULL CHECK (category IN (
    'suspected_engine_use','collusion','abusive_behavior','stalling','other'
  )),
  details TEXT NOT NULL CHECK (length(details) BETWEEN 10 AND 2000),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','reviewing','resolved','dismissed')),
  reviewed_by UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  review_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  reviewed_at TIMESTAMPTZ,
  UNIQUE(game_id, reporter_user_id),
  CHECK (reporter_user_id <> reported_user_id)
);
CREATE INDEX IF NOT EXISTS game_reports_queue_idx ON game_reports(status, created_at DESC);

CREATE TABLE IF NOT EXISTS match_disputes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  opened_by UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  category TEXT NOT NULL CHECK (category IN ('result_error','clock_issue','disconnect','conduct','other')),
  details TEXT NOT NULL CHECK (length(details) BETWEEN 10 AND 2000),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','reviewing','upheld','rejected','closed')),
  resolution_note TEXT,
  reviewed_by UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  reviewed_at TIMESTAMPTZ,
  UNIQUE(game_id, opened_by)
);
CREATE INDEX IF NOT EXISTS match_disputes_queue_idx ON match_disputes(status, created_at DESC);

CREATE TABLE IF NOT EXISTS fair_play_signals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  game_id UUID NOT NULL REFERENCES chess_games(id) ON DELETE RESTRICT,
  player_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  signal_code TEXT NOT NULL,
  confidence TEXT NOT NULL CHECK (confidence IN ('low','medium','high')),
  evidence JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'unreviewed' CHECK (status IN ('unreviewed','reviewing','cleared','actioned')),
  reviewed_by UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  review_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(game_id, player_user_id, signal_code)
);
CREATE INDEX IF NOT EXISTS fair_play_signals_queue_idx ON fair_play_signals(status, created_at DESC);

CREATE TABLE IF NOT EXISTS player_sanctions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  player_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  sanction_type TEXT NOT NULL CHECK (sanction_type IN ('warning','play_suspension','permanent_play_suspension')),
  reason TEXT NOT NULL CHECK (length(reason) BETWEEN 10 AND 1000),
  starts_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ,
  issued_by UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  revoked_at TIMESTAMPTZ,
  revoked_by UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (expires_at IS NULL OR expires_at > starts_at)
);
CREATE INDEX IF NOT EXISTS player_sanctions_active_idx
  ON player_sanctions(player_user_id, starts_at, expires_at)
  WHERE revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS moderation_action_log (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  admin_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  target_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  game_id UUID REFERENCES chess_games(id) ON DELETE RESTRICT,
  action_type TEXT NOT NULL,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS moderation_action_log_created_idx ON moderation_action_log(created_at DESC);

CREATE OR REPLACE FUNCTION prevent_moderation_audit_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'moderation audit records are immutable';
END;
$$;
DROP TRIGGER IF EXISTS moderation_action_log_immutable ON moderation_action_log;
CREATE TRIGGER moderation_action_log_immutable
BEFORE UPDATE OR DELETE ON moderation_action_log
FOR EACH ROW EXECUTE FUNCTION prevent_moderation_audit_mutation();
