import { Pool } from "pg";

export type RatingCategory = "bullet" | "blitz" | "rapid" | "classical";
const CATEGORIES: RatingCategory[] = ["bullet", "blitz", "rapid", "classical"];
const START_RATING = 1200;
const K_FACTOR = 32;

function categoryFor(initialTimeMs: number, incrementMs: number): RatingCategory {
  // Approximate expected duration using the initial clock plus 40 increments.
  const estimatedMs = initialTimeMs + 40 * incrementMs;
  if (estimatedMs < 180_000) return "bullet";
  if (estimatedMs < 600_000) return "blitz";
  if (estimatedMs <= 3_600_000) return "rapid";
  return "classical";
}
function expectedScore(self: number, opponent: number): number {
  return 1 / (1 + Math.pow(10, (opponent - self) / 400));
}
function scoreFor(result: "win" | "draw" | "loss"): number {
  return result === "win" ? 1 : result === "draw" ? 0.5 : 0;
}

export class RatingService {
  constructor(private readonly pool: Pool) {}

  async recordCompletedChallengeGame(gameId: string): Promise<void> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const gameResult = await client.query<{
        status: string; initial_time_ms: string; increment_ms: string;
        outcome: "white_win" | "black_win" | "draw" | null; winner_user_id: string | null;
        challenge_id: string | null; is_quickplay: boolean; is_tournament_game: boolean;
      }>(
        `SELECT g.status,g.initial_time_ms,g.increment_ms,r.outcome,r.winner_user_id,
                c.id AS challenge_id,
                EXISTS(SELECT 1 FROM chess_matchmaking_queue mm WHERE mm.matched_game_id=g.id) AS is_quickplay,
                EXISTS(SELECT 1 FROM chess_tournament_pairings tp WHERE tp.game_id=g.id) AS is_tournament_game
         FROM chess_games g
         JOIN chess_game_results r ON r.game_id=g.id
         LEFT JOIN chess_challenges c ON c.accepted_game_id=g.id AND c.status='matched'
         WHERE g.id=$1 FOR UPDATE OF g`, [gameId],
      );
      const game = gameResult.rows[0];
      if (!game || game.status !== "completed" || !game.outcome ||
          (!game.challenge_id && !game.is_quickplay && !game.is_tournament_game)) {
        await client.query("COMMIT");
        return; // Only completed human competitive matches are rated; local AI practice is never persisted.
      }
      const category = categoryFor(Number(game.initial_time_ms), Number(game.increment_ms));
      const white = await client.query<{ user_id: string }>(
        "SELECT user_id FROM chess_game_players WHERE game_id=$1 AND color='w'", [gameId]);
      const black = await client.query<{ user_id: string }>(
        "SELECT user_id FROM chess_game_players WHERE game_id=$1 AND color='b'", [gameId]);
      const whiteId = white.rows[0]?.user_id;
      const blackId = black.rows[0]?.user_id;
      if (!whiteId || !blackId || whiteId === blackId) {
        throw new Error("Rated match must have two distinct player seats.");
      }

      // Serialize rating updates for both players in deterministic user-ID order.
      const playerIds = [whiteId, blackId].sort();
      for (const playerId of playerIds) {
        await client.query(
          "INSERT INTO player_ratings(user_id,category) VALUES($1,$2) ON CONFLICT DO NOTHING",
          [playerId, category],
        );
      }
      const current = await client.query<{ user_id: string; rating: number }>(
        "SELECT user_id,rating FROM player_ratings WHERE category=$1 AND user_id=ANY($2::uuid[]) ORDER BY user_id FOR UPDATE",
        [category, playerIds],
      );
      const ratings = new Map(current.rows.map((row) => [row.user_id, Number(row.rating)]));
      const whiteBefore = ratings.get(whiteId)!;
      const blackBefore = ratings.get(blackId)!;
      const whiteResult = game.outcome === "draw" ? "draw" :
        game.winner_user_id === whiteId ? "win" : "loss";
      const blackResult = whiteResult === "draw" ? "draw" : whiteResult === "win" ? "loss" : "win";
      const whiteDelta = Math.round(K_FACTOR * (scoreFor(whiteResult) - expectedScore(whiteBefore, blackBefore)));
      const blackDelta = Math.round(K_FACTOR * (scoreFor(blackResult) - expectedScore(blackBefore, whiteBefore)));

      const inserted = await client.query(
        "INSERT INTO rated_games(game_id,category) VALUES($1,$2) ON CONFLICT(game_id) DO NOTHING RETURNING game_id",
        [gameId, category],
      );
      if (inserted.rowCount !== 1) {
        await client.query("COMMIT");
        return; // Idempotent: never apply the same result twice.
      }

