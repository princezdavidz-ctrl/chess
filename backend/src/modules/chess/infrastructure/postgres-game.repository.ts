import { Pool, type PoolClient } from "pg";
import { Chess } from "chess.js";
import type { GameResultReason, GameSnapshot, PlayerSeat } from "../application/game-session.service";
import { GameRepositoryConflictError, type GameRepository } from "../application/game.repository";

interface GameRow {
  id: string; status: string; white_remaining_ms: string; black_remaining_ms: string;
  increment_ms: string; active_color: "w" | "b" | null; clock_started_at: Date | null;
  current_fen: string; version: string; draw_offer_by: string | null;
  initial_time_ms: string; result_winner_user_id: string | null;
  result_outcome: "white_win" | "black_win" | "draw" | null;
  result_reason: GameResultReason;
  result_completed_at: Date | null;
}
interface MoveRow {
  color: "w" | "b"; from_square: string; to_square: string; san: string; lan: string;
  piece: string; captured_piece: string | null; promotion_piece: "q" | "r" | "b" | "n" | null;
  move_flags: string;
}
const asNumber = (value: string | number): number => Number(value);

export class PostgresGameRepository implements GameRepository {
  constructor(private readonly pool: Pool) {}

  static fromConnectionString(connectionString: string): PostgresGameRepository {
    return new PostgresGameRepository(new Pool({
      connectionString,
      max: 10,
      idleTimeoutMillis: 30_000,
      connectionTimeoutMillis: 5_000,
      ssl: process.env.PGSSL === "true" ? { rejectUnauthorized: true } : undefined,
    }));
  }

  async close(): Promise<void> { await this.pool.end(); }

