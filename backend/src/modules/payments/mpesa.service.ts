import { createHash, randomUUID } from "node:crypto";
import { Pool } from "pg";

export class MpesaError extends Error {
  constructor(public readonly code: string, message: string) {
    super(message);
    this.name = "MpesaError";
  }
}

export class MpesaService {
  constructor(private readonly pool: Pool) {}

  private get environment(): "sandbox" | "production" {
    return process.env.MPESA_ENVIRONMENT?.toLowerCase() === "production" ? "production" : "sandbox";
  }

  private get baseUrl(): string {
    return this.environment === "production"
      ? "https://api.safaricom.co.ke"
      : "https://sandbox.safaricom.co.ke";
  }

  private async accessToken(): Promise<string> {
    const consumerKey = process.env.MPESA_CONSUMER_KEY;
    const consumerSecret = process.env.MPESA_CONSUMER_SECRET;
    if (!consumerKey || !consumerSecret) {
      throw new MpesaError("MPESA_NOT_CONFIGURED", "M-Pesa credentials are not configured on the server.");
    }
    const authorization = Buffer.from(`${consumerKey}:${consumerSecret}`).toString("base64");
    const response = await fetch(`${this.baseUrl}/oauth/v1/generate?grant_type=client_credentials`, {
      headers: { Authorization: `Basic ${authorization}` },
    });
    const body = await response.json() as { access_token?: string; errorMessage?: string };
    if (!response.ok || !body.access_token) {
      throw new MpesaError("MPESA_AUTH_FAILED", body.errorMessage ?? "M-Pesa authentication failed.");
    }
    return body.access_token;
  }

  async initiateStkPush(input: { userId: string; phone: string; amountMinor: number }) {
    const passkey = process.env.MPESA_PASSKEY;
    const shortcode = process.env.MPESA_SHORTCODE;
    const callbackUrl = process.env.MPESA_CALLBACK_URL;
    if (!passkey || !shortcode || !callbackUrl) {
      throw new MpesaError("MPESA_NOT_CONFIGURED", "M-Pesa passkey, short code, or callback URL is not configured.");
    }
    if (!Number.isSafeInteger(input.amountMinor) || input.amountMinor < 100) {
      throw new MpesaError("INVALID_AMOUNT", "Enter an amount of at least KES 1.");
    }
    const phone = input.phone.replace(/[^0-9]/g, "");
    if (!/^2547\d{8}$/.test(phone)) {
      throw new MpesaError("INVALID_PHONE", "Enter a valid Kenyan Safaricom number starting with 254.");
    }

    const timestamp = new Date().toISOString().replace(/[-:TZ.]/g, "").slice(0, 14);
    const password = Buffer.from(`${shortcode}${passkey}${timestamp}`).toString("base64");
    const token = await this.accessToken();
    const amountKes = Math.round(input.amountMinor / 100);
    const response = await fetch(`${this.baseUrl}/mpesa/stkpush/v1/processrequest`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        BusinessShortCode: shortcode,
        Password: password,
        Timestamp: timestamp,
        TransactionType: "CustomerPayBillOnline",
        Amount: amountKes,
        PartyA: phone,
        PartyB: shortcode,
        PhoneNumber: phone,
        CallBackURL: callbackUrl,
        AccountReference: "ChessUnderground",
        TransactionDesc: "Simulated chess wallet top up",
      }),
    });
    const body = await response.json() as {
      MerchantRequestID?: string;
      CheckoutRequestID?: string;
      ResponseCode?: string;
      ResponseDescription?: string;
      errorMessage?: string;
    };
    if (!response.ok || !body.CheckoutRequestID) {
      throw new MpesaError("MPESA_STK_FAILED", body.errorMessage ?? body.ResponseDescription ?? "Could not start M-Pesa payment.");
    }

    await this.pool.query(
      `INSERT INTO mpesa_payment_requests
       (id,user_id,phone,amount_minor,currency_code,merchant_request_id,checkout_request_id,status)
       VALUES($1,$2,$3,$4,'KES',$5,$6,'pending')`,
      [randomUUID(), input.userId, phone, input.amountMinor, body.MerchantRequestID ?? null, body.CheckoutRequestID],
    );
    return {
      checkoutRequestId: body.CheckoutRequestID,
      merchantRequestId: body.MerchantRequestID,
      responseDescription: body.ResponseDescription,
    };
  }

  async handleCallback(payload: Record<string, unknown>): Promise<void> {
    const root = payload.Body as Record<string, unknown> | undefined;
    const stk = root?.stkCallback as Record<string, unknown> | undefined;
    if (!stk) return;

    const checkoutRequestId = String(stk.CheckoutRequestID ?? "");
    const merchantRequestId = String(stk.MerchantRequestID ?? "");
    const resultCode = Number(stk.ResultCode ?? -1);
    if (!checkoutRequestId) return;

    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const payment = await client.query<{ id: string; user_id: string; amount_minor: string; status: string }>(
        `SELECT id,user_id,amount_minor,status FROM mpesa_payment_requests
         WHERE checkout_request_id=$1 AND merchant_request_id=$2 FOR UPDATE`,
        [checkoutRequestId, merchantRequestId],
      );
      const row = payment.rows[0];
      if (!row || row.status !== "pending") {
        await client.query("COMMIT");
        return;
      }

      await client.query(
        `UPDATE mpesa_payment_requests
         SET status=$2,result_code=$3,result_description=$4,callback_payload=$5,completed_at=now()
         WHERE id=$1`,
        [row.id, resultCode === 0 ? "success" : "failed", resultCode,
         String(stk.ResultDesc ?? ""), JSON.stringify(payload)],
      );

      if (resultCode === 0) {
        const amount = Number(row.amount_minor);
        const wallet = await client.query<{ id: string }>(
          `INSERT INTO player_wallets(user_id,currency_code,wallet_mode)
           VALUES($1,'KES','simulated')
           ON CONFLICT(user_id,currency_code) DO UPDATE SET updated_at=now()
           RETURNING id`,
          [row.user_id],
        );
        await client.query(
          "UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1",
          [wallet.rows[0].id, amount],
        );
        await client.query(
          `INSERT INTO wallet_ledger_entries
           (wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'development_credit',$2,$2,0,'mpesa_deposit',$3,$4,'{"nonRedeemable":true,"source":"sandbox_mpesa"}'::jsonb)`,
          [wallet.rows[0].id, amount, row.id, `mpesa:${checkoutRequestId}:${createHash("sha256").update(row.id).digest("hex")}`],
        );
      }
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }
}
