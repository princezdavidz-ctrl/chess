import { Pool } from "pg";

export class TournamentError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "TournamentError"; }
}
const formats = ["swiss","knockout"];
const statuses = ["draft","registration_open","registration_closed","in_progress","completed","cancelled"];
const textValue = (value: unknown, min: number, max: number, label: string) => {
  if (typeof value !== "string" || value.trim().length < min || value.trim().length > max) {
    throw new TournamentError("INVALID_INPUT", `${label} must be ${min}–${max} characters.`);
  }
  return value.trim();
};
const integer = (value: unknown, min: number, max: number, label: string) => {
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n < min || n > max) throw new TournamentError("INVALID_INPUT", `${label} must be between ${min} and ${max}.`);
  return n;
};

export class TournamentService {
  constructor(private readonly pool: Pool) {}

  async create(adminId: string, input: Record<string, unknown>) {
    const name = textValue(input.name,3,100,"Tournament name");
    const description = typeof input.description === "string" ? input.description.trim() : "";
    if (description.length > 2000) throw new TournamentError("INVALID_INPUT","Description must be 2,000 characters or fewer.");
    const format = String(input.format ?? "");
    if (!formats.includes(format)) throw new TournamentError("INVALID_FORMAT","Choose Swiss or knockout format.");
    const startsAt = new Date(String(input.startsAt ?? ""));
    const closesAt = new Date(String(input.registrationClosesAt ?? ""));
    if (!Number.isFinite(startsAt.getTime()) || !Number.isFinite(closesAt.getTime()) || closesAt >= startsAt) {
      throw new TournamentError("INVALID_DATES","Registration must close before the tournament starts.");
    }
    if (startsAt.getTime() <= Date.now()) throw new TournamentError("INVALID_DATES","Tournament start time must be in the future.");
    const maxPlayers = integer(input.maxPlayers,2,512,"Maximum players");
    const initialTimeMs = integer(input.initialTimeMs,60_000,7_200_000,"Initial clock milliseconds");
    const incrementMs = integer(input.incrementMs ?? 0,0,60_000,"Increment milliseconds");
    const currencyCode = String(input.currencyCode ?? "KES").toUpperCase();
    if (!/^[A-Z]{3}$/.test(currencyCode)) throw new TournamentError("INVALID_CURRENCY","Currency must be a three-letter code.");
    const timezone = textValue(String(input.timezone ?? "Africa/Nairobi"),1,80,"Timezone");
    try { new Intl.DateTimeFormat("en-US",{timeZone:timezone}); } catch { throw new TournamentError("INVALID_TIMEZONE","Use a valid IANA timezone."); }
    const endsAt = input.endsAt ? new Date(String(input.endsAt)) : new Date(startsAt.getTime()+24*60*60*1000);
    if (!Number.isFinite(endsAt.getTime()) || endsAt <= startsAt) throw new TournamentError("INVALID_DATES","Tournament end must be after its start.");
    const entryMode = String(input.entryMode ?? "free");
    if (!["free","paid"].includes(entryMode)) throw new TournamentError("INVALID_ENTRY_MODE","Choose free or paid entry.");
    const entryFeeMinor = entryMode === "paid" ? integer(input.entryFeeMinor,1,100_000_000,"Simulated entry fee") : 0;
    const prizePoolMinor = integer(input.prizePoolMinor ?? 0,0,1_000_000_000,"Configured prize amount");
    const platformFeeBps = integer(input.platformFeeBps ?? 0,0,2000,"Platform transaction fee percentage in basis points");
    const platformAccountCode = textValue(String(input.platformAccountCode ?? "platform-main"),3,64,"Platform account code");
    const visibility = String(input.visibility ?? "global");
    if (!["global","private"].includes(visibility)) throw new TournamentError("INVALID_VISIBILITY","Choose global or private visibility.");
    const prizeStatus = prizePoolMinor > 0 ? "committed_simulated" : "not_configured";
    const result = await this.pool.query(
      `INSERT INTO chess_tournaments(name,description,format,starts_at,registration_closes_at,ends_at,timezone,
        visibility,entry_mode,max_players,initial_time_ms,increment_ms,currency_code,entry_fee_minor,
        prize_pool_minor,platform_fee_bps,platform_account_code,prize_status,created_by)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19)
       RETURNING *`,
      [name,description,format,startsAt.toISOString(),closesAt.toISOString(),endsAt.toISOString(),timezone,
        visibility,entryMode,maxPlayers,initialTimeMs,incrementMs,currencyCode,entryFeeMinor,
        prizePoolMinor,platformFeeBps,platformAccountCode,prizeStatus,adminId],
    );
    const tournament = result.rows[0];
    if (prizePoolMinor > 0) {
      await this.pool.query(
        `INSERT INTO tournament_financial_ledger(tournament_id,event_type,currency_code,gross_amount_minor,
          net_amount_minor,platform_account_code,idempotency_key,metadata)
         VALUES($1,'prize_commitment',$2,$3,$3,$4,$5,'{"mode":"simulated_commitment_only","cash_funded":false}'::jsonb)
         ON CONFLICT(idempotency_key) DO NOTHING`,
        [tournament.id,currencyCode,prizePoolMinor,platformAccountCode,"prize-commitment:"+tournament.id]);
    }
    await this.audit(tournament.id,adminId,"created",{name,format,maxPlayers,entryMode,prizePoolMinor,platformFeeBps,visibility,timezone});
    return tournament;
  }

