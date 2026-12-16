import test from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { io as createClient, type Socket } from "socket.io-client";
import type { AddressInfo } from "node:net";

const enabled = Boolean(process.env.DATABASE_URL && process.env.AUTH_ACCESS_SECRET);

test("authenticated Socket.IO players receive authoritative shared game state", { skip: !enabled }, async () => {
  process.env.NODE_ENV = "test";
  const { server, games, auth, authPool, closeServerForTests } = await import("../src/server");
  assert.ok(auth, "PostgreSQL-backed authentication must be enabled");
  assert.ok("createGame" in games);

  const clients: Socket[] = [];
  try {
    await new Promise<void>((resolve, reject) => {
      server.once("error", reject);
      server.listen(0, () => { server.removeListener("error", reject); resolve(); });
    });
    const address = server.address() as AddressInfo;
    const url = `http://127.0.0.1:${address.port}`;
    const anonymous = createClient(url, {
      transports: ["websocket"], reconnection: false, timeout: 5_000,
    });
    clients.push(anonymous);
    await new Promise<void>((resolve, reject) => {
      anonymous.once("connect", () => reject(new Error("Anonymous socket unexpectedly connected")));
      anonymous.once("connect_error", () => resolve());
    });
    anonymous.disconnect();

    const suffix = randomUUID().replaceAll("-", "").slice(0, 12);
    const register = (name: string) => auth.register({
      email: `${name}.${suffix}@example.test`,
      username: `${name}_${suffix}`,
      password: "ChessTestPassword123",
      displayName: name,
    });
    const [white, black, outsider] = await Promise.all([
      register("white"), register("black"), register("outsider"),
    ]);

    const connect = async (accessToken: string): Promise<Socket> => {
      const socket = createClient(url, {
        auth: { accessToken }, transports: ["websocket"], reconnection: false,
        timeout: 5_000,
      });
      clients.push(socket);
      await new Promise<void>((resolve, reject) => {
        socket.once("connect", resolve);
        socket.once("connect_error", reject);
      });
      return socket;
    };
    const [whiteSocket, initialBlackSocket, outsiderSocket] = await Promise.all([
      connect(white.accessToken), connect(black.accessToken), connect(outsider.accessToken),
    ]);
    let blackSocket = initialBlackSocket;
    const makeGame = () => games.createGame({
      whiteUserId: white.user.id, blackUserId: black.user.id,
      timeControl: { initialTimeMs: 120_000, incrementMs: 0 },
    });
    const ack = (socket: Socket, event: string, payload: unknown) =>
      new Promise<{ ok: boolean; game?: any; error?: { code: string; message: string } }>((resolve, reject) => {
        socket.timeout(5_000).emit(event, payload, (error: Error | null, result: any) => {
          if (error) reject(error); else resolve(result);
        });
      });
    const waitForVersion = (socket: Socket, version: number) =>
      new Promise<any>((resolve, reject) => {
        const timer = setTimeout(() => { socket.off("game:state", listener); reject(new Error("Timed out waiting for game state")); }, 5_000);
        const listener = (state: any) => {
          if (state.version === version) { clearTimeout(timer); socket.off("game:state", listener); resolve(state); }
        };
        socket.on("game:state", listener);
      });

    const game = await makeGame();
    const [whiteJoin, blackJoin] = await Promise.all([
      ack(whiteSocket, "game:join", { gameId: game.id }),
      ack(blackSocket, "game:join", { gameId: game.id }),
    ]);
    assert.equal(whiteJoin.ok, true);
    assert.equal(blackJoin.ok, true);
    assert.equal(whiteJoin.game.id, blackJoin.game.id);
    assert.equal(whiteJoin.game.version, blackJoin.game.version);

    const unauthorized = await ack(outsiderSocket, "game:join", { gameId: game.id });
    assert.equal(unauthorized.ok, false);
    assert.equal(unauthorized.error?.code, "NOT_A_PLAYER");
    const unauthorizedMove = await ack(outsiderSocket, "game:move", {
      gameId: game.id, expectedVersion: game.version, move: { from: "e2", to: "e4" },
    });
    assert.equal(unauthorizedMove.ok, false);
    assert.equal(unauthorizedMove.error?.code, "GAME_ROOM_REQUIRED");

    const whiteBroadcast = waitForVersion(whiteSocket, game.version + 1);
    const blackBroadcast = waitForVersion(blackSocket, game.version + 1);
    const moved = await ack(whiteSocket, "game:move", {
      gameId: game.id, expectedVersion: game.version, move: { from: "e2", to: "e4" },
    });
    assert.equal(moved.ok, true);
    const [whiteState, blackState] = await Promise.all([whiteBroadcast, blackBroadcast]);
    assert.equal(whiteState.fen, blackState.fen);
    assert.equal(whiteState.moves.at(-1).san, "e4");

    const stale = await ack(blackSocket, "game:move", {
      gameId: game.id, expectedVersion: game.version, move: { from: "e7", to: "e5" },
    });
    assert.equal(stale.ok, false);
    assert.equal(stale.error?.code, "STALE_VERSION");
    const persisted = await games.getGame(game.id);
    assert.equal(persisted.version, game.version + 1);
    assert.equal(persisted.moves.length, 1);

    // Two authenticated sessions for the same player race with one expected version.
    const duplicateBlackSocket = await connect(black.accessToken);
    const duplicateJoin = await ack(duplicateBlackSocket, "game:join", { gameId: game.id });
    assert.equal(duplicateJoin.ok, true);
    const racePayload = {
      gameId: game.id, expectedVersion: persisted.version,
      move: { from: "e7", to: "e5" },
    };
    const race = await Promise.all([
      ack(blackSocket, "game:move", racePayload),
      ack(duplicateBlackSocket, "game:move", racePayload),
    ]);
    assert.equal(race.filter((result) => result.ok).length, 1);
    assert.equal(race.filter((result) => !result.ok && result.error?.code === "STALE_VERSION").length, 1);
    duplicateBlackSocket.disconnect();

    const afterRace = await games.getGame(game.id);
    assert.equal(afterRace.version, persisted.version + 1);
    assert.equal(afterRace.moves.length, 2, "concurrent duplicate moves must commit exactly once");

    blackSocket.disconnect();
    blackSocket = await connect(black.accessToken);
    const recovered = await ack(blackSocket, "game:join", { gameId: game.id });
    assert.equal(recovered.ok, true);
    assert.equal(recovered.game.version, afterRace.version);
    assert.equal(recovered.game.moves.length, 2, "rejoining must not duplicate committed moves");

    const drawGame = await makeGame();
    await Promise.all([
      ack(whiteSocket, "game:join", { gameId: drawGame.id }),
      ack(blackSocket, "game:join", { gameId: drawGame.id }),
    ]);
    const offered = await ack(whiteSocket, "game:draw:offer", {
      gameId: drawGame.id, expectedVersion: drawGame.version,
    });
    assert.equal(offered.ok, true);
    const accepted = await ack(blackSocket, "game:draw:accept", {
      gameId: drawGame.id, expectedVersion: offered.game.version,
    });
    assert.equal(accepted.ok, true);
    assert.equal(accepted.game.result.outcome, "draw");

    const resignGame = await makeGame();
    await Promise.all([
      ack(whiteSocket, "game:join", { gameId: resignGame.id }),
      ack(blackSocket, "game:join", { gameId: resignGame.id }),
    ]);
    const resigned = await ack(whiteSocket, "game:resign", {
      gameId: resignGame.id, expectedVersion: resignGame.version,
    });
    assert.equal(resigned.ok, true);
    assert.equal(resigned.game.result.winnerUserId, black.user.id);
    assert.equal(resigned.game.result.reason, "resignation");

    // The per-socket action budget must reject bursts before they reach game services.
    const floodSocket = await connect(outsider.accessToken);
    const floodResults = await Promise.all(Array.from({ length: 41 }, () =>
      ack(floodSocket, "game:join", { gameId: "not-a-uuid" }),
    ));
    assert.equal(floodResults.filter((result) => result.error?.code === "RATE_LIMITED").length, 1);
    assert.equal(floodResults.filter((result) => result.error?.code === "INVALID_GAME_ID").length, 40);
    floodSocket.disconnect();

    // Two players entering quick-play concurrently must be paired exactly once.
    const [queueA, queueB, queueCancel] = await Promise.all([
      register("queuea"), register("queueb"), register("queuecancel"),
    ]);
    const { matchmaking } = await import("../src/server");
    assert.ok(matchmaking, "PostgreSQL-backed matchmaking must be enabled");
    const queueInput = { initialTimeMs: 300_000, incrementMs: 0 };
    const duplicateQueueUser = await register("queueduplicate");
    const duplicateQueueResults = await Promise.all([
      matchmaking.join(duplicateQueueUser.user.id, queueInput),
      matchmaking.join(duplicateQueueUser.user.id, { initialTimeMs: 600_000, incrementMs: 0 }),
    ]);
    assert.equal(duplicateQueueResults.every((result) => result.status === "waiting"), true);
    const duplicateQueueStatus = await matchmaking.status(duplicateQueueUser.user.id);
    assert.equal(duplicateQueueStatus.status, "waiting");
    const activeQueueCount = await authPool!.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM chess_matchmaking_queue WHERE user_id=$1 AND status IN ('waiting','matching')",
      [duplicateQueueUser.user.id],
    );
    assert.equal(Number(activeQueueCount.rows[0].count), 1);

    const paired = await Promise.all([
      matchmaking.join(queueA.user.id, queueInput),
      matchmaking.join(queueB.user.id, queueInput),
    ]);
    const statusA = await matchmaking.status(queueA.user.id);
    const statusB = await matchmaking.status(queueB.user.id);
    assert.equal(statusA.status, "matched");
    assert.equal(statusB.status, "matched");
    assert.equal(statusA.gameId, statusB.gameId);
    assert.equal(paired.filter((result) => result.status === "matched").length, 1);
    assert.equal(paired.filter((result) => result.status === "waiting").length, 1);

    // Repeated join is idempotent while the matched game remains active.
    const repeated = await matchmaking.join(queueA.user.id, queueInput);
    assert.equal(repeated.status, "matched");
    assert.equal(repeated.gameId, statusA.gameId);

    // Cancellation is permitted only while waiting; a cancelled user can queue again.
    const waiting = await matchmaking.join(queueCancel.user.id, queueInput);
    assert.equal(waiting.status, "waiting");
    assert.equal((await matchmaking.cancel(queueCancel.user.id)).status, "cancelled");
    await assert.rejects(
      () => matchmaking.cancel(queueCancel.user.id),
      (error: any) => error.code === "QUEUE_NOT_CANCELLABLE",
    );
    const requeued = await matchmaking.join(queueCancel.user.id, queueInput);
    assert.equal(requeued.status, "waiting");
  } finally {
    for (const socket of clients) socket.disconnect();
    await closeServerForTests();
  }
});
