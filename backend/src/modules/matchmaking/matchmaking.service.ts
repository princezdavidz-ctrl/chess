import type { Pool } from "pg";
import type { GameSnapshot } from "../chess/application/game-session.service";

type RatingCategory = "bullet" | "blitz" | "rapid" | "classical";
type CreateGame = (input: {
  whiteUserId: string;
  blackUserId: string;
  timeControl: { initialTimeMs: number; incrementMs: number };
}) => Promise<GameSnapshot>;

export class MatchmakingError extends Error {
  constructor(readonly code: string, message: string) {
    super(message);
    this.name = "MatchmakingError";
  }
}

function categoryFor(initialTimeMs: number, incrementMs: number): RatingCategory {
  const estimate = initialTimeMs + 40 * incrementMs;
  if (estimate < 180_000) return "bullet";
  if (estimate < 600_000) return "blitz";
  if (estimate <= 3_600_000) return "rapid";
  return "classical";
}

export class MatchmakingService {
  constructor(private readonly pool: Pool, private readonly createGame: CreateGame) {}

  async join(userId: string, input: { initialTimeMs: number; incrementMs: number }) {
    if (!Number.isSafeInteger(input.initialTimeMs) || input.initialTimeMs < 30_000 ||
        input.initialTimeMs > 7_200_000 || !Number.isSafeInteger(input.incrementMs) ||
        input.incrementMs < 0 || input.incrementMs > 60_000) {
      throw new MatchmakingError("INVALID_TIME_CONTROL", "Choose a valid time control.");
    }
    const category = categoryFor(input.initialTimeMs, input.incrementMs);
    const client = await this.pool.connect();
    let queueId = "";
    let opponentId = "";
    try {
      await client.query("BEGIN");
      // Serialize each player's queue lifecycle across different time controls.
      // Then serialize candidate matching for this exact time control.
      await client.query(
        "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [`user:${userId}`],
      );
      const matchingKey = `match:${category}:${input.initialTimeMs}:${input.incrementMs}`;
      await client.query(
        "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [matchingKey],
      );
      const existing = await client.query<{
        id: string; status: string; matched_game_id: string | null;
        initial_time_ms: number; increment_ms: number;
      }>(
        `SELECT q.id,q.status,q.matched_game_id,q.initial_time_ms,q.increment_ms
         FROM chess_matchmaking_queue q
         LEFT JOIN chess_games g ON g.id=q.matched_game_id
         WHERE q.user_id=$1 AND (
           q.status IN ('waiting','matching') OR (q.status='matched' AND g.status='active')
         )
         ORDER BY q.created_at DESC LIMIT 1 FOR UPDATE OF q`,
        [userId],
      );
      const row = existing.rows[0];
      if (row?.status === "matched") {
        await client.query("COMMIT");
        return { status: "matched", gameId: row.matched_game_id };
      }
      if (row?.status === "matching") {
        await client.query("COMMIT");
        return { status: "matching", queueId: row.id };
      }
      if (row?.status === "waiting") {
        if (Number(row.initial_time_ms) !== input.initialTimeMs || Number(row.increment_ms) !== input.incrementMs) {
          await client.query("COMMIT");
          return { status: "waiting", queueId: row.id, category,
            initialTimeMs: Number(row.initial_time_ms), incrementMs: Number(row.increment_ms) };
        }
        queueId = row.id;
      } else {
        const rating = await client.query<{ rating: number }>(
          "SELECT rating FROM player_ratings WHERE user_id=$1 AND category=$2",
          [userId, category],
        );
        const inserted = await client.query<{ id: string }>(
          `INSERT INTO chess_matchmaking_queue
            (user_id,rating_category,initial_time_ms,increment_ms,rating_at_join,status)
           VALUES($1,$2,$3,$4,$5,'waiting') RETURNING id`,
          [userId, category, input.initialTimeMs, input.incrementMs, Number(rating.rows[0]?.rating ?? 1200)],
        );
        queueId = inserted.rows[0].id;
      }

      const ownRating = await client.query<{ rating_at_join: number }>(
        "SELECT rating_at_join FROM chess_matchmaking_queue WHERE id=$1",
        [queueId],
      );
      const targetRating = Number(ownRating.rows[0].rating_at_join);
      const candidates = await client.query<{ id: string; user_id: string }>(
        `SELECT id,user_id FROM chess_matchmaking_queue
         WHERE status='waiting' AND user_id<>$1 AND rating_category=$2
           AND initial_time_ms=$3 AND increment_ms=$4
           AND rating_at_join BETWEEN $5 AND $6
         ORDER BY abs(rating_at_join-$7),created_at ASC
         LIMIT 1 FOR UPDATE SKIP LOCKED`,
        [userId, category, input.initialTimeMs, input.incrementMs,
          Math.max(0, targetRating - 200), targetRating + 200, targetRating],
      );
      if (candidates.rowCount !== 1) {
        await client.query("COMMIT");
        return { status: "waiting", queueId, category, ratingRange: 200 };
      }
      opponentId = candidates.rows[0].user_id;
      await client.query(
        "UPDATE chess_matchmaking_queue SET status='matching',updated_at=now() WHERE id=ANY($1::uuid[])",
        [[queueId, candidates.rows[0].id]],
      );
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }

    try {
      const whiteUserId = Math.random() < 0.5 ? userId : opponentId;
      const blackUserId = whiteUserId === userId ? opponentId : userId;
      const game = await this.createGame({
        whiteUserId, blackUserId,
        timeControl: { initialTimeMs: input.initialTimeMs, incrementMs: input.incrementMs },
      });
      await this.pool.query(
        "UPDATE chess_matchmaking_queue SET status='matched',matched_game_id=$2,updated_at=now() WHERE id IN ($1, (SELECT id FROM chess_matchmaking_queue WHERE user_id=$3 AND status='matching' ORDER BY created_at DESC LIMIT 1)) AND status='matching'",
        [queueId, game.id, opponentId],
      );
      return { status: "matched", gameId: game.id };
    } catch (error) {
      await this.pool.query(
        "UPDATE chess_matchmaking_queue SET status='waiting',updated_at=now() WHERE id IN ($1,(SELECT id FROM chess_matchmaking_queue WHERE user_id=$2 AND status='matching' ORDER BY created_at DESC LIMIT 1)) AND status='matching'",
        [queueId, opponentId],
      );
      throw error;
    }
  }

