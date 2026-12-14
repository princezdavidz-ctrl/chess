import { createServer } from "node:http";
import { GameServiceError, GameSessionService, PersistentGameSessionService, PostgresGameRepository } from "./modules/chess";

const port = Number(process.env.PORT ?? 3000);
const games = process.env.DATABASE_URL\n  ? new PersistentGameSessionService(PostgresGameRepository.fromConnectionString(process.env.DATABASE_URL))\n  : new GameSessionService();

async function readJson(request: import("node:http").IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += buffer.length;
    if (size > 32_768) throw new GameServiceError("BODY_TOO_LARGE", "Request body exceeds 32 KB.");
    chunks.push(buffer);
  }
  if (size === 0) return {};
  try { return JSON.parse(Buffer.concat(chunks).toString("utf8")) as Record<string, unknown>; }
  catch { throw new GameServiceError("INVALID_JSON", "Request body must be valid JSON."); }
}

function send(response: import("node:http").ServerResponse, status: number, payload: unknown) {
  response.writeHead(status, { "content-type": "application/json", "cache-control": "no-store" });
  response.end(JSON.stringify(payload));
}

const server = createServer(async (request, response) => {
  try {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (request.method === "GET" && url.pathname === "/") {
      return send(response, 200, {
        name: "Chess Underground API",
        status: "game-session-preview",
        realMoneyEnabled: false,
        persistence: process.env.DATABASE_URL ? "postgresql" : "in-memory",
      });
    }

    if (request.method === "POST" && url.pathname === "/games") {
      const body = await readJson(request);
      const timeControl = body.timeControl as { initialTimeMs: number; incrementMs: number } | undefined;
      const game = await games.createGame({
        whiteUserId: String(body.whiteUserId ?? ""),
        blackUserId: String(body.blackUserId ?? ""),
        timeControl: timeControl ?? { initialTimeMs: 300_000, incrementMs: 0 },
      });
      return send(response, 201, game);
    }

    const match = url.pathname.match(/^\/games\/([a-f0-9-]+)(?:\/(moves|resign|draw-offers|draw-acceptance))?$/i);
    if (!match) return send(response, 404, { error: "NOT_FOUND", message: "Route not found." });
    const gameId = match[1];
    const action = match[2];

    if (request.method === "GET" && !action) return send(response, 200, await games.getGame(gameId));
    if (request.method === "POST" && action) {
      const body = await readJson(request);
      const userId = String(body.userId ?? "");
      const expectedVersion = Number(body.expectedVersion);
      if (action === "moves") {
        return send(response, 200, await games.submitMove({
          gameId, userId, expectedVersion,
          move: body.move as { from: string; to: string; promotion?: "q" | "r" | "b" | "n" },
        }));
      }
      if (action === "resign") return send(response, 200, await games.resign(gameId, userId, expectedVersion));
      if (action === "draw-offers") return send(response, 200, await games.offerDraw(gameId, userId, expectedVersion));
      if (action === "draw-acceptance") return send(response, 200, await games.acceptDraw(gameId, userId, expectedVersion));
    }
    return send(response, 405, { error: "METHOD_NOT_ALLOWED", message: "Method not allowed." });
  } catch (error) {
    if (error instanceof GameServiceError) {
      const status = error.code === "GAME_NOT_FOUND" ? 404 :
        error.code === "STALE_VERSION" ? 409 :
        error.code === "NOT_A_PLAYER" ? 403 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    return send(response, 500, { error: "INTERNAL_ERROR", message: "An unexpected server error occurred." });
  }
});

server.listen(port, () => {
  process.stdout.write(`Chess Underground API listening on ${port}\n`);
});
