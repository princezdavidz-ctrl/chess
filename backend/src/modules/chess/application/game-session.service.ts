import { randomUUID } from "node:crypto";
import { ChessJsAdapter } from "../engine/chess-js.adapter";
import type { ChessColor, ChessMoveInput, ChessMoveRecord } from "../domain/chess-rules-engine";

export type GamePhase = "active" | "completed";
export type GameResultReason = "checkmate" | "stalemate" | "automatic_draw" | "draw_agreed" | "draw_claim_threefold" | "draw_claim_fifty_move" | "resignation" | "timeout";
export interface TimeControl { initialTimeMs: number; incrementMs: number; }
export interface PlayerSeat { userId: string; color: ChessColor; }
export interface GameClock {
  whiteRemainingMs: number;
  blackRemainingMs: number;
  incrementMs: number;
  activeColor: ChessColor | null;
  lastStartedAt: number | null;
}
export interface GameResult {
  winnerUserId: string | null;
  outcome: "white_win" | "black_win" | "draw";
  reason: GameResultReason;
  completedAt: number;
}
export interface GameSnapshot {
  id: string;
  phase: GamePhase;
  players: PlayerSeat[];
  fen: string;
  moves: ChessMoveRecord[];
  version: number;
  clock: GameClock;
  result: GameResult | null;
  drawOfferBy: string | null;
}
export interface CreateGameInput { whiteUserId: string; blackUserId: string; timeControl: TimeControl; }
export interface SubmitMoveInput { gameId: string; userId: string; expectedVersion: number; move: ChessMoveInput; }
export class GameServiceError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "GameServiceError"; }
}

/**
 * Authoritative game coordinator. This first implementation uses process memory;
 * replace its store with a transactional database repository before multi-instance
 * deployment. All mutations are serialized per Node event loop and guarded by version.
 */
export class GameSessionService {
  private readonly games = new Map<string, { snapshot: GameSnapshot; engine: ChessJsAdapter }>();

  createGame(input: CreateGameInput, now = Date.now()): GameSnapshot {
    if (!input.whiteUserId || !input.blackUserId || input.whiteUserId === input.blackUserId) {
      throw new GameServiceError("INVALID_PLAYERS", "A game requires two different players.");
    }
    if (!Number.isSafeInteger(input.timeControl.initialTimeMs) || input.timeControl.initialTimeMs <= 0 ||
        !Number.isSafeInteger(input.timeControl.incrementMs) || input.timeControl.incrementMs < 0) {
      throw new GameServiceError("INVALID_TIME_CONTROL", "Time control values must be positive integer milliseconds.");
    }
    const engine = new ChessJsAdapter();
    const snapshot: GameSnapshot = {
      id: randomUUID(), phase: "active",
      players: [{ userId: input.whiteUserId, color: "w" }, { userId: input.blackUserId, color: "b" }],
      fen: engine.fen(), moves: [], version: 1,
      clock: { whiteRemainingMs: input.timeControl.initialTimeMs, blackRemainingMs: input.timeControl.initialTimeMs,
        incrementMs: input.timeControl.incrementMs, activeColor: "w", lastStartedAt: now },
      result: null, drawOfferBy: null,
    };
    this.games.set(snapshot.id, { snapshot, engine });
    return this.copy(snapshot);
  }

  getGame(gameId: string, now = Date.now()): GameSnapshot {
    const game = this.requireGame(gameId);
    this.applyFlagFall(game.snapshot, now);
    return this.copy(game.snapshot);
  }

  submitMove(input: SubmitMoveInput, now = Date.now()): GameSnapshot {
    const game = this.requireGame(input.gameId);
    const s = game.snapshot;
    this.assertActive(s);
    this.assertVersion(s, input.expectedVersion);
    const seat = this.requirePlayer(s, input.userId);
    if (s.clock.activeColor !== seat.color) throw new GameServiceError("NOT_YOUR_TURN", "It is not your turn.");
    if (this.applyFlagFall(s, now)) throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    const elapsed = Math.max(0, now - (s.clock.lastStartedAt ?? now));
    const remaining = this.remaining(s.clock, seat.color) - elapsed;
    if (remaining <= 0) {
      this.setRemaining(s.clock, seat.color, 0);
      this.finishTimeout(s, seat.userId, now);
      throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    }
    let move: ChessMoveRecord;
    try { move = game.engine.makeMove(input.move); }
    catch { throw new GameServiceError("ILLEGAL_MOVE", "The submitted move is not legal in the current position."); }
    this.setRemaining(s.clock, seat.color, remaining + s.clock.incrementMs);
    s.moves.push(move);
    s.fen = game.engine.fen();
    s.clock.activeColor = seat.color === "w" ? "b" : "w";
    s.clock.lastStartedAt = now;
    s.drawOfferBy = null;
    s.version += 1;
    const status = game.engine.status();
    if (status.checkmate) this.finish(s, seat.userId, "checkmate", seat.color === "w" ? "white_win" : "black_win", now);
    else if (status.automaticDraw) this.finish(s, null, status.stalemate ? "stalemate" : "automatic_draw", "draw", now);
    return this.copy(s);
  }

  offerDraw(gameId: string, userId: string, expectedVersion: number): GameSnapshot {
    const s = this.requireGame(gameId).snapshot;
    this.assertActive(s); this.assertVersion(s, expectedVersion); this.requirePlayer(s, userId);
    if (s.drawOfferBy === userId) throw new GameServiceError("DUPLICATE_DRAW_OFFER", "You have already offered a draw.");
    s.drawOfferBy = userId; s.version += 1;
    return this.copy(s);
  }

