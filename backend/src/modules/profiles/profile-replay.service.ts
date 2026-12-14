import { Pool } from "pg";

const INITIAL_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

function pgnEscape(value: string): string {
  return value.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/[\r\n]/g, " ");
}
function pgnDate(value: Date): string {
  return value.toISOString().slice(0, 10).replace(/-/g, ".");
}

export class ProfileReplayService {
  constructor(private readonly pool: Pool) {}

  async getPublicProfile(userId: string) {
    const userResult = await this.pool.query<{
      id: string; username_normalized: string; display_name: string | null; created_at: Date;
    }>(
      `SELECT id,username_normalized,display_name,created_at
       FROM app_users WHERE id=$1 AND is_active=true`, [userId],
    );
    const user = userResult.rows[0];
    if (!user) return null;

    const [ratingsResult, activityResult] = await Promise.all([
      this.pool.query(
        `SELECT category,rating,games_played,wins,draws,losses
         FROM player_ratings WHERE user_id=$1
         ORDER BY CASE category WHEN 'bullet' THEN 1 WHEN 'blitz' THEN 2 WHEN 'rapid' THEN 3 ELSE 4 END`,
        [userId],
      ),
      this.pool.query(
        `SELECT count(*)::int AS matches,
           count(*) FILTER (WHERE r.winner_user_id=$1)::int AS wins,
           count(*) FILTER (WHERE r.outcome='draw')::int AS draws
         FROM chess_game_players mine
         JOIN chess_game_results r ON r.game_id=mine.game_id
         JOIN chess_challenges c ON c.accepted_game_id=mine.game_id AND c.status='matched'
         WHERE mine.user_id=$1`, [userId],
      ),
    ]);
    const byCategory = new Map(ratingsResult.rows.map((row) => [row.category, row]));
    const categories = ["bullet", "blitz", "rapid", "classical"].map((category) => {
      const row = byCategory.get(category);
      return row ? {
        category, rating: Number(row.rating), gamesPlayed: Number(row.games_played),
        wins: Number(row.wins), draws: Number(row.draws), losses: Number(row.losses),
      } : { category, rating: 1200, gamesPlayed: 0, wins: 0, draws: 0, losses: 0 };
    });
    const activity = activityResult.rows[0] ?? { matches: 0, wins: 0, draws: 0 };
    return {
      player: {
        id: user.id, username: user.username_normalized,
        displayName: user.display_name ?? user.username_normalized,
        joinedAt: user.created_at.toISOString(),
      },
      ratings: categories,
      record: {
        matches: Number(activity.matches), wins: Number(activity.wins),
        draws: Number(activity.draws),
        losses: Number(activity.matches) - Number(activity.wins) - Number(activity.draws),
      },
    };
  }

  async getCompletedChallengeReplay(gameId: string) {
    const gameResult = await this.pool.query<{
      id: string; initial_time_ms: string; increment_ms: string; created_at: Date;
      completed_at: Date; outcome: "white_win" | "black_win" | "draw";
      reason: string; white_id: string; white_name: string; black_id: string; black_name: string;
    }>(
      `SELECT g.id,g.initial_time_ms,g.increment_ms,g.created_at,r.completed_at,
              r.outcome,r.reason,
              white.user_id AS white_id,
              COALESCE(white_user.display_name,white_user.username_normalized) AS white_name,
              black.user_id AS black_id,
              COALESCE(black_user.display_name,black_user.username_normalized) AS black_name
       FROM chess_games g
       JOIN chess_game_results r ON r.game_id=g.id
       JOIN chess_challenges c ON c.accepted_game_id=g.id AND c.status='matched'
       JOIN chess_game_players white ON white.game_id=g.id AND white.color='w'
       JOIN app_users white_user ON white_user.id=white.user_id
       JOIN chess_game_players black ON black.game_id=g.id AND black.color='b'
       JOIN app_users black_user ON black_user.id=black.user_id
       WHERE g.id=$1 AND g.status='completed' LIMIT 1`, [gameId],
    );
    const game = gameResult.rows[0];
    if (!game) return null;

    const moveResult = await this.pool.query<{
      ply: number; color: "w" | "b"; from_square: string; to_square: string;
      san: string; resulting_fen: string; promotion_piece: string | null;
    }>(
      `SELECT ply,color,from_square,to_square,san,resulting_fen,promotion_piece
       FROM chess_moves WHERE game_id=$1 ORDER BY ply ASC`, [gameId],
    );
    const moves = moveResult.rows.map((row) => ({
      ply: Number(row.ply), color: row.color, from: row.from_square, to: row.to_square,
      san: row.san, fen: row.resulting_fen,
      ...(row.promotion_piece ? { promotion: row.promotion_piece } : {}),
    }));
    const result = game.outcome === "draw" ? "1/2-1/2" :
      game.outcome === "white_win" ? "1-0" : "0-1";
    const headers = [
      ["Event", "Chess Underground Rated Challenge"],
      ["Site", "Chess Underground"],
      ["Date", pgnDate(game.completed_at)],
      ["White", game.white_name],
      ["Black", game.black_name],
      ["Result", result],
      ["TimeControl", `${Math.floor(Number(game.initial_time_ms) / 1000)}+${Math.floor(Number(game.increment_ms) / 1000)}`],
      ["Termination", game.reason],
      ["GameId", game.id],
    ];
    const notation: string[] = [];
    for (let index = 0; index < moves.length; index += 1) {
      const move = moves[index];
      if (move.color === "w") notation.push(`${Math.floor(index / 2) + 1}.`, move.san);
      else {
        if (notation.length === 0 || notation[notation.length - 1].endsWith(".")) {
          notation.push(`${Math.floor(index / 2) + 1}...`);
        }
        notation.push(move.san);
      }
    }
    const wrapped: string[] = [];
    let line = "";
    for (const token of [...notation, result]) {
      if (line.length && line.length + token.length + 1 > 80) {
        wrapped.push(line); line = token;
      } else line = line ? `${line} ${token}` : token;
    }
    if (line) wrapped.push(line);
    const pgn = [
      ...headers.map(([key, value]) => `[${key} "${pgnEscape(value)}"]`),
      "",
      wrapped.join("\n"),
    ].join("\n");
    return {
      gameId: game.id,
      players: {
        white: { id: game.white_id, displayName: game.white_name },
        black: { id: game.black_id, displayName: game.black_name },
      },
      result: game.outcome, reason: game.reason,
      initialTimeMs: Number(game.initial_time_ms), incrementMs: Number(game.increment_ms),
      completedAt: game.completed_at.toISOString(),
      initialFen: INITIAL_FEN,
      moves, pgn,
    };
  }
}
