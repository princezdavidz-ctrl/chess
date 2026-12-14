import { Pool } from "pg";

const REPORT_CATEGORIES = ["suspected_engine_use","collusion","abusive_behavior","stalling","other"];
const DISPUTE_CATEGORIES = ["result_error","clock_issue","disconnect","conduct","other"];
const REPORT_STATUSES = ["reviewing","resolved","dismissed"];
const DISPUTE_STATUSES = ["reviewing","upheld","rejected","closed"];

export class ModerationError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "ModerationError"; }
}
const textField = (value: unknown, min: number, max: number, label: string) => {
  if (typeof value !== "string" || value.trim().length < min || value.trim().length > max) {
    throw new ModerationError("INVALID_INPUT", `${label} must be ${min}–${max} characters.`);
  }
  return value.trim();
};

export class FairPlayAdminService {
  constructor(private readonly pool: Pool) {}

  async isAdmin(userId: string): Promise<boolean> {
    const result = await this.pool.query("SELECT is_admin FROM app_users WHERE id=$1 AND is_active=true", [userId]);
    return result.rows[0]?.is_admin === true;
  }

  async assertCanPlay(userId: string): Promise<void> {
    const result = await this.pool.query(
      `SELECT sanction_type,reason,expires_at FROM player_sanctions
       WHERE player_user_id=$1 AND revoked_at IS NULL
         AND sanction_type IN ('play_suspension','permanent_play_suspension')
         AND starts_at <= now() AND (expires_at IS NULL OR expires_at > now())
       ORDER BY created_at DESC LIMIT 1`, [userId],
    );
    if (result.rows[0]) {
      throw new ModerationError("PLAY_RESTRICTED",
        result.rows[0].sanction_type === "permanent_play_suspension"
          ? "This account is suspended from competitive play."
          : "Competitive play is temporarily suspended for this account.");
    }
  }

  async assertChallengeCanBeAccepted(challengeId: string, acceptingUserId: string): Promise<void> {
    await this.assertCanPlay(acceptingUserId);
    const result = await this.pool.query<{creator_user_id:string}>(
      "SELECT creator_user_id FROM chess_challenges WHERE id=$1 AND status='open'",
      [challengeId],
    );
    if (result.rows[0]) await this.assertCanPlay(result.rows[0].creator_user_id);
  }

  async reportGame(reporterId: string, gameId: string, categoryInput: unknown, detailsInput: unknown) {
    const category = String(categoryInput ?? "");
    if (!REPORT_CATEGORIES.includes(category)) throw new ModerationError("INVALID_REPORT_CATEGORY","Choose a valid report category.");
    const details = textField(detailsInput,10,2000,"Report details");
    const seats = await this.pool.query<{user_id:string}>(
      "SELECT user_id FROM chess_game_players WHERE game_id=$1", [gameId]);
    if (!seats.rows.some(row => row.user_id === reporterId)) throw new ModerationError("NOT_A_PLAYER","Only a participant can report this match.");
    const reported = seats.rows.find(row => row.user_id !== reporterId);
    if (!reported) throw new ModerationError("PLAYER_NOT_FOUND","Opponent could not be found.");
    try {
      const result = await this.pool.query(
        `INSERT INTO game_reports(game_id,reporter_user_id,reported_user_id,category,details)
         VALUES($1,$2,$3,$4,$5) RETURNING id,status,created_at`,
        [gameId,reporterId,reported.user_id,category,details]);
      return result.rows[0];
    } catch (error) {
      if ((error as {code?:string}).code === "23505") throw new ModerationError("REPORT_ALREADY_EXISTS","You have already reported this match.");
      throw error;
    }
  }

