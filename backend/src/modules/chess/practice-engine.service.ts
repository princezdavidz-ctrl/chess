import { Chess } from "chess.js";

export type PracticeDifficulty = "beginner" | "intermediate" | "advanced";
const VALUES: Record<string, number> = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 20_000 };

function evaluate(chess: Chess, perspective: "w" | "b"): number {
  if (chess.isCheckmate()) return chess.turn() === perspective ? -100_000 : 100_000;
  if (chess.isDraw()) return 0;
  let score = 0;
  for (const row of chess.board()) {
    for (const piece of row) {
      if (!piece) continue;
      const value = VALUES[piece.type] ?? 0;
      score += piece.color === perspective ? value : -value;
    }
  }
  return score;
}

function minimax(chess: Chess, depth: number, alpha: number, beta: number, perspective: "w" | "b"): number {
  if (depth === 0 || chess.isGameOver()) return evaluate(chess, perspective);
  const maximizing = chess.turn() === perspective;
  let best = maximizing ? -Infinity : Infinity;
  for (const move of chess.moves({ verbose: true })) {
    chess.move({ from: move.from, to: move.to, promotion: move.promotion });
    const score = minimax(chess, depth - 1, alpha, beta, perspective);
    chess.undo();
    if (maximizing) {
      best = Math.max(best, score);
      alpha = Math.max(alpha, best);
    } else {
      best = Math.min(best, score);
      beta = Math.min(beta, best);
    }
    if (beta <= alpha) break;
  }
  return best;
}

export class PracticeEngineService {
  getMove(fenInput: unknown, difficultyInput: unknown) {
    if (typeof fenInput !== "string" || fenInput.length > 128) {
      throw new Error("A valid FEN position is required.");
    }
    const difficulty: PracticeDifficulty =
      difficultyInput === "intermediate" || difficultyInput === "advanced" ? difficultyInput : "beginner";
    let chess: Chess;
    try { chess = new Chess(fenInput); }
    catch { throw new Error("The supplied FEN position is invalid."); }
    if (chess.isGameOver()) throw new Error("The practice position is already complete.");

    const perspective = chess.turn();
    const depth = difficulty === "advanced" ? 3 : difficulty === "intermediate" ? 2 : 1;
    const legalMoves = chess.moves({ verbose: true });
    let selected = legalMoves[0];
    let bestScore = -Infinity;
    for (const move of legalMoves) {
      chess.move({ from: move.from, to: move.to, promotion: move.promotion });
      const score = minimax(chess, depth - 1, -Infinity, Infinity, perspective);
      chess.undo();
      if (score > bestScore) {
        bestScore = score;
        selected = move;
      }
    }
    const played = chess.move({ from: selected.from, to: selected.to, promotion: selected.promotion });
    return {
      move: { from: selected.from, to: selected.to, ...(selected.promotion ? { promotion: selected.promotion } : {}), san: played.san },
      fen: chess.fen(),
      difficulty,
      engine: "chess.js minimax",
    };
  }
}
