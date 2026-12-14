import { randomUUID } from "node:crypto";
import { Pool, type PoolClient } from "pg";
import { Chess } from "chess.js";

export class MarketplaceError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "MarketplaceError"; }
}
export interface WalletView {
  currencyCode: string; availableMinor: number; reservedMinor: number; mode: "simulated";
}
export interface ChallengeView {
  id: string; creatorUserId: string; stakeMinor: number; currencyCode: string;
  initialTimeMs: number; incrementMs: number; status: string; expiresAt: string;
}
const safeAmount = (value: unknown, label: string) => {
  const amount = Number(value);
  if (!Number.isSafeInteger(amount) || amount <= 0) throw new MarketplaceError("INVALID_AMOUNT", label + " must be a positive integer in minor units.");
  return amount;
};
const currency = (value: unknown) => {
  const code = String(value ?? "").toUpperCase();
  if (!/^[A-Z]{3}$/.test(code)) throw new MarketplaceError("INVALID_CURRENCY", "Use a three-letter ISO currency code.");
  return code;
};
const viewWallet = (row: { currency_code: string; available_minor: string; reserved_minor: string }): WalletView => ({
  currencyCode: row.currency_code.trim(), availableMinor: Number(row.available_minor),
  reservedMinor: Number(row.reserved_minor), mode: "simulated",
});

export class MarketplaceService {
  constructor(private readonly pool: Pool) {}

  async ensureWallet(userId: string, currencyCode: string): Promise<WalletView> {
    const code = currency(currencyCode);
    await this.pool.query(
      "INSERT INTO player_wallets(user_id,currency_code) VALUES($1,$2) ON CONFLICT(user_id,currency_code) DO NOTHING",
      [userId, code],
    );
    return this.getWallet(userId, code);
  }

  async getWallet(userId: string, currencyCode: string): Promise<WalletView> {
    const code = currency(currencyCode);
    const result = await this.pool.query(
      "SELECT currency_code,available_minor,reserved_minor FROM player_wallets WHERE user_id=$1 AND currency_code=$2",
      [userId, code],
    );
    if (!result.rows[0]) throw new MarketplaceError("WALLET_NOT_FOUND", "No simulated wallet exists for this currency.");
    return viewWallet(result.rows[0]);
  }

