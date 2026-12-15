import test from "node:test";
import assert from "node:assert/strict";
import { GameSessionService, GameServiceError } from "../src/modules/chess/application/game-session.service";

function createGame(initialTimeMs = 60_000) {
  const service = new GameSessionService();
  const game = service.createGame({
    whiteUserId: "white-player",
    blackUserId: "black-player",
    timeControl: { initialTimeMs, incrementMs: 0 },
  }, 1_000);
  return { service, game };
}

function move(service: GameSessionService, gameId: string, userId: string,
  expectedVersion: number, from: string, to: string) {
  return service.submitMove({ gameId, userId, expectedVersion, move: { from, to } }, 2_000 + expectedVersion * 100);
}

test("rejects illegal moves without changing the game version", () => {
  const { service, game } = createGame();
  assert.throws(
    () => service.submitMove({
      gameId: game.id, userId: "white-player", expectedVersion: game.version,
      move: { from: "e2", to: "e5" },
    }, 1_100),
    (error: unknown) => error instanceof GameServiceError && error.code === "ILLEGAL_MOVE",
  );
  assert.equal(service.getGame(game.id, 1_100).version, game.version);
});

test("rejects moves from the wrong player and stale versions", () => {
  const { service, game } = createGame();
  assert.throws(
    () => service.submitMove({
      gameId: game.id, userId: "black-player", expectedVersion: game.version,
      move: { from: "e7", to: "e5" },
    }, 1_100),
    (error: unknown) => error instanceof GameServiceError && error.code === "NOT_YOUR_TURN",
  );
  const afterWhite = service.submitMove({
    gameId: game.id, userId: "white-player", expectedVersion: game.version,
    move: { from: "e2", to: "e4" },
  }, 1_100);
  assert.throws(
    () => service.submitMove({
      gameId: game.id, userId: "black-player", expectedVersion: game.version,
      move: { from: "e7", to: "e5" },
    }, 1_200),
    (error: unknown) => error instanceof GameServiceError && error.code === "STALE_VERSION",
  );
  assert.equal(afterWhite.version, game.version + 1);
});

test("records a checkmate result after Fool's Mate", () => {
  const { service, game } = createGame(300_000);
  let state = game;
  state = service.submitMove({ gameId: game.id, userId: "white-player", expectedVersion: state.version, move: { from: "f2", to: "f3" } }, 1_100);
  state = service.submitMove({ gameId: game.id, userId: "black-player", expectedVersion: state.version, move: { from: "e7", to: "e5" } }, 1_200);
  state = service.submitMove({ gameId: game.id, userId: "white-player", expectedVersion: state.version, move: { from: "g2", to: "g4" } }, 1_300);
  state = service.submitMove({ gameId: game.id, userId: "black-player", expectedVersion: state.version, move: { from: "d8", to: "h4" } }, 1_400);
  assert.equal(state.phase, "completed");
  assert.deepEqual(state.result && {
    winnerUserId: state.result.winnerUserId,
    outcome: state.result.outcome,
    reason: state.result.reason,
  }, { winnerUserId: "black-player", outcome: "black_win", reason: "checkmate" });
  assert.equal(state.clock.activeColor, null);
});

test("supports draw offer and acceptance", () => {
  const { service, game } = createGame();
  const offered = service.offerDraw(game.id, "white-player", game.version);
  const accepted = service.acceptDraw(game.id, "black-player", offered.version, 1_100);
  assert.equal(accepted.phase, "completed");
  assert.equal(accepted.result?.outcome, "draw");
  assert.equal(accepted.result?.reason, "draw_agreed");
});

test("resignation awards the game to the other player", () => {
  const { service, game } = createGame();
  const result = service.resign(game.id, "white-player", game.version, 1_100);
  assert.equal(result.result?.winnerUserId, "black-player");
  assert.equal(result.result?.reason, "resignation");
});

test("clock expiry completes the game and clears the active clock", () => {
  const { service, game } = createGame(5_000);
  const expired = service.getGame(game.id, 6_001);
  assert.equal(expired.phase, "completed");
  assert.equal(expired.result?.winnerUserId, "black-player");
  assert.equal(expired.result?.reason, "timeout");
  assert.equal(expired.clock.activeColor, null);
});
