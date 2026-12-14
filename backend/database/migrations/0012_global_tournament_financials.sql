-- Global tournament schedule, entry pricing and simulated financial allocation.
-- This ledger is development accounting only; it is not a cash custody or payout system.
ALTER TABLE chess_tournaments
  ADD COLUMN IF NOT EXISTS ends_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS timezone TEXT NOT NULL DEFAULT 'Africa/Nairobi',
  ADD COLUMN IF NOT EXISTS visibility TEXT NOT NULL DEFAULT 'global',
  ADD COLUMN IF NOT EXISTS entry_mode TEXT NOT NULL DEFAULT 'free',
  ADD COLUMN IF NOT EXISTS prize_pool_minor BIGINT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS platform_fee_bps INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS platform_account_code TEXT NOT NULL DEFAULT 'platform-main',
  ADD COLUMN IF NOT EXISTS prize_status TEXT NOT NULL DEFAULT 'not_configured',
  ADD COLUMN IF NOT EXISTS winner_user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT;

UPDATE chess_tournaments SET entry_mode=CASE WHEN entry_fee_minor>0 THEN 'paid' ELSE 'free' END;

ALTER TABLE chess_tournaments
  DROP CONSTRAINT IF EXISTS chess_tournaments_visibility_check,
  ADD CONSTRAINT chess_tournaments_visibility_check CHECK (visibility IN ('global','private')),
  DROP CONSTRAINT IF EXISTS chess_tournaments_entry_mode_check,
  ADD CONSTRAINT chess_tournaments_entry_mode_check CHECK (entry_mode IN ('free','paid')),
  DROP CONSTRAINT IF EXISTS chess_tournaments_platform_fee_bps_check,
  ADD CONSTRAINT chess_tournaments_platform_fee_bps_check CHECK (platform_fee_bps BETWEEN 0 AND 2000),
  DROP CONSTRAINT IF EXISTS chess_tournaments_prize_status_check,
  ADD CONSTRAINT chess_tournaments_prize_status_check CHECK (prize_status IN ('not_configured','committed_simulated','winner_selected','payout_pending_approval','cancelled')),
  DROP CONSTRAINT IF EXISTS chess_tournaments_prize_pool_minor_check,
  ADD CONSTRAINT chess_tournaments_prize_pool_minor_check CHECK (prize_pool_minor >= 0),
  DROP CONSTRAINT IF EXISTS chess_tournaments_paid_entry_check,
  ADD CONSTRAINT chess_tournaments_paid_entry_check CHECK (
    (entry_mode='free' AND entry_fee_minor=0) OR
    (entry_mode='paid' AND entry_fee_minor>0)
  ),
  DROP CONSTRAINT IF EXISTS chess_tournaments_end_after_start_check,
  ADD CONSTRAINT chess_tournaments_end_after_start_check CHECK (ends_at IS NULL OR ends_at > starts_at);

ALTER TABLE wallet_ledger_entries DROP CONSTRAINT IF EXISTS wallet_ledger_entries_entry_type_check;
ALTER TABLE wallet_ledger_entries ADD CONSTRAINT wallet_ledger_entries_entry_type_check CHECK (entry_type IN (
  'development_credit','stake_reserve','stake_release','winner_award','draw_refund',
  'administrative_adjustment','tournament_entry','tournament_refund','tournament_prize'
));

CREATE TABLE IF NOT EXISTS tournament_financial_ledger (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tournament_id UUID NOT NULL REFERENCES chess_tournaments(id) ON DELETE RESTRICT,
  user_id UUID REFERENCES app_users(id) ON DELETE RESTRICT,
  event_type TEXT NOT NULL CHECK (event_type IN ('free_registration','entry_payment','platform_fee_allocation','platform_fee_reversal','prize_commitment','prize_winner_selected','entry_refund')),
  currency_code CHAR(3) NOT NULL,
  gross_amount_minor BIGINT NOT NULL DEFAULT 0 CHECK (gross_amount_minor >= 0),
  platform_fee_minor BIGINT NOT NULL DEFAULT 0 CHECK (platform_fee_minor >= 0),
  net_amount_minor BIGINT NOT NULL DEFAULT 0 CHECK (net_amount_minor >= 0),
  fee_bps INTEGER NOT NULL DEFAULT 0 CHECK (fee_bps BETWEEN 0 AND 2000),
  platform_account_code TEXT NOT NULL DEFAULT 'platform-main',
  idempotency_key TEXT NOT NULL UNIQUE,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tournament_financial_tournament_idx
  ON tournament_financial_ledger(tournament_id,created_at DESC);
CREATE INDEX IF NOT EXISTS tournament_financial_platform_account_idx
  ON tournament_financial_ledger(platform_account_code,currency_code,created_at DESC);

CREATE OR REPLACE FUNCTION prevent_tournament_financial_ledger_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'tournament_financial_ledger records are immutable';
END;
$$;
DROP TRIGGER IF EXISTS tournament_financial_ledger_immutable ON tournament_financial_ledger;
CREATE TRIGGER tournament_financial_ledger_immutable
BEFORE UPDATE OR DELETE ON tournament_financial_ledger
FOR EACH ROW EXECUTE FUNCTION prevent_tournament_financial_ledger_mutation();

-- Record configured prize commitments for administrator visibility; this does not deposit or escrow funds.
INSERT INTO tournament_financial_ledger(
  tournament_id,event_type,currency_code,gross_amount_minor,net_amount_minor,platform_account_code,idempotency_key,metadata
)
SELECT id,'prize_commitment',currency_code,prize_pool_minor,prize_pool_minor,platform_account_code,
       'prize-commitment:'||id::text,'{"mode":"simulated_commitment_only","cash_funded":false}'::jsonb
FROM chess_tournaments
WHERE prize_pool_minor>0
ON CONFLICT (idempotency_key) DO NOTHING;