      const updates = [
        { id: whiteId, opponent: blackId, before: whiteBefore, delta: whiteDelta, result: whiteResult },
        { id: blackId, opponent: whiteId, before: blackBefore, delta: blackDelta, result: blackResult },
      ];
      for (const item of updates) {
        const after = Math.max(0, item.before + item.delta);
        await client.query(
          `UPDATE player_ratings SET rating=$3,games_played=games_played+1,
             wins=wins+CASE WHEN $4='win' THEN 1 ELSE 0 END,
             draws=draws+CASE WHEN $4='draw' THEN 1 ELSE 0 END,
             losses=losses+CASE WHEN $4='loss' THEN 1 ELSE 0 END,
             updated_at=now() WHERE user_id=$1 AND category=$2`,
          [item.id, category, after, item.result],
        );
        await client.query(
          `INSERT INTO rating_history(user_id,game_id,opponent_user_id,category,
             rating_before,rating_after,rating_delta,result)
           VALUES($1,$2,$3,$4,$5,$6,$7,$8)`,
          [item.id, gameId, item.opponent, category, item.before, after, after - item.before, item.result],
        );
      }
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally { client.release(); }
  }

  async getMyRatings(userId: string) {
    const result = await this.pool.query(
      "SELECT category,rating,games_played,wins,draws,losses,updated_at FROM player_ratings WHERE user_id=$1",
      [userId],
    );
    const byCategory = new Map(result.rows.map((row) => [row.category, row]));
    return CATEGORIES.map((category) => {
      const row = byCategory.get(category);
      return row ? {
        category, rating: Number(row.rating), gamesPlayed: Number(row.games_played),
        wins: Number(row.wins), draws: Number(row.draws), losses: Number(row.losses),
        updatedAt: new Date(row.updated_at).toISOString(),
      } : { category, rating: START_RATING, gamesPlayed: 0, wins: 0, draws: 0, losses: 0, updatedAt: null };
    });
  }

  async getLeaderboard(categoryInput: string, limit = 50) {
    if (!CATEGORIES.includes(categoryInput as RatingCategory)) throw new Error("Category must be bullet, blitz, rapid or classical.");
    const safeLimit = Math.max(1, Math.min(100, Math.trunc(Number.isFinite(limit) ? limit : 50)));
    const result = await this.pool.query(
      `SELECT r.user_id,u.username_normalized,u.display_name,r.rating,r.games_played,r.wins,r.draws,r.losses
       FROM player_ratings r JOIN app_users u ON u.id=r.user_id
       WHERE r.category=$1 AND r.games_played>0 AND u.is_active=true
       ORDER BY r.rating DESC,r.games_played DESC,r.updated_at ASC LIMIT $2`,
      [categoryInput, safeLimit],
    );
    return result.rows.map((row, index) => ({
      rank: index + 1, userId: row.user_id,
      username: row.username_normalized, displayName: row.display_name ?? row.username_normalized,
      rating: Number(row.rating), gamesPlayed: Number(row.games_played),
      wins: Number(row.wins), draws: Number(row.draws), losses: Number(row.losses),
    }));
  }

  async getMatchHistory(userId: string, limit = 30) {
    const safeLimit = Math.max(1, Math.min(100, Math.trunc(Number.isFinite(limit) ? limit : 30)));
    const result = await this.pool.query(
      `SELECT g.id AS game_id,g.initial_time_ms,g.increment_ms,g.created_at,
              r.outcome,r.winner_user_id,r.reason,r.completed_at,
              c.stake_minor,c.currency_code,
              opponent.id AS opponent_id,opponent.username_normalized AS opponent_username,
              opponent.display_name AS opponent_display_name,
              rh.category,rh.rating_delta,rh.rating_after
       FROM chess_game_players mine
       JOIN chess_games g ON g.id=mine.game_id
       JOIN chess_game_results r ON r.game_id=g.id
       JOIN chess_challenges c ON c.accepted_game_id=g.id AND c.status='matched'
       JOIN chess_game_players other ON other.game_id=g.id AND other.user_id<>mine.user_id
       JOIN app_users opponent ON opponent.id=other.user_id
       LEFT JOIN rating_history rh ON rh.user_id=mine.user_id AND rh.game_id=g.id
       WHERE mine.user_id=$1
       ORDER BY r.completed_at DESC LIMIT $2`,
      [userId, safeLimit],
    );
    return result.rows.map((row) => ({
      gameId: row.game_id, opponent: {
        userId: row.opponent_id, username: row.opponent_username,
        displayName: row.opponent_display_name ?? row.opponent_username,
      },
      result: row.outcome === "draw" ? "draw" : row.winner_user_id === userId ? "win" : "loss",
      reason: row.reason, category: row.category ?? categoryFor(Number(row.initial_time_ms), Number(row.increment_ms)),
      initialTimeMs: Number(row.initial_time_ms), incrementMs: Number(row.increment_ms),
      stakeMinor: Number(row.stake_minor), currencyCode: row.currency_code.trim(),
      completedAt: new Date(row.completed_at).toISOString(),
      ratingDelta: row.rating_delta === null ? null : Number(row.rating_delta),
      ratingAfter: row.rating_after === null ? null : Number(row.rating_after),
    }));
  }
}