  async create(snapshot: GameSnapshot, initialTimeMs: number): Promise<void> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query(
        `INSERT INTO chess_games
          (id,status,initial_time_ms,increment_ms,white_remaining_ms,black_remaining_ms,
           active_color,clock_started_at,current_fen,version,draw_offer_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
        [snapshot.id, snapshot.phase, initialTimeMs, snapshot.clock.incrementMs,
          snapshot.clock.whiteRemainingMs, snapshot.clock.blackRemainingMs,
          snapshot.clock.activeColor, snapshot.clock.lastStartedAt === null ? null : new Date(snapshot.clock.lastStartedAt),
          snapshot.fen, snapshot.version, snapshot.drawOfferBy],
      );
      for (const player of snapshot.players) {
        await client.query(
          "INSERT INTO chess_game_players (game_id,user_id,color) VALUES ($1,$2,$3)",
          [snapshot.id, player.userId, player.color],
        );
      }
      await this.insertEvent(client, snapshot.id, snapshot.version, "game_created", null,
        { fen: snapshot.fen, players: snapshot.players });
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally { client.release(); }
  }

  async findById(gameId: string): Promise<GameSnapshot | null> {
    const client = await this.pool.connect();
    try { return await this.loadSnapshot(client, gameId); }
    finally { client.release(); }
  }

  async save(snapshot: GameSnapshot, expectedVersion: number): Promise<void> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const locked = await client.query<GameRow>(
        "SELECT * FROM chess_games WHERE id = $1 FOR UPDATE", [snapshot.id],
      );
      if (locked.rowCount !== 1) throw new Error("Game not found.");
      const current = asNumber(locked.rows[0].version);
      if (current !== expectedVersion || snapshot.version <= expectedVersion) {
        throw new GameRepositoryConflictError();
      }
      const existingMoves = await client.query<{ count: string }>(
        "SELECT count(*)::text AS count FROM chess_moves WHERE game_id = $1", [snapshot.id],
      );
      const firstNewIndex = asNumber(existingMoves.rows[0].count);
      if (snapshot.moves.length < firstNewIndex) {
        throw new Error("Snapshot move history is shorter than persisted history.");
      }
      const replay = new Chess();
      for (let index = 0; index < snapshot.moves.length; index += 1) {
        const move = snapshot.moves[index];
        replay.move({ from: move.from, to: move.to, ...(move.promotion ? { promotion: move.promotion } : {}) });
        if (index < firstNewIndex) continue;
        const player = snapshot.players.find((seat) => seat.color === move.color);
        if (!player) throw new Error("Move has no matching player seat.");
        await client.query(
          `INSERT INTO chess_moves
            (game_id,ply,player_id,color,from_square,to_square,san,lan,piece,
             captured_piece,promotion_piece,move_flags,resulting_fen)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)`,
          [snapshot.id, index + 1, player.userId, move.color, move.from, move.to, move.san,
            move.lan, move.piece, move.captured ?? null, move.promotion ?? null,
            move.flags, replay.fen()],
        );
      }
      const update = await client.query(
        `UPDATE chess_games SET status=$2,white_remaining_ms=$3,black_remaining_ms=$4,
           increment_ms=$5,active_color=$6,clock_started_at=$7,current_fen=$8,
           version=$9,draw_offer_by=$10,updated_at=now()
         WHERE id=$1 AND version=$11`,
        [snapshot.id, snapshot.phase, snapshot.clock.whiteRemainingMs,
          snapshot.clock.blackRemainingMs, snapshot.clock.incrementMs, snapshot.clock.activeColor,
          snapshot.clock.lastStartedAt === null ? null : new Date(snapshot.clock.lastStartedAt),
          snapshot.fen, snapshot.version, snapshot.drawOfferBy, expectedVersion],
      );
      if (update.rowCount !== 1) throw new GameRepositoryConflictError();
      if (snapshot.result) {
        await client.query(
          `INSERT INTO chess_game_results (game_id,winner_user_id,outcome,reason,completed_at)
           VALUES ($1,$2,$3,$4,$5) ON CONFLICT (game_id) DO NOTHING`,
          [snapshot.id, snapshot.result.winnerUserId, snapshot.result.outcome,
            snapshot.result.reason, new Date(snapshot.result.completedAt)],
        );
      }
      await this.insertEvent(client, snapshot.id, snapshot.version, "game_state_changed", null,
        { phase: snapshot.phase, fen: snapshot.fen, moveCount: snapshot.moves.length, result: snapshot.result });
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally { client.release(); }
  }

  async listActiveForUser(userId: string, limit: number): Promise<GameSnapshot[]> {
    const safeLimit = Math.max(1, Math.min(100, Math.floor(limit)));
    const rows = await this.pool.query<{ game_id: string }>(
      `SELECT p.game_id FROM chess_game_players p
       JOIN chess_games g ON g.id=p.game_id
       WHERE p.user_id=$1 AND g.status='active'
       ORDER BY g.updated_at DESC LIMIT $2`, [userId, safeLimit],
    );
    const snapshots = await Promise.all(rows.rows.map((row) => this.findById(row.game_id)));
    return snapshots.filter((item): item is GameSnapshot => item !== null);
  }

  private async loadSnapshot(client: PoolClient, gameId: string): Promise<GameSnapshot | null> {
    const gameResult = await client.query<GameRow>(
      `SELECT g.*,
        r.winner_user_id AS result_winner_user_id,
        r.outcome AS result_outcome,
        r.reason AS result_reason,
        r.completed_at AS result_completed_at
       FROM chess_games g LEFT JOIN chess_game_results r ON r.game_id=g.id
       WHERE g.id=$1`, [gameId],
    );
    if (gameResult.rowCount !== 1) return null;
    const row = gameResult.rows[0];
    const [playersResult, movesResult] = await Promise.all([
      client.query<{ user_id: string; color: "w" | "b" }>(
        "SELECT user_id,color FROM chess_game_players WHERE game_id=$1 ORDER BY color", [gameId]),
      client.query<MoveRow>(
        "SELECT color,from_square,to_square,san,lan,piece,captured_piece,promotion_piece,move_flags FROM chess_moves WHERE game_id=$1 ORDER BY ply",
        [gameId]),
    ]);
    const players: PlayerSeat[] = playersResult.rows.map((p) => ({ userId: p.user_id, color: p.color }));
    return {
      id: row.id,
      phase: row.status as GameSnapshot["phase"],
      players,
      fen: row.current_fen,
      moves: movesResult.rows.map((m) => ({
        color: m.color, from: m.from_square, to: m.to_square, san: m.san, lan: m.lan,
        piece: m.piece, ...(m.captured_piece ? { captured: m.captured_piece } : {}),
        ...(m.promotion_piece ? { promotion: m.promotion_piece } : {}), flags: m.move_flags,
      })),
      version: asNumber(row.version),
      clock: {
        whiteRemainingMs: asNumber(row.white_remaining_ms),
        blackRemainingMs: asNumber(row.black_remaining_ms),
        incrementMs: asNumber(row.increment_ms),
        activeColor: row.active_color,
        lastStartedAt: row.clock_started_at ? row.clock_started_at.getTime() : null,
      },
      result: row.result_outcome ? {
        winnerUserId: row.result_winner_user_id,
        outcome: row.result_outcome,
        reason: row.result_reason,
        completedAt: row.result_completed_at!.getTime(),
      } : null,
      drawOfferBy: row.draw_offer_by,
    };
  }

  private async insertEvent(client: PoolClient, gameId: string, version: number,
    eventType: string, actorUserId: string | null, payload: Record<string, unknown>): Promise<void> {
    await client.query(
      `INSERT INTO chess_game_events (game_id,event_type,actor_user_id,game_version,payload)
       VALUES ($1,$2,$3,$4,$5)`,
      [gameId, eventType, actorUserId, version, JSON.stringify(payload)],
    );
  }
}
