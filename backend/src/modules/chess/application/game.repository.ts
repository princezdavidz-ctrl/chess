import type { GameSnapshot } from "./game-session.service";

/**
 * Persistence boundary for authoritative games.
 *
 * Implementations must commit the snapshot, newly appended moves, result and
 * event record in one database transaction. expectedVersion must be checked
 * while holding a row lock (or through a compare-and-swap UPDATE).
 */
export interface GameRepository {
  create(snapshot: GameSnapshot, initialTimeMs: number): Promise<void>;
  findById(gameId: string): Promise<GameSnapshot | null>;
  save(snapshot: GameSnapshot, expectedVersion: number): Promise<void>;
  listActiveForUser(userId: string, limit: number): Promise<GameSnapshot[]>;
  close?(): Promise<void>;
}

export class GameRepositoryConflictError extends Error {
  constructor(message = "The game was changed by another request.") {
    super(message);
    this.name = "GameRepositoryConflictError";
  }
}