  async openDispute(userId: string, gameId: string, categoryInput: unknown, detailsInput: unknown) {
    const category = String(categoryInput ?? "");
    if (!DISPUTE_CATEGORIES.includes(category)) throw new ModerationError("INVALID_DISPUTE_CATEGORY","Choose a valid dispute category.");
    const details = textField(detailsInput,10,2000,"Dispute details");
    const game = await this.pool.query(
      `SELECT g.status,r.completed_at FROM chess_games g
       JOIN chess_game_results r ON r.game_id=g.id
       WHERE g.id=$1 AND g.status='completed'
         AND r.completed_at > now()-interval '7 days'\n         AND EXISTS(SELECT 1 FROM chess_game_players p WHERE p.game_id=g.id AND p.user_id=$2)`,
      [gameId,userId]);
    if (!game.rows[0]) throw new ModerationError("DISPUTE_UNAVAILABLE","Only a participant in a completed match can dispute it.");
    const result = await this.pool.query(
      `INSERT INTO match_disputes(game_id,opened_by,category,details)
       VALUES($1,$2,$3,$4) ON CONFLICT(game_id,opened_by) DO NOTHING
       RETURNING id,status,created_at`, [gameId,userId,category,details]);
    if (!result.rows[0]) throw new ModerationError("DISPUTE_ALREADY_EXISTS","You already opened a dispute for this match.");
    return result.rows[0];
  }

  async analyzeCompletedGame(gameId: string): Promise<void> {
    const game = await this.pool.query<{white_id:string;black_id:string}>(
      `SELECT w.user_id AS white_id,b.user_id AS black_id
       FROM chess_games g JOIN chess_challenges c ON c.accepted_game_id=g.id AND c.status='matched'\n       JOIN chess_game_players w ON w.game_id=g.id AND w.color='w'
       JOIN chess_game_players b ON b.game_id=g.id AND b.color='b'
       WHERE g.id=$1 AND g.status='completed'`,[gameId]);
    const players = game.rows[0];
    if (!players) return;
    const cadence = await this.pool.query<{player_id:string;fast_moves:number;move_count:number}>(
      `WITH intervals AS (
         SELECT player_id,
           EXTRACT(EPOCH FROM (created_at - LAG(created_at) OVER (PARTITION BY player_id ORDER BY ply)))*1000 AS gap_ms
         FROM chess_moves WHERE game_id=$1
       )
       SELECT player_id,
         count(*) FILTER (WHERE gap_ms BETWEEN 0 AND 400)::int AS fast_moves,
         count(gap_ms)::int AS move_count
       FROM intervals GROUP BY player_id`,[gameId]);
    // Weak signal only: fast sequences can be caused by premoves or normal play.
    for (const row of cadence.rows) {
      const fastMoves = Number(row.fast_moves);
      const moveCount = Number(row.move_count);
      if (moveCount >= 10 && fastMoves >= 8) {
        await this.pool.query(
          `INSERT INTO fair_play_signals(game_id,player_user_id,signal_code,confidence,evidence)
           VALUES($1,$2,'high_fast_move_cadence','low',$3::jsonb)
           ON CONFLICT(game_id,player_user_id,signal_code) DO NOTHING`,
          [gameId,row.player_id,JSON.stringify({fastMoveCount:fastMoves,totalMoves:moveCount,thresholdMs:400})]);
      }
    }
    const rematches = await this.pool.query<{games:number;decisive_matches:number;winner_id:string|null}>(
      `WITH pair_games AS (
         SELECT r.winner_user_id,r.outcome
         FROM chess_challenges c JOIN chess_game_results r ON r.game_id=c.accepted_game_id
         WHERE c.status='matched' AND c.accepted_game_id<>$1
           AND c.created_at > now()-interval '24 hours'
           AND ((c.creator_user_id=$2 AND c.opponent_user_id=$3)
             OR (c.creator_user_id=$3 AND c.opponent_user_id=$2))
       ), winner_counts AS (
         SELECT winner_user_id,count(*)::int AS wins
         FROM pair_games WHERE outcome<>'draw' AND winner_user_id IS NOT NULL
         GROUP BY winner_user_id HAVING count(*) >= 4 ORDER BY wins DESC LIMIT 1
       )
       SELECT (SELECT count(*)::int FROM pair_games) AS games,
              (SELECT count(*)::int FROM pair_games WHERE outcome<>'draw') AS decisive_matches,
              winner_user_id AS winner_id
       FROM winner_counts`,
      [gameId,players.white_id,players.black_id]);
    const repeated = rematches.rows[0];
    if (Number(repeated?.games ?? 0) >= 5 && Number(repeated?.decisive_matches ?? 0) >= 4 && repeated?.winner_id) {
      await this.pool.query(
        `INSERT INTO fair_play_signals(game_id,player_user_id,signal_code,confidence,evidence)
         VALUES($1,$2,'repeated_one_sided_rematches','low',$3::jsonb)
         ON CONFLICT(game_id,player_user_id,signal_code) DO NOTHING`,
        [gameId,repeated.winner_id,JSON.stringify({priorMatches:Number(repeated.games),decisiveMatches:Number(repeated.decisive_matches),windowHours:24})]);
    }
  }