  acceptDraw(gameId: string, userId: string, expectedVersion: number, now = Date.now()): GameSnapshot {
    const s = this.requireGame(gameId).snapshot;
    this.assertActive(s); this.assertVersion(s, expectedVersion); this.requirePlayer(s, userId);
    if (!s.drawOfferBy || s.drawOfferBy === userId) throw new GameServiceError("NO_DRAW_OFFER", "There is no draw offer from the other player.");
    this.finish(s, null, "draw_agreed", "draw", now);
    return this.copy(s);
  }

  claimDraw(gameId: string, userId: string, expectedVersion: number, now = Date.now()): GameSnapshot {
    const game = this.requireGame(gameId);
    const s = game.snapshot;
    this.assertActive(s);
    this.assertVersion(s, expectedVersion);
    this.requirePlayer(s, userId);
    if (this.applyFlagFall(s, now)) {
      throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    }
    const status = game.engine.status();
    if (status.threefoldClaimAvailable) {
      this.finish(s, null, "draw_claim_threefold", "draw", now);
      return this.copy(s);
    }
    if (status.fiftyMoveClaimAvailable) {
      this.finish(s, null, "draw_claim_fifty_move", "draw", now);
      return this.copy(s);
    }
    throw new GameServiceError("DRAW_NOT_CLAIMABLE", "Neither the threefold-repetition nor fifty-move draw condition is currently claimable.");
  }

  resign(gameId: string, userId: string, expectedVersion: number, now = Date.now()): GameSnapshot {
    const s = this.requireGame(gameId).snapshot;
    this.assertActive(s); this.assertVersion(s, expectedVersion);
    const seat = this.requirePlayer(s, userId);
    const winner = s.players.find((p) => p.userId !== userId)!;
    this.finish(s, winner.userId, "resignation", winner.color === "w" ? "white_win" : "black_win", now);
    return this.copy(s);
  }

  listActiveForUser(userId: string, limit = 50): GameSnapshot[] {
    const safeLimit = Math.max(1, Math.min(100, Math.trunc(Number.isFinite(limit) ? limit : 50)));
    return [...this.games.values()]
      .map((entry) => entry.snapshot)
      .filter((snapshot) => snapshot.phase === "active" && snapshot.players.some((player) => player.userId === userId))
      .sort((a, b) => (b.clock.lastStartedAt ?? 0) - (a.clock.lastStartedAt ?? 0))
      .slice(0, safeLimit)
      .map((snapshot) => this.copy(snapshot));
  }

  private requireGame(id: string) {
    const game = this.games.get(id);
    if (!game) throw new GameServiceError("GAME_NOT_FOUND", "Game does not exist.");
    return game;
  }
  private assertActive(s: GameSnapshot) {
    if (s.phase !== "active") throw new GameServiceError("GAME_FINISHED", "This game has already finished.");
  }
  private assertVersion(s: GameSnapshot, expected: number) {
    if (s.version !== expected) throw new GameServiceError("STALE_VERSION", "Game state changed. Refresh before retrying.");
  }
  private requirePlayer(s: GameSnapshot, userId: string) {
    const player = s.players.find((p) => p.userId === userId);
    if (!player) throw new GameServiceError("NOT_A_PLAYER", "Only players in this game may perform this action.");
    return player;
  }
  private remaining(c: GameClock, color: ChessColor) { return color === "w" ? c.whiteRemainingMs : c.blackRemainingMs; }
  private setRemaining(c: GameClock, color: ChessColor, value: number) {
    if (color === "w") c.whiteRemainingMs = value; else c.blackRemainingMs = value;
  }
  private applyFlagFall(s: GameSnapshot, now: number): boolean {
    if (s.phase !== "active" || !s.clock.activeColor || s.clock.lastStartedAt === null) return false;
    const color = s.clock.activeColor;
    const remaining = this.remaining(s.clock, color) - Math.max(0, now - s.clock.lastStartedAt);
    if (remaining > 0) return false;
    this.setRemaining(s.clock, color, 0);
    const flagged = s.players.find((p) => p.color === color)!;
    this.finishTimeout(s, flagged.userId, now);
    return true;
  }
  private finishTimeout(s: GameSnapshot, flaggedUserId: string, now: number) {
    // A full FIDE timeout-material adjudicator is intentionally a follow-up task.
    // Never award a timeout win if the position is globally insufficient material.
    const game = this.requireGame(s.id);
    if (game.engine.status().insufficientMaterial) this.finish(s, null, "timeout", "draw", now);
    else {
      const winner = s.players.find((p) => p.userId !== flaggedUserId)!;
      this.finish(s, winner.userId, "timeout", winner.color === "w" ? "white_win" : "black_win", now);
    }
  }
  private finish(s: GameSnapshot, winnerUserId: string | null, reason: GameResultReason,
    outcome: GameResult["outcome"], now: number) {
    s.phase = "completed";
    s.result = { winnerUserId, outcome, reason, completedAt: now };
    s.clock.activeColor = null; s.clock.lastStartedAt = null;
    s.drawOfferBy = null; s.version += 1;
  }
  private copy(s: GameSnapshot): GameSnapshot {
    return structuredClone(s);
  }
}
