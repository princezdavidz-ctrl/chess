import { Pool } from "pg";

export class MpesaError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "MpesaError"; }
}

type DarajaToken = { accessToken: string; expiresAt: number };
type DarajaStkResponse = {
  MerchantRequestID?: string; CheckoutRequestID?: string;
  ResponseCode?: string; ResponseDescription?: string; CustomerMessage?: string;
};

export class MpesaDarajaService {
  private token: DarajaToken | null = null;
  private readonly baseUrl = "https://sandbox.safaricom.co.ke";

  constructor(private readonly pool: Pool) {}

  isConfigured(): boolean {
    return process.env.DARAJA_ENABLED === "true" &&
      Boolean(process.env.DARAJA_CONSUMER_KEY && process.env.DARAJA_CONSUMER_SECRET &&
        process.env.DARAJA_SHORTCODE && process.env.DARAJA_PASSKEY && process.env.DARAJA_CALLBACK_URL);
  }

  private required(name: string): string {
    const value = process.env[name]?.trim();
    if (!value) throw new MpesaError("MPESA_NOT_CONFIGURED", name + " is not configured.");
    return value;
  }

  private async accessToken(): Promise<string> {
    if (this.token && this.token.expiresAt > Date.now() + 30_000) return this.token.accessToken;
    const key = this.required("DARAJA_CONSUMER_KEY");
    const secret = this.required("DARAJA_CONSUMER_SECRET");
    const basic = Buffer.from(key + ":" + secret).toString("base64");
    const response = await fetch(this.baseUrl + "/oauth/v1/generate?grant_type=client_credentials", {
      headers: { Authorization: "Basic " + basic }, signal: AbortSignal.timeout(12_000),
    });
    const data = await response.json() as { access_token?: string; expires_in?: string };
    if (!response.ok || !data.access_token) throw new MpesaError("MPESA_AUTH_FAILED", "Daraja sandbox authentication failed.");
    this.token = { accessToken: data.access_token, expiresAt: Date.now() + Number(data.expires_in ?? 3599) * 1000 };
    return this.token.accessToken;
  }

