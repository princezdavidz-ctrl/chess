-- Chess Underground: challenge marketplace and simulated-credit wallet foundation.
-- All amounts are integer minor units. This schema is for non-redeemable development credits only.
-- It does not authorize deposits, withdrawals, custody or real-money play.

CREATE TABLE IF NOT EXISTS player_wallets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  currency_code CHAR(3) NOT NULL,
  available_minor BIGINT NOT NULL DEFAULT 0 CHECK (available_minor >= 0),
  reserved_minor BIGINT NOT NULL DEFAULT 0 CHECK (reserved_minor >= 0),
  wallet_mode TEXT NOT NULL DEFAULT 'simulated'
    CHECK (wallet_mode = 'simulated'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, currency_code)
);

CREATE TABLE IF NOT EXISTS wallet_ledger_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_id UUID NOT NULL REFERENCES player_wallets(id) ON DELETE RESTRICT,
  entry_type TEXT NOT NULL CHECK (entry_type IN (
    'development_credit', 'stake_reserve', 'stake_release',
    'winner_award', 'draw_refund', 'administrative_adjustment'
  )),
  amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
  available_delta_minor BIGINT NOT NULL,
  reserved_delta_minor BIGINT NOT NULL,
  reference_type TEXT NOT NULL,
  reference_id UUID NOT NULL,
  idempotency_key TEXT NOT NULL UNIQUE,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS wallet_ledger_wallet_idx
  ON wallet_ledger_entries(wallet_id, created_at DESC);

CREATE OR REPLACE FUNCTION prevent_wallet_ledger_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'wallet_ledger_entries are immutable';
END;
$$;
DROP TRIGGER IF EXISTS wallet_ledger_entry_immutable ON wallet_ledger_entries;
CREATE TRIGGER wallet_ledger_entry_immutable
BEFORE UPDATE OR DELETE ON wallet_ledger_entries
FOR EACH ROW EXECUTE FUNCTION prevent_wallet_ledger_mutation();

CREATE TABLE IF NOT EXISTS chess_challenges (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  creator_user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  opponent_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  accepted_game_id UUID UNIQUE REFERENCES chess_games(id) ON DELETE RESTRICT,
  stake_minor BIGINT NOT NULL CHECK (stake_minor > 0),
  currency_code CHAR(3) NOT NULL,
  initial_time_ms BIGINT NOT NULL CHECK (initial_time_ms > 0),
  increment_ms BIGINT NOT NULL DEFAULT 0 CHECK (increment_ms >= 0),
  status TEXT NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'matched', 'cancelled', 'expired')),
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (opponent_user_id IS NULL OR opponent_user_id <> creator_user_id),
  CHECK ((status = 'matched' AND opponent_user_id IS NOT NULL AND accepted_game_id IS NOT NULL)
      OR status <> 'matched')
);
CREATE INDEX IF NOT EXISTS chess_challenges_open_search_idx
  ON chess_challenges(currency_code, stake_minor, initial_time_ms, created_at)
  WHERE status = 'open';
CREATE INDEX IF NOT EXISTS chess_challenges_creator_idx
  ON chess_challenges(creator_user_id, created_at DESC);

-- One reservation per player per challenge. Reservation rows are the escrow
-- accounting record; they never represent cash or redeemable value.
CREATE TABLE IF NOT EXISTS challenge_stake_reservations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  challenge_id UUID NOT NULL REFERENCES chess_challenges(id) ON DELETE RESTRICT,
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  wallet_id UUID NOT NULL REFERENCES player_wallets(id) ON DELETE RESTRICT,
  amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
  status TEXT NOT NULL DEFAULT 'reserved'
    CHECK (status IN ('reserved', 'released', 'awarded', 'refunded')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  settled_at TIMESTAMPTZ,
  UNIQUE (challenge_id, user_id)
);
CREATE INDEX IF NOT EXISTS challenge_reservations_status_idx
  ON challenge_stake_reservations(challenge_id, status);
