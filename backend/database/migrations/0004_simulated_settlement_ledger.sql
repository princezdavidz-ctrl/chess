-- Platform commission accounting for simulated-credit challenge settlements.
-- This is an internal development ledger, not a cash account.

CREATE TABLE IF NOT EXISTS simulated_platform_fee_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  challenge_id UUID NOT NULL UNIQUE REFERENCES chess_challenges(id) ON DELETE RESTRICT,
  currency_code CHAR(3) NOT NULL,
  amount_minor BIGINT NOT NULL CHECK (amount_minor >= 0),
  commission_bps INTEGER NOT NULL CHECK (commission_bps BETWEEN 0 AND 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION prevent_simulated_fee_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'simulated_platform_fee_ledger is immutable';
END;
$$;
DROP TRIGGER IF EXISTS simulated_platform_fee_immutable ON simulated_platform_fee_ledger;
CREATE TRIGGER simulated_platform_fee_immutable
BEFORE UPDATE OR DELETE ON simulated_platform_fee_ledger
FOR EACH ROW EXECUTE FUNCTION prevent_simulated_fee_mutation();
