import test from "node:test";
import assert from "node:assert/strict";
import { PersistentGameSessionService } from "../src/modules/chess/application/persistent-game-session.service";
import { GameRepositoryConflictError, type GameRepository } from "../src/modules/chess/application/game.repository";
import type { GameSnapshot } from "../src/modules/chess/application/game-session.service";

class MemoryGameRepository implements GameRepository {
  private readonly games = new Map<string, GameSnapshot>();
  async create(snapshot: GameSnapshot): Promise<void> {
    this.games.set(snapshot.id, structuredClone(snapshot));
  }
  async findById(id: string): Promise<GameSnapshot | null> {
    const game = this.games.get(id);
    return game ? structuredClone(game) : null;
  }
  async save(snapshot: GameSnapshot, expectedVersion: number): Promise<void> {
    const current = this.games.get(snapshot.id);
    if (!current || current.version !== expectedVersion) throw new GameRepositoryConflictError();
    this.games.set(snapshot.id, structuredClone(snapshot));
  }
  async listActiveForUser(userId: string): Promise<GameSnapshot[]> {
    return [...this.games.values()].filter(game =>
      game.phase === "active" && game.players.some(player => player.userId === userId)
    ).map(game => structuredClone(game));
  }
}

test("persists moves and rebuilds the same position after reload", async () => {
  const repository = new MemoryGameRepository();
  const service = new PersistentGameSessionService(repository);
  const created = await service.createGame({
    whiteUserId: "white-player",
    blackUserId: "black-player",
    timeControl: { initialTimeMs: 60_000, incrementMs: 2_000 },
  }, 1_000);
  const afterWhite = await service.submitMove({
    gameId: created.id, userId: "white-player", expectedVersion: created.version,
    move: { from: "e2", to: "e4" },
  }, 1_500);
  const afterBlack = await service.submitMove({
    gameId: created.id, userId: "black-player", expectedVersion: afterWhite.version,
    move: { from: "e7", to: "e5" },
  }, 2_000);
  const restored = await service.getGame(created.id, 2_100);
  assert.equal(restored.version, afterBlack.version);
  assert.equal(restored.fen, afterBlack.fen);
  assert.deepEqual(restored.moves.map(move => move.san), ["e4", "e5"]);
  assert.equal(restored.clock.activeColor, "w");
});

test("maps concurrent database version conflicts to stale-version errors", async () => {
  const repository = new MemoryGameRepository();
  const service = new PersistentGameSessionService(repository);
  const game = await service.createGame({
    whiteUserId: "white-player",
    blackUserId: "black-player",
    timeControl: { initialTimeMs: 60_000, incrementMs: 0 },
  }, 1_000);
  const first = await service.submitMove({
    gameId: game.id, userId: "white-player", expectedVersion: game.version,
    move: { from: "e2", to: "e4" },
  }, 1_100);
  await assert.rejects(
    () => service.submitMove({
      gameId: game.id, userId: "white-player", expectedVersion: game.version,
      move: { from: "d2", to: "d4" },
    }, 1_200),
    (error: unknown) => error instanceof Error && "code" in error &&
      (error as { code: string }).code === "STALE_VERSION",
  );
  assert.equal((await service.getGame(game.id, 1_300)).version, first.version);
});