  async moderationQueue(limit = 50) {
    const safeLimit = Math.max(1,Math.min(100,Math.trunc(Number.isFinite(limit)?limit:50)));
    const [reports,disputes,signals,sanctions] = await Promise.all([
      this.pool.query(
        `SELECT r.id,r.game_id,r.category,r.details,r.status,r.created_at,
           reporter.id AS reporter_id,reporter.username_normalized AS reporter_username,
           target.id AS target_id,target.username_normalized AS target_username
         FROM game_reports r JOIN app_users reporter ON reporter.id=r.reporter_user_id
         JOIN app_users target ON target.id=r.reported_user_id
         WHERE r.status IN ('open','reviewing') ORDER BY r.created_at ASC LIMIT $1`,[safeLimit]),
      this.pool.query(
        `SELECT d.id,d.game_id,d.category,d.details,d.status,d.created_at,
           opener.id AS opener_id,opener.username_normalized AS opener_username
         FROM match_disputes d JOIN app_users opener ON opener.id=d.opened_by
         WHERE d.status IN ('open','reviewing') ORDER BY d.created_at ASC LIMIT $1`,[safeLimit]),
      this.pool.query(
        `SELECT s.id,s.game_id,s.player_user_id,s.signal_code,s.confidence,s.evidence,s.status,s.created_at,
           u.username_normalized AS player_username
         FROM fair_play_signals s JOIN app_users u ON u.id=s.player_user_id
         WHERE s.status IN ('unreviewed','reviewing') ORDER BY s.created_at ASC LIMIT $1`,[safeLimit]),
      this.pool.query(
        `SELECT s.id,s.player_user_id,s.sanction_type,s.reason,s.starts_at,s.expires_at,
           u.username_normalized AS player_username
         FROM player_sanctions s JOIN app_users u ON u.id=s.player_user_id
         WHERE s.revoked_at IS NULL AND (s.expires_at IS NULL OR s.expires_at>now())
         ORDER BY s.created_at DESC LIMIT $1`,[safeLimit]),
    ]);
    return {reports:reports.rows,disputes:disputes.rows,signals:signals.rows,sanctions:sanctions.rows};
  }

