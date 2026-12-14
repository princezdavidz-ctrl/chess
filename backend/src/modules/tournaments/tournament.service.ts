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
    const entryFeeMinor = integer(input.entryFeeMinor ?? 0,0,100_000_000,"Simulated entry fee");
    const result = await this.pool.query(
      `INSERT INTO chess_tournaments(name,description,format,starts_at,registration_closes_at,max_players,
        initial_time_ms,increment_ms,currency_code,entry_fee_minor,created_by)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
       RETURNING *`,
      [name,description,format,startsAt.toISOString(),closesAt.toISOString(),maxPlayers,initialTimeMs,incrementMs,currencyCode,entryFeeMinor,adminId],
    );
    const tournament = result.rows[0];
    await this.audit(tournament.id,adminId,"created",{name,format,maxPlayers});
    return tournament;
  }

  async list(admin = false) {
    const result = await this.pool.query(
      `SELECT t.*,u.username_normalized AS organizer_username,
         count(p.id) FILTER (WHERE p.status IN ('registered','checked_in'))::int AS registered_players
       FROM chess_tournaments t JOIN app_users u ON u.id=t.created_by
       LEFT JOIN chess_tournament_players p ON p.tournament_id=t.id
       ${admin ? "" : "WHERE t.status IN ('registration_open','registration_closed','in_progress','completed')"}
       GROUP BY t.id,u.username_normalized ORDER BY t.starts_at ASC LIMIT 200`,
    );
    return result.rows;
  }

  async get(tournamentId: string, admin = false) {
    const result = await this.pool.query(
      `SELECT t.*,u.username_normalized AS organizer_username,
         count(p.id) FILTER (WHERE p.status IN ('registered','checked_in'))::int AS registered_players
       FROM chess_tournaments t JOIN app_users u ON u.id=t.created_by
       LEFT JOIN chess_tournament_players p ON p.tournament_id=t.id
       WHERE t.id=$1 ${admin ? "" : "AND t.status <> 'draft' AND t.status <> 'cancelled'"}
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
      const current = await client.query("SELECT status,starts_at,registration_closes_at,max_players FROM chess_tournaments WHERE id=$1 FOR UPDATE",[tournamentId]);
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
      const updated = await client.query("UPDATE chess_tournaments SET status=$2,updated_at=now() WHERE id=$1 RETURNING *",[tournamentId,status]);
      await client.query("INSERT INTO tournament_admin_audit(tournament_id,admin_user_id,action,details) VALUES($1,$2,'status_changed',$3::jsonb)",
        [tournamentId,adminId,JSON.stringify({from:prior,to:status})]);
      await client.query("COMMIT");
      return updated.rows[0];
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async setPlayerStatus(adminId: string, tournamentId: string, playerId: string, statusInput: unknown) {
    const status = String(statusInput ?? "");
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
    const tournament = await this.pool.query("SELECT id FROM chess_tournaments WHERE id=$1 AND status NOT IN ('draft','cancelled')",[tournamentId]);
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
      const locked = await client.query("SELECT status,registration_closes_at,max_players FROM chess_tournaments WHERE id=$1 FOR UPDATE",[tournamentId]);
      const tournament = locked.rows[0];
      if (!tournament) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
      if (tournament.status !== "registration_open" || new Date(tournament.registration_closes_at).getTime() <= Date.now()) {
        throw new TournamentError("REGISTRATION_CLOSED","This tournament is not accepting registrations.");
      }
      const count = await client.query("SELECT count(*)::int AS total FROM chess_tournament_players WHERE tournament_id=$1 AND status IN ('registered','checked_in')",[tournamentId]);
      if (Number(count.rows[0].total) >= Number(tournament.max_players)) throw new TournamentError("TOURNAMENT_FULL","This tournament is full.");
      await client.query("INSERT INTO chess_tournament_players(tournament_id,user_id) VALUES($1,$2)",[tournamentId,userId]);
      await client.query("COMMIT");
      return {success:true};
    } catch(error) { await client.query("ROLLBACK"); if ((error as {code?:string}).code === "23505") throw new TournamentError("ALREADY_REGISTERED","You are already registered."); throw error; }
    finally { client.release(); }
  }

  async withdraw(userId: string, tournamentId: string) {
    const result = await this.pool.query(
      `UPDATE chess_tournament_players p SET status='withdrawn'
       FROM chess_tournaments t WHERE p.tournament_id=t.id AND p.tournament_id=$1 AND p.user_id=$2
         AND p.status='registered' AND t.status IN ('registration_open','registration_closed')
       RETURNING p.user_id`,[tournamentId,userId],
    );
    if (!result.rows[0]) throw new TournamentError("WITHDRAWAL_UNAVAILABLE","You cannot withdraw from this tournament now.");
    return {success:true};
  }

  private async audit(tournamentId: string, adminId: string, action: string, details: Record<string,unknown>) {
    await this.pool.query("INSERT INTO tournament_admin_audit(tournament_id,admin_user_id,action,details) VALUES($1,$2,$3,$4::jsonb)",
      [tournamentId,adminId,action,JSON.stringify(details)]);
  }
}
