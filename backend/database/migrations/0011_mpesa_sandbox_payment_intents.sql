-- Daraja sandbox payment attempts only. These records do not credit wallets or authorize cash play.
CREATE TABLE IF NOT EXISTS mpesa_payment_intents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES app_users(id) ON DELETE RESTRICT,
  phone_number TEXT NOT NULL,
  amount_kes BIGINT NOT NULL CHECK (amount_kes BETWEEN 1 AND 150000),
  currency_code CHAR(3) NOT NULL DEFAULT 'KES' CHECK (currency_code = 'KES'),
  account_reference TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'initiating'
    CHECK (status IN ('initiating','pending','sandbox_success','failed')),
  merchant_request_id TEXT,
  checkout_request_id TEXT UNIQUE,
  response_description TEXT,
  result_code INTEGER,
  result_description TEXT,
  mpesa_receipt_number TEXT,
  failure_reason TEXT,
  callback_payload JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS mpesa_payment_user_idx
  ON mpesa_payment_intents(user_id, created_at DESC);