  async status(userId: string) {
    const result = await this.pool.query(
      `SELECT q.id,q.status,q.matched_game_id,q.rating_category,q.initial_time_ms,q.increment_ms,q.created_at
       FROM chess_matchmaking_queue q
       LEFT JOIN chess_games g ON g.id=q.matched_game_id
       WHERE q.user_id=$1 AND (
         q.status IN ('waiting','matching') OR (q.status='matched' AND g.status='active')
       )
       ORDER BY q.created_at DESC LIMIT 1`,
      [userId],
    );
    const row = result.rows[0];
    if (!row) return { status: "idle" };
    return {
      queueId: row.id, status: row.status, gameId: row.matched_game_id,
      category: row.rating_category, initialTimeMs: Number(row.initial_time_ms),
      incrementMs: Number(row.increment_ms), createdAt: new Date(row.created_at).toISOString(),
    };
  }

  async cancel(userId: string) {
    const result = await this.pool.query(
      "UPDATE chess_matchmaking_queue SET status='cancelled',updated_at=now() WHERE user_id=$1 AND status='waiting' RETURNING id",
      [userId],
    );
    if (result.rowCount !== 1) {
      throw new MatchmakingError("QUEUE_NOT_CANCELLABLE", "There is no waiting queue entry to cancel. A match may already be forming.");
    }
    return { status: "cancelled" };
  }
}