  /** Development-only credit issuance. Never expose this operation in production. */
  async issueDevelopmentCredits(userId: string, currencyCode: string, amountInput: unknown): Promise<WalletView> {
    if (process.env.NODE_ENV === "production" || process.env.ALLOW_DEVELOPMENT_CREDITS !== "true") {
      throw new MarketplaceError("DEVELOPMENT_CREDITS_DISABLED", "Development credit issuance is disabled.");
    }
    const code = currency(currencyCode);
    const amount = safeAmount(amountInput, "Credit amount");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const wallet = await client.query<{ id: string }>(
        `INSERT INTO player_wallets(user_id,currency_code) VALUES($1,$2)
         ON CONFLICT(user_id,currency_code) DO UPDATE SET updated_at=now()
         RETURNING id`, [userId, code]);
      const walletId = wallet.rows[0].id;
      const key = "dev-credit:" + randomUUID();
      await client.query(
        `UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1`,
        [walletId, amount]);
      await client.query(
        `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,
          reserved_delta_minor,reference_type,reference_id,idempotency_key,metadata)
         VALUES($1,'development_credit',$2,$2,0,'development_credit',$3,$4,'{"nonRedeemable":true}'::jsonb)`,
        [walletId, amount, randomUUID(), key]);
      await client.query("COMMIT");
      return await this.getWallet(userId, code);
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async createChallenge(userId: string, input: {
    stakeMinor: unknown; currencyCode: unknown; initialTimeMs: unknown; incrementMs?: unknown; expiresInMinutes?: unknown;
  }): Promise<ChallengeView> {
    const stake = safeAmount(input.stakeMinor, "Stake");
    const code = currency(input.currencyCode);
    const initial = safeAmount(input.initialTimeMs, "Initial time");
    const increment = Number(input.incrementMs ?? 0);
    const expiry = Number(input.expiresInMinutes ?? 60);
    if (!Number.isSafeInteger(increment) || increment < 0 || increment > 3_600_000) throw new MarketplaceError("INVALID_TIME_CONTROL", "Increment must be between 0 and 3600000 milliseconds.");
    if (!Number.isSafeInteger(expiry) || expiry < 1 || expiry > 1440) throw new MarketplaceError("INVALID_EXPIRY", "Challenge expiry must be 1–1440 minutes.");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const wallet = await client.query<{ id: string; available_minor: string }>(
        "SELECT id,available_minor FROM player_wallets WHERE user_id=$1 AND currency_code=$2 FOR UPDATE",
        [userId, code]);
      if (!wallet.rows[0]) throw new MarketplaceError("WALLET_NOT_FOUND", "Create a simulated wallet and receive development credits first.");
      if (Number(wallet.rows[0].available_minor) < stake) throw new MarketplaceError("INSUFFICIENT_CREDITS", "Your available simulated credits do not cover this stake.");
      const id = randomUUID();
      const expiresAt = new Date(Date.now() + expiry * 60_000);
      await client.query(
        `INSERT INTO chess_challenges(id,creator_user_id,stake_minor,currency_code,initial_time_ms,increment_ms,expires_at)
         VALUES($1,$2,$3,$4,$5,$6,$7)`, [id,userId,stake,code,initial,increment,expiresAt]);
      await client.query("COMMIT");
      return { id, creatorUserId:userId, stakeMinor:stake, currencyCode:code, initialTimeMs:initial, incrementMs:increment, status:"open", expiresAt:expiresAt.toISOString() };
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async listChallenges(userId: string, limit = 50, currencyCode = 'KES'): Promise<ChallengeView[]> {
    const safeLimit = Math.max(1, Math.min(100, Math.floor(limit)));
    const result = await this.pool.query(
      `UPDATE chess_challenges SET status='expired',updated_at=now()
       WHERE status='open' AND expires_at<=now()`);
    void result;
    const rows = await this.pool.query(
      `SELECT id,creator_user_id,stake_minor,currency_code,initial_time_ms,increment_ms,status,expires_at
       FROM chess_challenges WHERE status='open' AND creator_user_id<>$1 AND expires_at>now() AND currency_code=$3
       ORDER BY created_at DESC LIMIT $2`, [userId,safeLimit,currency(currencyCode)]);
    return rows.rows.map((r) => ({
      id:r.id, creatorUserId:r.creator_user_id, stakeMinor:Number(r.stake_minor),
      currencyCode:r.currency_code.trim(), initialTimeMs:Number(r.initial_time_ms),
      incrementMs:Number(r.increment_ms), status:r.status, expiresAt:new Date(r.expires_at).toISOString(),
    }));
  }

  async cancelChallenge(userId: string, challengeId: string): Promise<void> {
    const result = await this.pool.query(
      "UPDATE chess_challenges SET status='cancelled',updated_at=now() WHERE id=$1 AND creator_user_id=$2 AND status='open'",
      [challengeId,userId]);
    if (result.rowCount !== 1) throw new MarketplaceError("CHALLENGE_NOT_CANCELLABLE", "Challenge was not found or is no longer open.");
  }

  async acceptChallenge(userId: string, challengeId: string): Promise<{ challengeId: string; gameId: string }> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const found = await client.query<{
        id:string; creator_user_id:string; stake_minor:string; currency_code:string;
        initial_time_ms:string; increment_ms:string; status:string; expires_at:Date;
      }>("SELECT * FROM chess_challenges WHERE id=$1 FOR UPDATE", [challengeId]);
      const challenge = found.rows[0];
      if (!challenge || challenge.status !== "open" || challenge.expires_at.getTime() <= Date.now()) {
        throw new MarketplaceError("CHALLENGE_UNAVAILABLE", "This challenge is no longer available.");
      }
      if (challenge.creator_user_id === userId) throw new MarketplaceError("CANNOT_ACCEPT_OWN", "You cannot accept your own challenge.");
      const stake = Number(challenge.stake_minor);
      const wallets = await client.query<{ id:string; user_id:string; available_minor:string }>(
        `SELECT id,user_id,available_minor FROM player_wallets
         WHERE currency_code=$1 AND user_id=ANY($2::uuid[]) ORDER BY user_id FOR UPDATE`,
        [challenge.currency_code,[challenge.creator_user_id,userId]]);
      if (wallets.rowCount !== 2) throw new MarketplaceError("WALLET_NOT_FOUND", "Both players need a simulated wallet in the challenge currency.");
      for (const wallet of wallets.rows) {
        if (Number(wallet.available_minor) < stake) throw new MarketplaceError("INSUFFICIENT_CREDITS", "A player does not have enough available simulated credits.");
      }
      const gameId = randomUUID();
      const chess = new Chess();
      const initialTime = Number(challenge.initial_time_ms);
      const increment = Number(challenge.increment_ms);
      await client.query(
        `INSERT INTO chess_games(id,status,initial_time_ms,increment_ms,white_remaining_ms,black_remaining_ms,
          active_color,clock_started_at,current_fen,version)
         VALUES($1,'active',$2,$3,$2,$2,'w',now(),$4,1)`,
        [gameId,initialTime,increment,chess.fen()]);
      await client.query(
        "INSERT INTO chess_game_players(game_id,user_id,color) VALUES($1,$2,'w'),($1,$3,'b')",
        [gameId,challenge.creator_user_id,userId]);
      await client.query(
        `INSERT INTO chess_game_events(game_id,event_type,game_version,payload)
         VALUES($1,'game_created',1,$2::jsonb)`,
        [gameId,JSON.stringify({source:"challenge",challengeId})]);
      for (const wallet of wallets.rows) {
        await client.query(
          "UPDATE player_wallets SET available_minor=available_minor-$2,reserved_minor=reserved_minor+$2,updated_at=now() WHERE id=$1",
          [wallet.id,stake]);
        await client.query(
          `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'stake_reserve',$2,-$2,$2,'challenge',$3,$4,'{"walletMode":"simulated"}'::jsonb)`,
          [wallet.id,stake,challengeId,"stake-reserve:"+challengeId+":"+wallet.user_id]);
        await client.query(
          `INSERT INTO challenge_stake_reservations(challenge_id,user_id,wallet_id,amount_minor)
           VALUES($1,$2,$3,$4)`, [challengeId,wallet.user_id,wallet.id,stake]);
      }
      await client.query(
        `UPDATE chess_challenges SET status='matched',opponent_user_id=$2,accepted_game_id=$3,updated_at=now()
         WHERE id=$1 AND status='open'`, [challengeId,userId,gameId]);
      await client.query("COMMIT");
      return { challengeId, gameId };
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async settleCompletedChallenge(challengeId: string, commissionBps = 0): Promise<{ challengeId: string; outcome: "draw" | "win"; payoutMinor: number; commissionMinor: number }> {
    if (!Number.isSafeInteger(commissionBps) || commissionBps < 0 || commissionBps > 2000) {
      throw new MarketplaceError("INVALID_COMMISSION", "Commission must be between 0 and 2000 basis points.");
    }
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const challengeResult = await client.query<{
        id:string; currency_code:string; status:string; accepted_game_id:string | null; stake_minor:string;
      }>("SELECT * FROM chess_challenges WHERE id=$1 FOR UPDATE", [challengeId]);
      const challenge = challengeResult.rows[0];
      if (!challenge || challenge.status !== "matched" || !challenge.accepted_game_id) {
        throw new MarketplaceError("CHALLENGE_NOT_SETTLEABLE", "Challenge has no completed match to settle.");
      }
      const gameResult = await client.query<{ status:string; winner_user_id:string | null; outcome:"white_win" | "black_win" | "draw" | null }>(
        `SELECT g.status,r.winner_user_id,r.outcome FROM chess_games g
         LEFT JOIN chess_game_results r ON r.game_id=g.id WHERE g.id=$1 FOR UPDATE OF g`,
        [challenge.accepted_game_id]);
      const game = gameResult.rows[0];
      if (!game || game.status !== "completed" || !game.outcome) {
        throw new MarketplaceError("GAME_NOT_COMPLETED", "The match must be completed by the authoritative chess server first.");
      }
      const reservations = await client.query<{
        user_id:string; wallet_id:string; amount_minor:string; status:string;
      }>("SELECT user_id,wallet_id,amount_minor,status FROM challenge_stake_reservations WHERE challenge_id=$1 ORDER BY user_id FOR UPDATE", [challengeId]);
      if (reservations.rowCount !== 2 || reservations.rows.some((r) => r.status !== "reserved")) {
        throw new MarketplaceError("RESERVATION_STATE_INVALID", "Both player stake reservations must still be held.");
      }
      const total = reservations.rows.reduce((sum,r) => sum + Number(r.amount_minor),0);
      const outcome = game.outcome === "draw" ? "draw" : "win";
      const commission = outcome === "draw" ? 0 : Math.floor(total * commissionBps / 10_000);
      const winner = game.winner_user_id;
      if (outcome === "win" && (!winner || !reservations.rows.some((r) => r.user_id === winner))) {
        throw new MarketplaceError("INVALID_GAME_RESULT", "The recorded winner is not a participant in this challenge.");
      }
      for (const reservation of reservations.rows) {
        await client.query(
          "UPDATE player_wallets SET reserved_minor=reserved_minor-$2,updated_at=now() WHERE id=$1 AND reserved_minor >= $2",
          [reservation.wallet_id,reservation.amount_minor]);
        await client.query(
          `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'stake_release',$2,0,-$2,'challenge',$3,$4,'{"settlement":true}'::jsonb)`,
          [reservation.wallet_id,reservation.amount_minor,challengeId,"stake-release:"+challengeId+":"+reservation.user_id]);
        if (outcome === "draw") {
          await client.query("UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1",
            [reservation.wallet_id,reservation.amount_minor]);
          await client.query(
            `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
              reference_type,reference_id,idempotency_key,metadata)
             VALUES($1,'draw_refund',$2,$2,0,'challenge',$3,$4,'{"settlement":"draw_full_refund"}'::jsonb)`,
            [reservation.wallet_id,reservation.amount_minor,challengeId,"draw-refund:"+challengeId+":"+reservation.user_id]);
        }
        await client.query(
          "UPDATE challenge_stake_reservations SET status=$3,settled_at=now() WHERE challenge_id=$1 AND user_id=$2",
          [challengeId,reservation.user_id,outcome === "draw" ? "refunded" : (reservation.user_id === winner ? "awarded" : "released")]);
      }
      const payout = outcome === "draw" ? 0 : total - commission;
      if (outcome === "win") {
        const winnerReservation = reservations.rows.find((r) => r.user_id === winner)!;
        await client.query("UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1",
          [winnerReservation.wallet_id,payout]);
        await client.query(
          `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'winner_award',$2,$2,0,'challenge',$3,$4,'{"settlement":"winner_payout"}'::jsonb)`,
          [winnerReservation.wallet_id,payout,challengeId,"winner-award:"+challengeId]);
      }
      await client.query(
        "INSERT INTO simulated_platform_fee_ledger(challenge_id,currency_code,amount_minor,commission_bps) VALUES($1,$2,$3,$4)",
        [challengeId,challenge.currency_code,commission,commissionBps]);
      await client.query("COMMIT");
      return { challengeId, outcome, payoutMinor:payout, commissionMinor:commission };
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async settleGameIfChallenge(gameId: string, commissionBps = 0): Promise<void> {
    const found = await this.pool.query<{ id:string }>(
      `SELECT c.id FROM chess_challenges c
       WHERE c.accepted_game_id=$1 AND c.status='matched'
         AND EXISTS (
           SELECT 1 FROM challenge_stake_reservations r
           WHERE r.challenge_id=c.id AND r.status='reserved'
         )
       LIMIT 1`, [gameId]);
    // A completed settlement has no reserved rows left; repeated game reads are safe.
    if (found.rows[0]) await this.settleCompletedChallenge(found.rows[0].id, commissionBps);
  }
}
