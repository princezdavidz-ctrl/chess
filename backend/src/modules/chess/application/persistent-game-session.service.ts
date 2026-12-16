import { randomUUID } from "node:crypto";
import { ChessJsAdapter } from "../engine/chess-js.adapter";
import type { ChessColor, ChessMoveInput, ChessMoveRecord } from "../domain/chess-rules-engine";
import type { GameRepository } from "./game.repository";
import { GameRepositoryConflictError } from "./game.repository";
import type { CreateGameInput, GameClock, GameResult, GameResultReason, GameSnapshot, PlayerSeat, SubmitMoveInput } from "./game-session.service";
import { GameServiceError } from "./game-session.service";

/** Durable counterpart to the in-memory preview service. */
export class PersistentGameSessionService {
  constructor(private readonly repository: GameRepository) {}

  async close(): Promise<void> { await this.repository.close?.(); }

  async createGame(input: CreateGameInput, now = Date.now()): Promise<GameSnapshot> {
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
      clock: { whiteRemainingMs: input.timeControl.initialTimeMs,
        blackRemainingMs: input.timeControl.initialTimeMs, incrementMs: input.timeControl.incrementMs,
        activeColor: "w", lastStartedAt: now },
      result: null, drawOfferBy: null,
    };
    await this.repository.create(snapshot, input.timeControl.initialTimeMs);
    return structuredClone(snapshot);
  }

  async getGame(gameId: string, now = Date.now()): Promise<GameSnapshot> {
    const snapshot = await this.load(gameId);
    const previousVersion = snapshot.version;
    if (this.applyFlagFall(snapshot, now)) await this.persist(snapshot, previousVersion);
    return structuredClone(snapshot);
  }

  async submitMove(input: SubmitMoveInput, now = Date.now()): Promise<GameSnapshot> {
    const snapshot = await this.load(input.gameId);
    this.assertActive(snapshot); this.assertVersion(snapshot, input.expectedVersion);
    const seat = this.requirePlayer(snapshot, input.userId);
    if (snapshot.clock.activeColor !== seat.color) throw new GameServiceError("NOT_YOUR_TURN", "It is not your turn.");
    const engine = this.rebuildEngine(snapshot);
    if (this.applyFlagFall(snapshot, now)) {
      await this.persist(snapshot, input.expectedVersion);
      throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    }
    const elapsed = Math.max(0, now - (snapshot.clock.lastStartedAt ?? now));
    const remaining = this.remaining(snapshot.clock, seat.color) - elapsed;
    if (remaining <= 0) {
      this.setRemaining(snapshot.clock, seat.color, 0);
      this.finishTimeout(snapshot, seat.userId, now);
      await this.persist(snapshot, input.expectedVersion);
      throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    }
    let move: ChessMoveRecord;
    try { move = engine.makeMove(input.move); }
    catch { throw new GameServiceError("ILLEGAL_MOVE", "The submitted move is not legal in the current position."); }
    this.setRemaining(snapshot.clock, seat.color, remaining + snapshot.clock.incrementMs);
    snapshot.moves.push(move); snapshot.fen = engine.fen();
    snapshot.clock.activeColor = seat.color === "w" ? "b" : "w";
    snapshot.clock.lastStartedAt = now; snapshot.drawOfferBy = null; snapshot.version += 1;
    const status = engine.status();
    if (status.checkmate) this.finish(snapshot, seat.userId, "checkmate",
      seat.color === "w" ? "white_win" : "black_win", now);
    else if (status.automaticDraw) this.finish(snapshot, null,
      status.stalemate ? "stalemate" : "automatic_draw", "draw", now);
    await this.persist(snapshot, input.expectedVersion);
    return structuredClone(snapshot);
  }

  async offerDraw(gameId: string, userId: string, expectedVersion: number): Promise<GameSnapshot> {
    const s = await this.load(gameId); this.assertActive(s); this.assertVersion(s, expectedVersion);
    this.requirePlayer(s, userId);
    if (s.drawOfferBy === userId) throw new GameServiceError("DUPLICATE_DRAW_OFFER", "You have already offered a draw.");
    s.drawOfferBy = userId; s.version += 1;
    await this.persist(s, expectedVersion); return structuredClone(s);
  }

  async acceptDraw(gameId: string, userId: string, expectedVersion: number, now = Date.now()): Promise<GameSnapshot> {
    const s = await this.load(gameId); this.assertActive(s); this.assertVersion(s, expectedVersion);
    this.requirePlayer(s, userId);
    if (!s.drawOfferBy || s.drawOfferBy === userId) throw new GameServiceError("NO_DRAW_OFFER", "There is no draw offer from the other player.");
    this.finish(s, null, "draw_agreed", "draw", now);
    await this.persist(s, expectedVersion); return structuredClone(s);
  }

  async claimDraw(gameId: string, userId: string, expectedVersion: number, now = Date.now()): Promise<GameSnapshot> {
    const s = await this.load(gameId);
    this.assertActive(s);
    this.assertVersion(s, expectedVersion);
    this.requirePlayer(s, userId);
    if (this.applyFlagFall(s, now)) {
      await this.persist(s, expectedVersion);
      throw new GameServiceError("TIME_EXPIRED", "The active player's clock has expired.");
    }
    const status = this.rebuildEngine(s).status();
    if (status.threefoldClaimAvailable) {
      this.finish(s, null, "draw_claim_threefold", "draw", now);
    } else if (status.fiftyMoveClaimAvailable) {
      this.finish(s, null, "draw_claim_fifty_move", "draw", now);
    } else {
      throw new GameServiceError("DRAW_NOT_CLAIMABLE", "Neither the threefold-repetition nor fifty-move draw condition is currently claimable.");
    }
    await this.persist(s, expectedVersion);
    return structuredClone(s);
  }

  async resign(gameId: string, userId: string, expectedVersion: number, now = Date.now()): Promise<GameSnapshot> {
    const s = await this.load(gameId); this.assertActive(s); this.assertVersion(s, expectedVersion);
    this.requirePlayer(s, userId);
    const winner = s.players.find((p) => p.userId !== userId)!;
    this.finish(s, winner.userId, "resignation", winner.color === "w" ? "white_win" : "black_win", now);
    await this.persist(s, expectedVersion); return structuredClone(s);
  }

  async listActiveForUser(userId: string, limit = 50): Promise<GameSnapshot[]> {
    const active = await this.repository.listActiveForUser(userId, limit);
    const refreshed: GameSnapshot[] = [];
    for (const game of active) {
      refreshed.push(await this.getGame(game.id));
    }
    return refreshed;
  }

  private async load(id: string): Promise<GameSnapshot> {
    const snapshot = await this.repository.findById(id);
    if (!snapshot) throw new GameServiceError("GAME_NOT_FOUND", "Game does not exist.");
    return snapshot;
  }
  private async persist(snapshot: GameSnapshot, expectedVersion: number): Promise<void> {
    try { await this.repository.save(snapshot, expectedVersion); }
    catch (error) {
      if (error instanceof GameRepositoryConflictError) {
        throw new GameServiceError("STALE_VERSION", error.message);
      }
      throw error;
    }
  }
  private rebuildEngine(snapshot: GameSnapshot): ChessJsAdapter {
    const engine = new ChessJsAdapter();
    for (const move of snapshot.moves) engine.makeMove({
      from: move.from, to: move.to, ...(move.promotion ? { promotion: move.promotion } : {}),
    });
    if (engine.fen() !== snapshot.fen) throw new GameServiceError("CORRUPT_GAME_STATE", "Persisted moves do not match the saved position.");
    return engine;
  }
  private assertActive(s: GameSnapshot) {
    if (s.phase !== "active") throw new GameServiceError("GAME_FINISHED", "This game has already finished.");
  }
  private assertVersion(s: GameSnapshot, expected: number) {
    if (s.version !== expected) throw new GameServiceError("STALE_VERSION", "Game state changed. Refresh before retrying.");
  }
  private requirePlayer(s: GameSnapshot, id: string): PlayerSeat {
    const player = s.players.find((p) => p.userId === id);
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
    if (this.remaining(s.clock, color) - Math.max(0, now - s.clock.lastStartedAt) > 0) return false;
    this.setRemaining(s.clock, color, 0);
    const flagged = s.players.find((p) => p.color === color)!;
    this.finishTimeout(s, flagged.userId, now); return true;
  }
  private finishTimeout(s: GameSnapshot, flaggedUserId: string, now: number) {
    const engine = this.rebuildEngine(s);
    if (engine.status().insufficientMaterial) this.finish(s, null, "timeout", "draw", now);
    else {
      const winner = s.players.find((p) => p.userId !== flaggedUserId)!;
      this.finish(s, winner.userId, "timeout", winner.color === "w" ? "white_win" : "black_win", now);
    }
  }
  private finish(s: GameSnapshot, winnerUserId: string | null, reason: GameResultReason,
    outcome: GameResult["outcome"], now: number) {
    s.phase = "completed"; s.result = { winnerUserId, outcome, reason, completedAt: now };
    s.clock.activeColor = null; s.clock.lastStartedAt = null;
    s.drawOfferBy = null; s.version += 1;
  }
}