  async reviewReport(adminId: string, reportId: string, statusInput: unknown, noteInput: unknown) {
    const status = String(statusInput ?? "");
    if (!REPORT_STATUSES.includes(status)) throw new ModerationError("INVALID_STATUS","Invalid report review status.");
    const note = textField(noteInput,5,1000,"Review note");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query(
        `UPDATE game_reports SET status=$2,reviewed_by=$3,review_note=$4,reviewed_at=now()
         WHERE id=$1 AND status IN ('open','reviewing') RETURNING id,game_id,reported_user_id`,
        [reportId,status,adminId,note]);
      if (!result.rows[0]) throw new ModerationError("REPORT_NOT_FOUND","Open report was not found.");
      await client.query(
        "INSERT INTO moderation_action_log(admin_user_id,target_user_id,game_id,action_type,details) VALUES($1,$2,$3,'review_report',$4::jsonb)",
        [adminId,result.rows[0].reported_user_id,result.rows[0].game_id,JSON.stringify({reportId,status,note})]);
      await client.query("COMMIT"); return {success:true};
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async reviewDispute(adminId: string, disputeId: string, statusInput: unknown, noteInput: unknown) {
    const status = String(statusInput ?? "");
    if (!DISPUTE_STATUSES.includes(status)) throw new ModerationError("INVALID_STATUS","Invalid dispute resolution status.");
    const note = textField(noteInput,5,1000,"Resolution note");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query(
        `UPDATE match_disputes SET status=$2,reviewed_by=$3,resolution_note=$4,reviewed_at=now()
         WHERE id=$1 AND status IN ('open','reviewing') RETURNING id,game_id,opened_by`,
        [disputeId,status,adminId,note]);
      if (!result.rows[0]) throw new ModerationError("DISPUTE_NOT_FOUND","Open dispute was not found.");
      await client.query(
        "INSERT INTO moderation_action_log(admin_user_id,target_user_id,game_id,action_type,details) VALUES($1,$2,$3,'review_dispute',$4::jsonb)",
        [adminId,result.rows[0].opened_by,result.rows[0].game_id,JSON.stringify({disputeId,status,note})]);
      await client.query("COMMIT"); return {success:true};
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async issueSanction(adminId: string, targetId: string, typeInput: unknown, reasonInput: unknown, durationHoursInput: unknown) {
    const type = String(typeInput ?? "");
    if (!["warning","play_suspension","permanent_play_suspension"].includes(type)) throw new ModerationError("INVALID_SANCTION","Invalid sanction type.");
    const reason = textField(reasonInput,10,1000,"Sanction reason");
    let durationHours: number | null = null;
    if (type === "play_suspension") {
      durationHours = Number(durationHoursInput);
      if (!Number.isSafeInteger(durationHours) || durationHours < 1 || durationHours > 24*90) {
        throw new ModerationError("INVALID_DURATION","Temporary suspension must be 1 hour to 90 days.");
      }
    }
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query(
        `INSERT INTO player_sanctions(player_user_id,sanction_type,reason,expires_at,issued_by)
         VALUES($1,$2,$3,CASE WHEN $2='play_suspension' THEN now()+($4::int * interval '1 hour') ELSE NULL END,$5)
         RETURNING id,player_user_id,sanction_type,reason,starts_at,expires_at`,
        [targetId,type,reason,durationHours,adminId]);
      await client.query(
        "INSERT INTO moderation_action_log(admin_user_id,target_user_id,action_type,details) VALUES($1,$2,'issue_sanction',$3::jsonb)",
        [adminId,targetId,JSON.stringify({sanctionId:result.rows[0].id,type,reason,durationHours})]);
      await client.query("COMMIT");
      return result.rows[0];
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async reviewSignal(adminId: string, signalId: string, statusInput: unknown, noteInput: unknown) {
    const status = String(statusInput ?? "");
    if (!["reviewing","cleared","actioned"].includes(status)) throw new ModerationError("INVALID_STATUS","Invalid fair-play review status.");
    const note = textField(noteInput,5,1000,"Review note");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query(
        `UPDATE fair_play_signals SET status=$2,reviewed_by=$3,review_note=$4
         WHERE id=$1 AND status IN ('unreviewed','reviewing') RETURNING id,game_id,player_user_id`,
        [signalId,status,adminId,note]);
      if (!result.rows[0]) throw new ModerationError("SIGNAL_NOT_FOUND","Open fair-play signal was not found.");
      await client.query(
        "INSERT INTO moderation_action_log(admin_user_id,target_user_id,game_id,action_type,details) VALUES($1,$2,$3,'review_fair_play_signal',$4::jsonb)",
        [adminId,result.rows[0].player_user_id,result.rows[0].game_id,JSON.stringify({signalId,status,note})]);
      await client.query("COMMIT");
      return {success:true};
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async revokeSanction(adminId: string, sanctionId: string, noteInput: unknown) {
    const note = textField(noteInput,5,1000,"Revocation note");
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query(
        `UPDATE player_sanctions SET revoked_at=now(),revoked_by=$2
         WHERE id=$1 AND revoked_at IS NULL RETURNING player_user_id`,[sanctionId,adminId]);
      if (!result.rows[0]) throw new ModerationError("SANCTION_NOT_FOUND","Active sanction was not found.");
      await client.query(
        "INSERT INTO moderation_action_log(admin_user_id,target_user_id,action_type,details) VALUES($1,$2,'revoke_sanction',$3::jsonb)",
        [adminId,result.rows[0].player_user_id,JSON.stringify({sanctionId,note})]);
      await client.query("COMMIT");
      return {success:true};
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async getMySanctions(userId: string) {
    const result = await this.pool.query(
      `SELECT id,sanction_type,reason,starts_at,expires_at FROM player_sanctions
       WHERE player_user_id=$1 AND revoked_at IS NULL
       ORDER BY created_at DESC LIMIT 50`,[userId]);
    return result.rows;
  }
}
