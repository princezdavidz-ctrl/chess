# M-Pesa Daraja sandbox integration

Chess Underground has an isolated Daraja STK Push sandbox adapter. It is for payment-flow testing only.

## Configure

Create a Daraja **Sandbox App** and enable the Lipa Na M-Pesa Online/STK Push product. Configure these backend environment variables (never commit credentials):

```env
DARAJA_ENV=sandbox
DARAJA_ENABLED=true
DARAJA_CONSUMER_KEY=<sandbox-consumer-key>
DARAJA_CONSUMER_SECRET=<sandbox-consumer-secret>
DARAJA_SHORTCODE=<sandbox-business-shortcode>
DARAJA_PASSKEY=<sandbox-stk-passkey>
DARAJA_CALLBACK_URL=https://<public-api-host>/payments/mpesa/callback
```

The callback must be publicly reachable over HTTPS. Use the Daraja sandbox-provided test shortcode and passkey, not live credentials. The service uses the sandbox host `https://sandbox.safaricom.co.ke`.

## Routes

- `POST /payments/mpesa/stk` (authenticated): body `{ "phoneNumber": "0712345678", "amountKes": 10 }`. Starts an STK Push test and returns a payment ID.
- `GET /payments/:paymentId` (authenticated): returns the caller's own payment status.
- `POST /payments/mpesa/callback` (public Safaricom callback): records the result against the exact CheckoutRequestID.

Apply migration `0011_mpesa_sandbox_payment_intents.sql` after migrations `0001–0010`.

## Safety boundaries

- Only `DARAJA_ENV=sandbox` is accepted. There is no live Daraja host or production payment mode in this adapter.
- A successful callback is labelled `sandbox_success`; it does **not** credit `player_wallets`, create stake funds, or enable withdrawals.
- The existing wallet remains simulated-only. Do not treat sandbox callbacks or receipts as proof of real payment.
- Never use a shared/default account password such as `11112` in production. Test accounts must have unique temporary credentials, and secrets belong in the hosting provider's secret manager.
- Before any live payment or stake functionality, complete legal/regulatory review, payment-provider approval, KYC/age assurance, AML/fraud controls, reconciliation, dispute handling, and approved custody/settlement arrangements.