  async list(admin = false) {
    const result = await this.pool.query(
      `SELECT t.*,u.username_normalized AS organizer_username,
         (SELECT COALESCE(w.display_name,w.username_normalized) FROM app_users w WHERE w.id=t.winner_user_id) AS winner_name,
         count(p.id) FILTER (WHERE p.status IN ('registered','checked_in'))::int AS registered_players
       FROM chess_tournaments t JOIN app_users u ON u.id=t.created_by
       LEFT JOIN chess_tournament_players p ON p.tournament_id=t.id
       ${admin ? "" : "WHERE t.visibility='global' AND t.status IN ('registration_open','registration_closed','in_progress','completed')"}
       GROUP BY t.id,u.username_normalized ORDER BY t.starts_at ASC LIMIT 200`,
    );
    return result.rows;
  }

  async get(tournamentId: string, admin = false) {
    const result = await this.pool.query(
      `SELECT t.*,u.username_normalized AS organizer_username,
         (SELECT COALESCE(w.display_name,w.username_normalized) FROM app_users w WHERE w.id=t.winner_user_id) AS winner_name,
         count(p.id) FILTER (WHERE p.status IN ('registered','checked_in'))::int AS registered_players
       FROM chess_tournaments t JOIN app_users u ON u.id=t.created_by
       LEFT JOIN chess_tournament_players p ON p.tournament_id=t.id
       WHERE t.id=$1 ${admin ? "" : "AND t.visibility='global' AND t.status <> 'draft' AND t.status <> 'cancelled'"}
       GROUP BY t.id,u.username_normalized`,[tournamentId],
    );
    if (!result.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
    return result.rows[0];
  }

  async roster(tournamentId: string) {
    await this.get(tournamentId,true);
    const result = await this.pool.query(
      `SELECT p.user_id,p.status,p.seed,p.registered_at,u.username_normalized AS username,u.display_name
       FROM chess_tournament_players p JOIN app_users u ON u.id=p.user_id
       WHERE p.tournament_id=$1 ORDER BY p.registered_at ASC`,[tournamentId],
    );
    return result.rows;
  }

  async setStatus(adminId: string, tournamentId: string, statusInput: unknown) {
    const status = String(statusInput ?? "");
    if (!statuses.includes(status)) throw new TournamentError("INVALID_STATUS","Choose a valid tournament status.");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const current = await client.query("SELECT status,starts_at,registration_closes_at,max_players,format,prize_pool_minor,entry_mode,entry_fee_minor,currency_code,platform_fee_bps,platform_account_code FROM chess_tournaments WHERE id=$1 FOR UPDATE",[tournamentId]);
      if (!current.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
      const prior = current.rows[0].status as string;
      const allowed: Record<string,string[]> = {
        draft:["registration_open","cancelled"],
        registration_open:["registration_closed","cancelled"],
        registration_closed:["registration_open","in_progress","cancelled"],
        in_progress:["completed","cancelled"],
        completed:[],
        cancelled:[],
      };
      if (prior !== status && !allowed[prior]?.includes(status)) throw new TournamentError("INVALID_TRANSITION",`Cannot change tournament from ${prior} to ${status}.`);
      if (status === "registration_open" && new Date(current.rows[0].registration_closes_at).getTime() <= Date.now()) {
        throw new TournamentError("REGISTRATION_CLOSED","Registration deadline has passed.");
      }
      if (status === "in_progress") {
        const count = await client.query("SELECT count(*)::int AS total FROM chess_tournament_players WHERE tournament_id=$1 AND status IN ('registered','checked_in')",[tournamentId]);
        if (Number(count.rows[0].total) < 2) throw new TournamentError("NOT_ENOUGH_PLAYERS","At least two registered players are required.");
      }
      let winnerUserId: string | null = null;
      let prizeStatus: string | null = null;
      if(status==="cancelled"){
        const entrants=await client.query(
          "SELECT user_id FROM chess_tournament_players WHERE tournament_id=$1 AND status IN ('registered','checked_in') FOR UPDATE",
          [tournamentId]);
        if(current.rows[0].entry_mode==="paid"){
          const refund=Number(current.rows[0].entry_fee_minor);
          const fee=Math.floor(refund*Number(current.rows[0].platform_fee_bps)/10000);
          for(const entrant of entrants.rows){
            const wallet=await client.query(
              "SELECT id FROM player_wallets WHERE user_id=$1 AND currency_code=$2 FOR UPDATE",
              [entrant.user_id,current.rows[0].currency_code]);
            if(!wallet.rows[0]) throw new TournamentError("REFUND_WALLET_MISSING","A participant's simulated entry wallet could not be found.");
            await client.query("UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1",[wallet.rows[0].id,refund]);
            await client.query(
              `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,reference_type,reference_id,idempotency_key,metadata)
               VALUES($1,'tournament_refund',$2,$2,0,'tournament',$3,$4,'{"simulated":true,"reason":"tournament_cancelled"}'::jsonb)`,
              [wallet.rows[0].id,refund,tournamentId,"tournament-cancel-refund:"+tournamentId+":"+entrant.user_id]);
            await client.query(
              `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
               VALUES($1,$2,'entry_refund',$3,$4,$5,$4-$5,$6,$7,$8,'{"simulated":true,"reason":"tournament_cancelled"}'::jsonb)`,
              [tournamentId,entrant.user_id,current.rows[0].currency_code,refund,fee,Number(current.rows[0].platform_fee_bps),current.rows[0].platform_account_code,
                "tournament-cancel-refund:"+tournamentId+":"+entrant.user_id]);
            if(fee>0) await client.query(
              `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
               VALUES($1,$2,'platform_fee_reversal',$3,$4,$4,0,$5,$6,$7,'{"simulated":true,"reason":"tournament_cancelled"}'::jsonb)`,
              [tournamentId,entrant.user_id,current.rows[0].currency_code,fee,Number(current.rows[0].platform_fee_bps),current.rows[0].platform_account_code,
                "tournament-cancel-fee-reversal:"+tournamentId+":"+entrant.user_id]);
          }
        }
        await client.query("UPDATE chess_tournament_players SET status='withdrawn' WHERE tournament_id=$1 AND status IN ('registered','checked_in')",[tournamentId]);
        prizeStatus="cancelled";
      }
      if (status === "completed") {
        const unfinished = await client.query(
          `SELECT count(*)::int AS total FROM chess_tournament_pairings p
           JOIN chess_tournament_rounds r ON r.id=p.round_id
           WHERE r.tournament_id=$1 AND p.status<>'completed'`,[tournamentId]);
        if (Number(unfinished.rows[0].total)>0) throw new TournamentError("TOURNAMENT_MATCHES_PENDING","Complete all tournament matches before declaring the winner.");
        const standings = await client.query(
          `SELECT tp.user_id,tp.seed,tp.registered_at,
             COALESCE(SUM(CASE
               WHEN p.bye_user_id=tp.user_id THEN 1
               WHEN gr.outcome='draw' AND (p.white_user_id=tp.user_id OR p.black_user_id=tp.user_id) THEN 0.5
               WHEN gr.winner_user_id=tp.user_id THEN 1 ELSE 0 END),0)::numeric AS points,
             COALESCE(SUM(CASE WHEN gr.winner_user_id=tp.user_id THEN 1 ELSE 0 END),0)::int AS wins,
             COALESCE(SUM(CASE WHEN gr.outcome IS NOT NULL AND gr.winner_user_id IS NOT NULL AND
               (p.white_user_id=tp.user_id OR p.black_user_id=tp.user_id) AND gr.winner_user_id<>tp.user_id THEN 1 ELSE 0 END),0)::int AS losses
           FROM chess_tournament_players tp
           LEFT JOIN chess_tournament_rounds r ON r.tournament_id=tp.tournament_id
           LEFT JOIN chess_tournament_pairings p ON p.round_id=r.id AND
             (p.white_user_id=tp.user_id OR p.black_user_id=tp.user_id OR p.bye_user_id=tp.user_id)
           LEFT JOIN chess_game_results gr ON gr.game_id=p.game_id
           WHERE tp.tournament_id=$1 AND tp.status<>'withdrawn'
           GROUP BY tp.user_id,tp.seed,tp.registered_at
           ORDER BY
             CASE WHEN $2='swiss' THEN COALESCE(SUM(CASE
               WHEN p.bye_user_id=tp.user_id THEN 1
               WHEN gr.outcome='draw' AND (p.white_user_id=tp.user_id OR p.black_user_id=tp.user_id) THEN 0.5
               WHEN gr.winner_user_id=tp.user_id THEN 1 ELSE 0 END),0) END DESC,
             wins DESC, losses ASC, tp.seed ASC NULLS LAST,tp.registered_at ASC LIMIT 2`,
          [tournamentId,current.rows[0].format]);
        const leader=standings.rows[0];
        const runnerUp=standings.rows[1];
        if(leader && runnerUp &&
          Number(leader.points)===Number(runnerUp.points) &&
          Number(leader.wins)===Number(runnerUp.wins) &&
          Number(leader.losses)===Number(runnerUp.losses)){
          throw new TournamentError("TOURNAMENT_TIED","The leading players are tied. Resolve a playoff or tie-break before completing the tournament.");
        }
        winnerUserId=leader?.user_id ?? null;
        if (Number(current.rows[0].prize_pool_minor ?? 0)>0) {
          if (!winnerUserId) throw new TournamentError("WINNER_NOT_DETERMINED","A tournament winner must be determined before the prize can be allocated.");
          prizeStatus="payout_pending_approval";
          await client.query(
            `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,
              net_amount_minor,platform_account_code,idempotency_key,metadata)
             SELECT id,$2,'prize_winner_selected',currency_code,prize_pool_minor,prize_pool_minor,
               platform_account_code,'prize-winner:'||id::text,
               '{"mode":"simulated_only","cash_payout_enabled":false,"requires_approved_funding_and_payout"}'::jsonb
             FROM chess_tournaments WHERE id=$1 ON CONFLICT(idempotency_key) DO NOTHING`,
            [tournamentId,winnerUserId]);
        }
      }
      const updated = await client.query(
        "UPDATE chess_tournaments SET status=$2,winner_user_id=COALESCE($3,winner_user_id),prize_status=COALESCE($4,prize_status),updated_at=now() WHERE id=$1 RETURNING *",
        [tournamentId,status,winnerUserId,prizeStatus]);
      await client.query("INSERT INTO tournament_admin_audit(tournament_id,admin_user_id,action,details) VALUES($1,$2,'status_changed',$3::jsonb)",
        [tournamentId,adminId,JSON.stringify({from:prior,to:status})]);
      await client.query("COMMIT");
      return updated.rows[0];
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async financialSummary(tournamentId: string) {
    const tournament = await this.pool.query(
      `SELECT id,currency_code,entry_mode,entry_fee_minor,prize_pool_minor,platform_fee_bps,
        platform_account_code,prize_status,winner_user_id,
        (SELECT COALESCE(w.display_name,w.username_normalized) FROM app_users w WHERE w.id=chess_tournaments.winner_user_id) AS winner_name
       FROM chess_tournaments WHERE id=$1`,[tournamentId]);
    if (!tournament.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
    const totals = await this.pool.query(
      `SELECT
        (COALESCE(SUM(gross_amount_minor) FILTER (WHERE event_type='entry_payment'),0)-
         COALESCE(SUM(gross_amount_minor) FILTER (WHERE event_type='entry_refund'),0))::bigint AS gross_entries,
        (COALESCE(SUM(net_amount_minor) FILTER (WHERE event_type='entry_payment'),0)-
         COALESCE(SUM(net_amount_minor) FILTER (WHERE event_type='entry_refund'),0))::bigint AS net_entry_proceeds,
        (COALESCE(SUM(platform_fee_minor) FILTER (WHERE event_type='platform_fee_allocation'),0)-
         COALESCE(SUM(platform_fee_minor) FILTER (WHERE event_type='platform_fee_reversal'),0))::bigint AS platform_fee_allocated,
        (COUNT(*) FILTER (WHERE event_type='entry_payment')-
         COUNT(*) FILTER (WHERE event_type='entry_refund'))::int AS paid_entries,
        COUNT(*) FILTER (WHERE event_type='free_registration')::int AS free_entries
       FROM tournament_financial_ledger WHERE tournament_id=$1`,[tournamentId]);
    const t=tournament.rows[0],s=totals.rows[0];
    return {
      tournamentId, currencyCode:String(t.currency_code).trim(), entryMode:t.entry_mode,
      entryFeeMinor:Number(t.entry_fee_minor), paidEntries:Number(s.paid_entries), freeEntries:Number(s.free_entries),
      grossEntriesMinor:Number(s.gross_entries), platformFeeBps:Number(t.platform_fee_bps),
      platformFeePercent:Number(t.platform_fee_bps)/100, platformFeeAllocatedMinor:Number(s.platform_fee_allocated),
      netEntryProceedsMinor:Number(s.net_entry_proceeds), platformAccountCode:t.platform_account_code,
      prizePoolMinor:Number(t.prize_pool_minor), prizeStatus:t.prize_status, winnerUserId:t.winner_user_id, winnerName:t.winner_name,
      cashCollectionEnabled:false, cashPayoutEnabled:false,
    };
  }

  async platformAccountSummary() {
    const result=await this.pool.query(
      `SELECT platform_account_code,currency_code,
        (COALESCE(SUM(platform_fee_minor) FILTER (WHERE event_type='platform_fee_allocation'),0)-
         COALESCE(SUM(platform_fee_minor) FILTER (WHERE event_type='platform_fee_reversal'),0))::bigint AS allocated_minor,
        COUNT(DISTINCT tournament_id)::int AS tournaments
       FROM tournament_financial_ledger
       WHERE event_type IN ('platform_fee_allocation','platform_fee_reversal')
       GROUP BY platform_account_code,currency_code
       ORDER BY platform_account_code,currency_code`);
    return result.rows.map(row=>({
      platformAccountCode:row.platform_account_code,currencyCode:String(row.currency_code).trim(),
      allocatedMinor:Number(row.allocated_minor),tournaments:Number(row.tournaments),
      cashTransferred:false,
    }));
  }

  async setPlayerStatus(adminId: string, tournamentId: string, playerId: string, statusInput: unknown) {
    const status = String(statusInput ?? "");
    if(status==="withdrawn"){
      await this.withdraw(playerId,tournamentId);
      await this.audit(tournamentId,adminId,"participant_status_changed",{playerId,status});
      return {user_id:playerId,status};
    }
    if (!["registered","checked_in","withdrawn","eliminated"].includes(status)) throw new TournamentError("INVALID_PLAYER_STATUS","Choose a valid participant status.");
    const result = await this.pool.query(
      `UPDATE chess_tournament_players SET status=$3
       WHERE tournament_id=$1 AND user_id=$2 RETURNING user_id,status`,[tournamentId,playerId,status],
    );
    if (!result.rows[0]) throw new TournamentError("PLAYER_NOT_FOUND","Tournament participant was not found.");
    await this.audit(tournamentId,adminId,"participant_status_changed",{playerId,status});
    return result.rows[0];
  }

  async getPlayerRegistration(userId: string, tournamentId: string) {
    const tournament = await this.pool.query("SELECT id FROM chess_tournaments WHERE id=$1 AND visibility='global' AND status NOT IN ('draft','cancelled')",[tournamentId]);
    if (!tournament.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
    const result = await this.pool.query(
      "SELECT status,registered_at FROM chess_tournament_players WHERE tournament_id=$1 AND user_id=$2",
      [tournamentId,userId],
    );
    return {registered:!!result.rows[0],status:result.rows[0]?.status ?? null,registeredAt:result.rows[0]?.registered_at ?? null};
  }

  async register(userId: string, tournamentId: string) {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const locked = await client.query(
        `SELECT status,registration_closes_at,max_players,entry_mode,entry_fee_minor,currency_code,visibility,
          platform_fee_bps,platform_account_code FROM chess_tournaments WHERE id=$1 FOR UPDATE`,[tournamentId]);
      const tournament = locked.rows[0];
      if (!tournament) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
      if (tournament.visibility !== "global") throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
      if (tournament.status !== "registration_open" || new Date(tournament.registration_closes_at).getTime() <= Date.now()) {
        throw new TournamentError("REGISTRATION_CLOSED","This tournament is not accepting registrations.");
      }
      const count = await client.query("SELECT count(*)::int AS total FROM chess_tournament_players WHERE tournament_id=$1 AND status IN ('registered','checked_in')",[tournamentId]);
      if (Number(count.rows[0].total) >= Number(tournament.max_players)) throw new TournamentError("TOURNAMENT_FULL","This tournament is full.");
      const entryFee = Number(tournament.entry_fee_minor);
      let fee = 0;
      if (tournament.entry_mode === "paid") {
        const wallet = await client.query<{id:string;available_minor:string}>(
          "SELECT id,available_minor FROM player_wallets WHERE user_id=$1 AND currency_code=$2 FOR UPDATE",
          [userId,tournament.currency_code]);
        if (!wallet.rows[0]) throw new TournamentError("WALLET_REQUIRED","Paid tournament entry currently requires a simulated-credit wallet.");
        if (Number(wallet.rows[0].available_minor) < entryFee) throw new TournamentError("INSUFFICIENT_ENTRY_CREDITS","Insufficient simulated credits for tournament entry.");
        fee = Math.floor(entryFee * Number(tournament.platform_fee_bps) / 10000);
        await client.query(
          "UPDATE player_wallets SET available_minor=available_minor-$2,updated_at=now() WHERE id=$1",
          [wallet.rows[0].id,entryFee]);
        await client.query(
          `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'tournament_entry',$2,-$2,0,'tournament',$3,$4,$5::jsonb)`,
          [wallet.rows[0].id,entryFee,tournamentId,"tournament-entry:"+tournamentId+":"+userId,
            JSON.stringify({walletMode:"simulated",cashValue:false})]);
      }
      await client.query("INSERT INTO chess_tournament_players(tournament_id,user_id) VALUES($1,$2)",[tournamentId,userId]);
      const net = entryFee - fee;
      await client.query(
        `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,
          platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11::jsonb)`,
        [tournamentId,userId,tournament.entry_mode === "paid" ? "entry_payment" : "free_registration",
          tournament.currency_code,entryFee,fee,net,Number(tournament.platform_fee_bps),tournament.platform_account_code,
          "tournament-registration:"+tournamentId+":"+userId,
          JSON.stringify({entryMode:tournament.entry_mode,simulated:true,cashValue:false})]);
      if (fee > 0) {
        await client.query(
          `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,
            platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
           VALUES($1,$2,'platform_fee_allocation',$3,$4,$4,0,$5,$6,$7,$8::jsonb)`,
          [tournamentId,userId,tournament.currency_code,fee,Number(tournament.platform_fee_bps),tournament.platform_account_code,
            "tournament-platform-fee:"+tournamentId+":"+userId,
            JSON.stringify({source:"entry_payment",simulated:true,creditedToCashAccount:false})]);
      }
      await client.query("COMMIT");
      return {success:true,entryMode:tournament.entry_mode,entryFeeMinor:entryFee,platformFeeMinor:fee,
        currencyCode:String(tournament.currency_code).trim(),paymentMode:"simulated_credits_only"};
    } catch(error) { await client.query("ROLLBACK"); if ((error as {code?:string}).code === "23505") throw new TournamentError("ALREADY_REGISTERED","You are already registered."); throw error; }
    finally { client.release(); }
  }

  async withdraw(userId: string, tournamentId: string) {
    const client=await this.pool.connect();
    try {
      await client.query("BEGIN");
      const locked=await client.query(
        `SELECT status,entry_mode,entry_fee_minor,currency_code,platform_fee_bps,platform_account_code
         FROM chess_tournaments WHERE id=$1 FOR UPDATE`,[tournamentId]);
      const t=locked.rows[0];
      if(!t || !["registration_open","registration_closed"].includes(t.status))
        throw new TournamentError("WITHDRAWAL_UNAVAILABLE","You cannot withdraw from this tournament now.");
      const player=await client.query(
        "SELECT status FROM chess_tournament_players WHERE tournament_id=$1 AND user_id=$2 FOR UPDATE",[tournamentId,userId]);
      if(!["registered","checked_in"].includes(player.rows[0]?.status))
        throw new TournamentError("WITHDRAWAL_UNAVAILABLE","You cannot withdraw from this tournament now.");
      let refund=0,fee=0;
      if(t.entry_mode==="paid"){
        refund=Number(t.entry_fee_minor);
        fee=Math.floor(refund*Number(t.platform_fee_bps)/10000);
        const wallet=await client.query(
          "SELECT id FROM player_wallets WHERE user_id=$1 AND currency_code=$2 FOR UPDATE",[userId,t.currency_code]);
        if(!wallet.rows[0]) throw new TournamentError("REFUND_WALLET_MISSING","The simulated entry wallet could not be found.");
        await client.query("UPDATE player_wallets SET available_minor=available_minor+$2,updated_at=now() WHERE id=$1",[wallet.rows[0].id,refund]);
        await client.query(
          `INSERT INTO wallet_ledger_entries(wallet_id,entry_type,amount_minor,available_delta_minor,reserved_delta_minor,
            reference_type,reference_id,idempotency_key,metadata)
           VALUES($1,'tournament_refund',$2,$2,0,'tournament',$3,$4,'{"simulated":true,"cashValue":false}'::jsonb)`,
          [wallet.rows[0].id,refund,tournamentId,"tournament-refund:"+tournamentId+":"+userId]);
        await client.query(
          `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,
            platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
           VALUES($1,$2,'entry_refund',$3,$4,$5,$4-$5,$6,$7,$8,'{"simulated":true,"cashRefunded":false}'::jsonb)`,
          [tournamentId,userId,t.currency_code,refund,fee,Number(t.platform_fee_bps),t.platform_account_code,
            "tournament-entry-refund:"+tournamentId+":"+userId]);
        if(fee>0) await client.query(
          `INSERT INTO tournament_financial_ledger(tournament_id,user_id,event_type,currency_code,gross_amount_minor,
            platform_fee_minor,net_amount_minor,fee_bps,platform_account_code,idempotency_key,metadata)
           VALUES($1,$2,'platform_fee_reversal',$3,$4,$4,0,$5,$6,$7,'{"simulated":true}'::jsonb)`,
          [tournamentId,userId,t.currency_code,fee,Number(t.platform_fee_bps),t.platform_account_code,
            "tournament-fee-reversal:"+tournamentId+":"+userId]);
      }
      await client.query("UPDATE chess_tournament_players SET status='withdrawn' WHERE tournament_id=$1 AND user_id=$2",[tournamentId,userId]);
      await client.query("COMMIT");
      return {success:true,refundedMinor:refund,currencyCode:String(t.currency_code).trim(),refundMode:"simulated_credits_only"};
    }catch(error){await client.query("ROLLBACK");throw error;}
    finally{client.release();}
  }

  private async audit(tournamentId: string, adminId: string, action: string, details: Record<string,unknown>) {
    await this.pool.query("INSERT INTO tournament_admin_audit(tournament_id,admin_user_id,action,details) VALUES($1,$2,$3,$4::jsonb)",
      [tournamentId,adminId,action,JSON.stringify(details)]);
  }
}