  private kenyaTimestamp(): string {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone: "Africa/Nairobi", year: "numeric", month: "2-digit", day: "2-digit",
      hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
    }).formatToParts(new Date());
    const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
    return values.year + values.month + values.day + values.hour + values.minute + values.second;
  }

  private normalizePhone(input: unknown): string {
    let phone = String(input ?? "").replace(/[\\s+()-]/g, "");
    if (phone.startsWith("0")) phone = "254" + phone.slice(1);
    if (!/^254[17]\\d{8}$/.test(phone)) throw new MpesaError("INVALID_PHONE", "Enter a Kenyan M-Pesa number such as 0712345678 or 254712345678.");
    return phone;
  }

  async initiateStkPush(userId: string, input: { phoneNumber: unknown; amountKes: unknown; accountReference?: unknown; description?: unknown }) {
    if (process.env.DARAJA_ENV !== "sandbox" || !this.isConfigured()) {
      throw new MpesaError("MPESA_DISABLED", "M-Pesa sandbox is disabled or not fully configured.");
    }
    const amount = Number(input.amountKes);
    if (!Number.isSafeInteger(amount) || amount < 1 || amount > 150_000) {
      throw new MpesaError("INVALID_AMOUNT", "Sandbox STK amount must be a whole KES amount between 1 and 150000.");
    }
    const phone = this.normalizePhone(input.phoneNumber);
    const shortcode = this.required("DARAJA_SHORTCODE");
    const timestamp = this.kenyaTimestamp();
    const password = Buffer.from(shortcode + this.required("DARAJA_PASSKEY") + timestamp).toString("base64");
    const accountReference = String(input.accountReference ?? "CHESS-TEST").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 12) || "CHESS-TEST";
    const description = String(input.description ?? "Chess Underground sandbox test").replace(/[^A-Za-z0-9 ._-]/g, "").slice(0, 13) || "Chess test";
    const client = await this.pool.connect();
    let paymentId = "";
    try {
      const inserted = await client.query<{ id: string }>(
        `INSERT INTO mpesa_payment_intents(user_id,phone_number,amount_kes,currency_code,status,account_reference)
         VALUES($1,$2,$3,'KES','initiating',$4) RETURNING id`,
        [userId, phone, amount, accountReference]);
      paymentId = inserted.rows[0].id;
    } finally { client.release(); }

    try {
      const token = await this.accessToken();
      const response = await fetch(this.baseUrl + "/mpesa/stkpush/v1/processrequest", {
        method: "POST",
        headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
        signal: AbortSignal.timeout(20_000),
        body: JSON.stringify({
          BusinessShortCode: shortcode, Password: password, Timestamp: timestamp,
          TransactionType: "CustomerPayBillOnline", Amount: amount, PartyA: phone,
          PartyB: shortcode, PhoneNumber: phone, CallBackURL: this.required("DARAJA_CALLBACK_URL"),
          AccountReference: accountReference, TransactionDesc: description,
        }),
      });
      const data = await response.json() as DarajaStkResponse;
      if (!response.ok || data.ResponseCode !== "0" || !data.CheckoutRequestID) {
        await this.pool.query(
          "UPDATE mpesa_payment_intents SET status='failed',failure_reason=$2,updated_at=now() WHERE id=$1",
          [paymentId, String(data.ResponseDescription ?? "Daraja rejected the STK request").slice(0, 250)]);
        throw new MpesaError("MPESA_STK_REJECTED", String(data.ResponseDescription ?? "Daraja rejected the STK request."));
      }
      await this.pool.query(
        `UPDATE mpesa_payment_intents SET status='pending',merchant_request_id=$2,checkout_request_id=$3,
          response_description=$4,updated_at=now() WHERE id=$1`,
        [paymentId, data.MerchantRequestID ?? null, data.CheckoutRequestID, data.CustomerMessage ?? data.ResponseDescription ?? null]);
      return { paymentId, status: "pending", message: data.CustomerMessage ?? "Check your phone and enter your M-Pesa PIN in the Daraja sandbox prompt." };
    } catch (error) {
      if (error instanceof MpesaError) throw error;
      await this.pool.query("UPDATE mpesa_payment_intents SET status='failed',failure_reason='Daraja request could not be completed',updated_at=now() WHERE id=$1", [paymentId]);
      throw new MpesaError("MPESA_REQUEST_FAILED", "Could not contact the Daraja sandbox. Please try again.");
    }
  }

  async handleCallback(payload: unknown): Promise<void> {
    const root = payload && typeof payload === "object" ? payload as Record<string, unknown> : {};
    const body = root.Body && typeof root.Body === "object" ? root.Body as Record<string, unknown> : {};
    const callback = body.stkCallback && typeof body.stkCallback === "object"
      ? body.stkCallback as Record<string, unknown> : null;
    if (!callback || typeof callback.CheckoutRequestID !== "string") {
      throw new MpesaError("INVALID_CALLBACK", "Daraja callback payload is missing its checkout request identifier.");
    }
    const resultCode = Number(callback.ResultCode);
    const items = Array.isArray(callback.CallbackMetadata && (callback.CallbackMetadata as Record<string, unknown>).Item)
      ? (callback.CallbackMetadata as { Item: Array<{ Name?: string; Value?: unknown }> }).Item : [];
    const metadata = Object.fromEntries(items.map((item) => [String(item.Name ?? ""), item.Value]));
    await this.pool.query(
      `UPDATE mpesa_payment_intents SET
        status=CASE
          WHEN $2=0 AND amount_kes=$4 AND phone_number=$5 THEN 'sandbox_success'
          ELSE 'failed' END,
        result_code=$2, result_description=$3, mpesa_receipt_number=$6,
        callback_payload=$7::jsonb, updated_at=now()
       WHERE checkout_request_id=$1 AND status IN ('pending','initiating')`,
      [callback.CheckoutRequestID, Number.isFinite(resultCode) ? resultCode : -1,
        String(callback.ResultDesc ?? "No result description").slice(0, 250),
        Number(metadata.Amount ?? -1), String(metadata.PhoneNumber ?? ""),
        metadata.MpesaReceiptNumber ? String(metadata.MpesaReceiptNumber).slice(0, 40) : null,
        JSON.stringify(payload)]);
  }

  async getPayment(userId: string, paymentId: string) {
    const result = await this.pool.query(
      `SELECT id,amount_kes,currency_code,status,mpesa_receipt_number,result_description,created_at,updated_at
       FROM mpesa_payment_intents WHERE id=$1 AND user_id=$2`, [paymentId, userId]);
    if (!result.rows[0]) throw new MpesaError("PAYMENT_NOT_FOUND", "Payment request was not found.");
    const row = result.rows[0];
    return { id: row.id, amountKes: Number(row.amount_kes), currencyCode: row.currency_code.trim(),
      status: row.status, receiptNumber: row.mpesa_receipt_number, message: row.result_description,
      createdAt: row.created_at, updatedAt: row.updated_at,
      walletCredited: false };
  }
}
