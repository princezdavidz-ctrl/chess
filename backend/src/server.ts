import { createServer } from "node:http";
import { Server as SocketIOServer, type Socket } from "socket.io";
import { Pool } from "pg";
import { MarketplaceError, MarketplaceService } from "./modules/marketplace/marketplace.service";
import { AuthError, AuthService } from "./modules/auth";
import { GameServiceError, GameSessionService, PersistentGameSessionService, PostgresGameRepository } from "./modules/chess";
import { RatingService } from "./modules/ratings/rating.service";
import { ProfileReplayService } from "./modules/profiles/profile-replay.service";
import { FairPlayAdminService, ModerationError } from "./modules/moderation/fair-play-admin.service";
import { TournamentError, TournamentService } from "./modules/tournaments/tournament.service";
import { TournamentEngineService } from "./modules/tournaments/tournament-engine.service";
import { PracticeEngineService } from "./modules/chess/practice-engine.service";
import { MatchmakingService, MatchmakingError } from "./modules/matchmaking/matchmaking.service";
import { MpesaDarajaService, MpesaError } from "./modules/payments/mpesa-daraja.service";

const port = Number(process.env.PORT ?? 3000);
const databaseUrl = process.env.DATABASE_URL;
const games = databaseUrl
  ? new PersistentGameSessionService(PostgresGameRepository.fromConnectionString(databaseUrl))
  : new GameSessionService();
const authPool = databaseUrl ? new Pool({
  connectionString: databaseUrl, max: 5,
  ...(process.env.PGSSL === "true" ? { ssl: { rejectUnauthorized: true } } : {}),
}) : null;
const authSecret = process.env.AUTH_ACCESS_SECRET;
if (databaseUrl && (!authSecret || authSecret.length < 32)) {
  throw new Error("Set AUTH_ACCESS_SECRET to a random secret of at least 32 characters when DATABASE_URL is configured.");
}
const auth = authPool && authSecret ? new AuthService(authPool, authSecret) : null;
const marketplace = authPool ? new MarketplaceService(authPool) : null;
const ratings = authPool ? new RatingService(authPool) : null;
const profileReplay = authPool ? new ProfileReplayService(authPool) : null;
const moderation = authPool ? new FairPlayAdminService(authPool) : null;
const tournaments = authPool ? new TournamentService(authPool) : null;
const tournamentEngine = authPool ? new TournamentEngineService(authPool) : null;
const practiceEngine = new PracticeEngineService();
const matchmaking = authPool ? new MatchmakingService(authPool, (input) => Promise.resolve(games.createGame(input))) : null;
const mpesa = authPool ? new MpesaDarajaService(authPool) : null;

async function processCompletedChallengeGame(gameId: string): Promise<void> {
  if (!marketplace || !ratings) return;
  await marketplace.settleGameIfChallenge(gameId, Number(process.env.PLATFORM_COMMISSION_BPS ?? 0));
  await ratings.recordCompletedChallengeGame(gameId);
  await moderation?.analyzeCompletedGame(gameId);
  await tournamentEngine?.refreshRoundCompletion(gameId);
}

async function readJson(request: import("node:http").IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += buffer.length;
    if (size > 32_768) throw new Error("Request body exceeds 32 KB.");
    chunks.push(buffer);
  }
  if (size === 0) return {};
  try {
    const value: unknown = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error();
    return value as Record<string, unknown>;
  } catch { throw new Error("Request body must be a JSON object."); }
}

function send(response: import("node:http").ServerResponse, status: number, payload: unknown) {
  response.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
  response.end(JSON.stringify(payload));
}

function requireAuth(request: import("node:http").IncomingMessage) {
  if (!auth) throw new AuthError("AUTH_UNAVAILABLE", "Authentication requires configured PostgreSQL storage.");
  const header = request.headers.authorization ?? "";
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) throw new AuthError("UNAUTHORIZED", "A Bearer access token is required.");
  return auth.authenticate(match[1]);
}

async function requireAdmin(request: import("node:http").IncomingMessage) {
  const user = requireAuth(request);
  if (!moderation) throw new ModerationError("MODERATION_UNAVAILABLE","Moderation requires configured PostgreSQL storage.");
  if (!(await moderation.isAdmin(user.id))) throw new ModerationError("ADMIN_REQUIRED","Administrator access is required.");
  return user;
}

const crmOrigin = process.env.CRM_ORIGIN;
const server = createServer(async (request, response) => {
  const origin = request.headers.origin;
  if (crmOrigin && origin === crmOrigin) {
    response.setHeader("Access-Control-Allow-Origin", crmOrigin);
    response.setHeader("Vary", "Origin");
    response.setHeader("Access-Control-Allow-Headers", "Authorization, Content-Type");
    response.setHeader("Access-Control-Allow-Methods", "GET, POST, PATCH, OPTIONS");
  }
  if (request.method === "OPTIONS") {
    response.writeHead(204);
    return response.end();
  }
  try {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (request.method === "GET" && url.pathname === "/") {
      return send(response, 200, {
        name: "Chess Underground API", status: "development-preview",
        realMoneyEnabled: false, persistence: databaseUrl ? "postgresql" : "in-memory",
        authentication: auth ? "enabled" : "unavailable_without_database",
      });
    }

    if (url.pathname === "/payments/mpesa/callback" && request.method === "POST") {
      if (!mpesa) return send(response, 503, { ResultCode: 1, ResultDesc: "Payment callback storage is unavailable." });
      const payload = await readJson(request);
      await mpesa.handleCallback(payload);
      return send(response, 200, { ResultCode: 0, ResultDesc: "Accepted" });
    }

    if ((url.pathname === "/payments/mpesa/stk" || url.pathname === "/payments/mpesa/stk-push") && request.method === "POST") {
      const user = requireAuth(request);
      if (!mpesa) return send(response, 503, { error: "MPESA_UNAVAILABLE", message: "Configure PostgreSQL before using payment sandbox." });
      const body = await readJson(request);
      return send(response, 202, await mpesa.initiateStkPush(user.id, {
        phoneNumber: body.phone ?? body.phoneNumber,
        amountKes: body.amountMinor === undefined ? body.amountKes : Number(body.amountMinor) / 100,
        accountReference: body.accountReference, description: body.description,
      }));
    }
    const paymentStatusMatch = url.pathname.match(/^\/payments\/([a-f0-9-]{36})$/i);
    if (paymentStatusMatch && request.method === "GET") {
      const user = requireAuth(request);
      if (!mpesa) return send(response, 503, { error: "MPESA_UNAVAILABLE", message: "Configure PostgreSQL first." });
      return send(response, 200, await mpesa.getPayment(user.id, paymentStatusMatch[1]));
    }

    if (url.pathname.startsWith("/matchmaking")) {
      const user = requireAuth(request);
      if (!matchmaking) return send(response, 503, { error: "MATCHMAKING_UNAVAILABLE", message: "Configure PostgreSQL first." });
      if (request.method === "POST" && url.pathname === "/matchmaking/join") {
        await moderation?.assertCanPlay(user.id);
        const body = await readJson(request);
        return send(response, 200, await matchmaking.join(user.id, {
          initialTimeMs: Number(body.initialTimeMs),
          incrementMs: Number(body.incrementMs ?? 0),
        }));
      }
      if (request.method === "GET" && url.pathname === "/matchmaking/status") {
        return send(response, 200, await matchmaking.status(user.id));
      }
      if (request.method === "POST" && url.pathname === "/matchmaking/cancel") {
        return send(response, 200, await matchmaking.cancel(user.id));
      }
      return send(response, 404, { error: "NOT_FOUND", message: "Matchmaking route not found." });
    }

    if (url.pathname === "/practice/engine-move" && request.method === "POST") {
      const body = await readJson(request);
      try {
        return send(response, 200, practiceEngine.getMove(body.fen, body.difficulty));
      } catch (error) {
        const message = error instanceof Error ? error.message : "Invalid practice position.";
        return send(response, 400, { error: "INVALID_PRACTICE_POSITION", message });
      }
    }

    if (url.pathname.startsWith("/auth/")) {
      if (!auth) return send(response, 503, { error: "AUTH_UNAVAILABLE", message: "Configure PostgreSQL and AUTH_ACCESS_SECRET first." });
      if (request.method === "POST" && url.pathname === "/auth/register") {
        const body = await readJson(request);
        return send(response, 201, await auth.register({
          email: String(body.email ?? ""), username: String(body.username ?? ""),
          password: String(body.password ?? ""), displayName: typeof body.displayName === "string" ? body.displayName : undefined,
        }));
      }
      if (request.method === "POST" && url.pathname === "/auth/login") {
        const body = await readJson(request);
        return send(response, 200, await auth.login(String(body.identifier ?? ""), String(body.password ?? "")));
      }
      if (request.method === "POST" && url.pathname === "/auth/refresh") {
        const body = await readJson(request);
        return send(response, 200, await auth.refresh(String(body.refreshToken ?? "")));
      }
      if (request.method === "POST" && url.pathname === "/auth/logout") {
        const body = await readJson(request);
        await auth.logout(String(body.refreshToken ?? ""));
        return send(response, 200, { success: true });
      }
      if (request.method === "GET" && url.pathname === "/auth/me") {
        const user = requireAuth(request);
        return send(response, 200, await auth.getProfile(user.id));
      }
      return send(response, 404, { error: "NOT_FOUND", message: "Authentication route not found." });
    }

    if (url.pathname.startsWith("/wallet") || url.pathname.startsWith("/challenges")) {
      if (!marketplace) return send(response, 503, { error: "MARKETPLACE_UNAVAILABLE", message: "Configure PostgreSQL before using the marketplace." });
      const user = requireAuth(request);
      if (url.pathname === "/wallet/development-credits" && request.method === "POST") {
        const body = await readJson(request);
        return send(response, 200, await marketplace.issueDevelopmentCredits(user.id, String(body.currencyCode ?? ""), body.amountMinor));
      }
      const walletMatch = url.pathname.match(/^\/wallet\/([A-Z]{3})$/i);
      if (walletMatch && request.method === "POST") {
        return send(response, 200, await marketplace.ensureWallet(user.id, walletMatch[1]));
      }
      if (walletMatch && request.method === "GET") {
        return send(response, 200, await marketplace.getWallet(user.id, walletMatch[1]));
      }
      if (url.pathname === "/challenges" && request.method === "GET") {
        const requestedLimit = Number(url.searchParams.get("limit") ?? 50);
        const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, Math.trunc(requestedLimit))) : 50;
        return send(response, 200, { challenges: await marketplace.listChallenges(user.id, limit, url.searchParams.get("currency") ?? "KES") });
      }
      if (url.pathname === "/challenges" && request.method === "POST") {
        await moderation?.assertCanPlay(user.id);
        const body = await readJson(request);
        return send(response, 201, await marketplace.createChallenge(user.id, {
          stakeMinor: body.stakeMinor, currencyCode: body.currencyCode,
          initialTimeMs: body.initialTimeMs, incrementMs: body.incrementMs,
          expiresInMinutes: body.expiresInMinutes,
        }));
      }
      const challengeMatch = url.pathname.match(/^\/challenges\/([a-f0-9-]+)(?:\/(accept|cancel))?$/i);
      if (challengeMatch && request.method === "POST") {
        const challengeId = challengeMatch[1];
        if (challengeMatch[2] === "accept") {
          await moderation?.assertChallengeCanBeAccepted(challengeId, user.id);
          return send(response, 200, await marketplace.acceptChallenge(user.id, challengeId));
        }
        if (challengeMatch[2] === "cancel") {
          await marketplace.cancelChallenge(user.id, challengeId);
          return send(response, 200, { success: true });
        }
      }
      return send(response, 404, { error: "NOT_FOUND", message: "Marketplace route not found." });
    }

    const gameModerationMatch = url.pathname.match(/^\/games\/([a-f0-9-]+)\/(reports|disputes)$/i);
    if (gameModerationMatch && request.method === "POST") {
      const user = requireAuth(request);
      if (!moderation) return send(response, 503, { error: "MODERATION_UNAVAILABLE", message: "Configure PostgreSQL first." });
      const body = await readJson(request);
      if (gameModerationMatch[2] === "reports") {
        return send(response, 201, await moderation.reportGame(user.id, gameModerationMatch[1], body.category, body.details));
      }
      return send(response, 201, await moderation.openDispute(user.id, gameModerationMatch[1], body.category, body.details));
    }

    if (url.pathname === "/moderation/me" && request.method === "GET") {
      const user = requireAuth(request);
      if (!moderation) return send(response, 503, { error: "MODERATION_UNAVAILABLE", message: "Configure PostgreSQL first." });
      return send(response, 200, { sanctions: await moderation.getMySanctions(user.id) });
    }

    if (url.pathname === "/tournaments" && request.method === "GET") {
      if (!tournaments) return send(response,503,{error:"TOURNAMENTS_UNAVAILABLE",message:"Configure PostgreSQL first."});
      return send(response,200,{tournaments:await tournaments.list(false)});
    }
    const publicTournamentDataMatch = url.pathname.match(/^\/tournaments\/([a-f0-9-]+)\/(rounds|standings)$/i);
    if (publicTournamentDataMatch && request.method === "GET") {
      requireAuth(request);
      if (!tournamentEngine) return send(response,503,{error:"TOURNAMENT_ENGINE_UNAVAILABLE",message:"Configure PostgreSQL first."});
      if (publicTournamentDataMatch[2] === "rounds") return send(response,200,{rounds:await tournamentEngine.listRounds(publicTournamentDataMatch[1])});
      return send(response,200,{standings:await tournamentEngine.standings(publicTournamentDataMatch[1])});
    }

    const tournamentRegistrationMatch = url.pathname.match(/^\/tournaments\/([a-f0-9-]+)\/registration$/i);
    if (tournamentRegistrationMatch && request.method === "GET") {
      if (!tournaments) return send(response,503,{error:"TOURNAMENTS_UNAVAILABLE",message:"Configure PostgreSQL first."});
      const user=requireAuth(request);
      return send(response,200,await tournaments.getPlayerRegistration(user.id,tournamentRegistrationMatch[1]));
    }

    const tournamentMatch = url.pathname.match(/^\/tournaments\/([a-f0-9-]+)(?:\/(register|withdraw))?$/i);
    if (tournamentMatch) {
      if (!tournaments) return send(response,503,{error:"TOURNAMENTS_UNAVAILABLE",message:"Configure PostgreSQL first."});
      if (request.method === "GET" && !tournamentMatch[2]) {
        requireAuth(request);
        const tournament = await tournaments.get(tournamentMatch[1],false);
        return send(response,200,{tournament});
      }
      if (request.method === "POST" && tournamentMatch[2]) {
        const user = requireAuth(request);
        if (tournamentMatch[2] === "register") return send(response,201,await tournaments.register(user.id,tournamentMatch[1]));
        return send(response,200,await tournaments.withdraw(user.id,tournamentMatch[1]));
      }
    }

    if (url.pathname.startsWith("/admin/")) {
      const admin = await requireAdmin(request);
      if (!tournaments && url.pathname.startsWith("/admin/tournaments")) {
        return send(response,503,{error:"TOURNAMENTS_UNAVAILABLE",message:"Configure PostgreSQL first."});
      }
      if (url.pathname === "/admin/tournaments" && request.method === "GET") {
        return send(response,200,{tournaments:await tournaments!.list(true)});
      }
      if (url.pathname === "/admin/tournaments" && request.method === "POST") {
        const body = await readJson(request);
        return send(response,201,{tournament:await tournaments!.create(admin.id,body)});
      }
      if (url.pathname === "/admin/tournament-finance/accounts" && request.method === "GET") {
        return send(response,200,{accounts:await tournaments!.platformAccountSummary()});
      }
      const tournamentFinanceMatch = url.pathname.match(/^\/admin\/tournaments\/([a-f0-9-]+)\/finance$/i);
      if (tournamentFinanceMatch && request.method === "GET") {
        return send(response,200,await tournaments!.financialSummary(tournamentFinanceMatch[1]));
      }
      const adminTournamentDataMatch = url.pathname.match(/^\/admin\/tournaments\/([a-f0-9-]+)\/(rounds|standings)(?:\/(generate))?$/i);
      if (adminTournamentDataMatch) {
        if (!tournamentEngine) return send(response,503,{error:"TOURNAMENT_ENGINE_UNAVAILABLE",message:"Configure PostgreSQL first."});
        const id=adminTournamentDataMatch[1], section=adminTournamentDataMatch[2], action=adminTournamentDataMatch[3];
        if (section === "rounds" && action === "generate" && request.method === "POST") return send(response,201,await tournamentEngine.generateNextRound(admin.id,id));
        if (section === "rounds" && !action && request.method === "GET") return send(response,200,{rounds:await tournamentEngine.listRounds(id)});
        if (section === "standings" && !action && request.method === "GET") return send(response,200,{standings:await tournamentEngine.standings(id)});
      }
      const adminTournamentMatch = url.pathname.match(/^\/admin\/tournaments\/([a-f0-9-]+)(?:\/(roster|status|players\/([a-f0-9-]+)))?$/i);
      if (adminTournamentMatch) {
        const tournamentId = adminTournamentMatch[1];
        const action = adminTournamentMatch[2];
        if (request.method === "GET" && !action) {
          const [tournament,players] = await Promise.all([tournaments!.get(tournamentId,true),tournaments!.roster(tournamentId)]);
          return send(response,200,{tournament,players});
        }
        if (request.method === "GET" && action === "roster") {
          return send(response,200,{players:await tournaments!.roster(tournamentId)});
        }
        if (request.method === "PATCH" && action === "status") {
          const body = await readJson(request);
          const tournament = await tournaments!.setStatus(admin.id,tournamentId,body.status);
          if (body.status === "in_progress" && tournamentEngine) {
            const round = await tournamentEngine.generateNextRound(admin.id,tournamentId);
            return send(response,200,{tournament, ...round});
          }
          return send(response,200,{tournament});
        }
        if (request.method === "PATCH" && action?.startsWith("players/")) {
          const body = await readJson(request);
          return send(response,200,{player:await tournaments!.setPlayerStatus(admin.id,tournamentId,adminTournamentMatch[3],body.status)});
        }
      }
      if (request.method === "GET" && url.pathname === "/admin/moderation/queue") {
        const requestedLimit = Number(url.searchParams.get("limit") ?? 50);
        const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, Math.trunc(requestedLimit))) : 50;
        return send(response, 200, await moderation!.moderationQueue(limit));
      }
      const reportMatch = url.pathname.match(/^\/admin\/reports\/([a-f0-9-]+)$/i);
      if (reportMatch && request.method === "PATCH") {
        const body = await readJson(request);
        return send(response, 200, await moderation!.reviewReport(admin.id, reportMatch[1], body.status, body.note));
      }
      const disputeMatch = url.pathname.match(/^\/admin\/disputes\/([a-f0-9-]+)$/i);
      if (disputeMatch && request.method === "PATCH") {
        const body = await readJson(request);
        return send(response, 200, await moderation!.reviewDispute(admin.id, disputeMatch[1], body.status, body.note));
      }
      const signalMatch = url.pathname.match(/^\/admin\/signals\/([a-f0-9-]+)$/i);
      if (signalMatch && request.method === "PATCH") {
        const body = await readJson(request);
        return send(response, 200, await moderation!.reviewSignal(admin.id, signalMatch[1], body.status, body.note));
      }
      const playerSanctionMatch = url.pathname.match(/^\/admin\/players\/([a-f0-9-]+)\/sanctions$/i);
      if (playerSanctionMatch && request.method === "POST") {
        const body = await readJson(request);
        return send(response, 201, await moderation!.issueSanction(admin.id, playerSanctionMatch[1], body.type, body.reason, body.durationHours));
      }
      const sanctionRevokeMatch = url.pathname.match(/^\/admin\/sanctions\/([a-f0-9-]+)\/revoke$/i);
      if (sanctionRevokeMatch && request.method === "POST") {
        const body = await readJson(request);
        return send(response, 200, await moderation!.revokeSanction(admin.id, sanctionRevokeMatch[1], body.note));
      }
      return send(response, 404, { error: "NOT_FOUND", message: "Admin route not found." });
    }

    const publicProfileMatch = url.pathname.match(/^\/players\/([a-f0-9-]+)\/profile$/i);
    if (publicProfileMatch && request.method === "GET") {
      requireAuth(request);
      if (!profileReplay) return send(response, 503, { error: "PROFILES_UNAVAILABLE", message: "Configure PostgreSQL first." });
      const profile = await profileReplay.getPublicProfile(publicProfileMatch[1]);
      if (!profile) return send(response, 404, { error: "PLAYER_NOT_FOUND", message: "Player profile not found." });
      return send(response, 200, profile);
    }

    const replayMatch = url.pathname.match(/^\/games\/([a-f0-9-]+)\/replay$/i);
    if (replayMatch && request.method === "GET") {
      requireAuth(request);
      if (!profileReplay) return send(response, 503, { error: "REPLAY_UNAVAILABLE", message: "Configure PostgreSQL first." });
      const replay = await profileReplay.getCompletedChallengeReplay(replayMatch[1]);
      if (!replay) return send(response, 404, { error: "REPLAY_NOT_FOUND", message: "Completed challenge replay not found." });
      return send(response, 200, replay);
    }

    if (url.pathname === "/ratings/me" && request.method === "GET") {
      const user = requireAuth(request);
      if (!ratings) return send(response, 503, { error: "RATINGS_UNAVAILABLE", message: "Configure PostgreSQL first." });
      return send(response, 200, { ratings: await ratings.getMyRatings(user.id) });
    }

    if (url.pathname === "/leaderboards" && request.method === "GET") {
      requireAuth(request);
      if (!ratings) return send(response, 503, { error: "RATINGS_UNAVAILABLE", message: "Configure PostgreSQL first." });
      const category = url.searchParams.get("category") ?? "rapid";
      if (!["bullet", "blitz", "rapid", "classical"].includes(category)) {
        return send(response, 400, { error: "INVALID_RATING_CATEGORY", message: "Category must be bullet, blitz, rapid or classical." });
      }
      const requestedLimit = Number(url.searchParams.get("limit") ?? 50);
      const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, Math.trunc(requestedLimit))) : 50;
      const leaderboard = await ratings.getLeaderboard(category, limit);
      return send(response, 200, { category, players: leaderboard });
    }

    if (url.pathname === "/games/history" && request.method === "GET") {
      const user = requireAuth(request);
      if (!ratings) return send(response, 503, { error: "HISTORY_UNAVAILABLE", message: "Configure PostgreSQL first." });
      const requestedLimit = Number(url.searchParams.get("limit") ?? 30);
      const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, Math.trunc(requestedLimit))) : 30;
      return send(response, 200, { matches: await ratings.getMatchHistory(user.id, limit) });
    }

    if (url.pathname === "/games" && request.method === "GET") {
      const user = requireAuth(request);
      const requestedLimit = Number(url.searchParams.get("limit") ?? 50);
      const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, Math.trunc(requestedLimit))) : 50;
      const activeGames = await games.listActiveForUser(user.id, limit);
      for (const game of activeGames) {
        if (game.phase === "completed") await processCompletedChallengeGame(game.id);
      }
      return send(response, 200, { games: activeGames.filter((game) => game.phase === "active") });
    }

    if (url.pathname === "/games" && request.method === "POST") {
      const user = requireAuth(request);
      await moderation?.assertCanPlay(user.id);
      const body = await readJson(request);
      const timeControl = body.timeControl as { initialTimeMs: number; incrementMs: number } | undefined;
      const game = await games.createGame({
        whiteUserId: user.id, blackUserId: String(body.opponentUserId ?? ""),
        timeControl: timeControl ?? { initialTimeMs: 300_000, incrementMs: 0 },
      });
      return send(response, 201, game);
    }

    const match = url.pathname.match(/^\/games\/([a-f0-9-]+)(?:\/(moves|resign|draw-offers|draw-acceptance|draw-claims))?$/i);
    if (!match) return send(response, 404, { error: "NOT_FOUND", message: "Route not found." });
    const user = requireAuth(request);
    const gameId = match[1];
    const action = match[2];

    if (request.method === "GET" && !action) {
      const game = await games.getGame(gameId);
      if (!game.players.some((player) => player.userId === user.id)) {
        return send(response, 403, { error: "NOT_A_PLAYER", message: "Only players in this game may view it." });
      }
      if (game.phase === "completed") await processCompletedChallengeGame(game.id);
      return send(response, 200, game);
    }
    if (request.method === "POST" && action) {
      const body = await readJson(request);
      const expectedVersion = Number(body.expectedVersion);
      if (!Number.isSafeInteger(expectedVersion) || expectedVersion < 1) {
        return send(response, 400, { error: "INVALID_VERSION", message: "expectedVersion must be a positive integer." });
      }
      let updated: Awaited<ReturnType<typeof games.getGame>> | undefined;
      if (action === "moves") updated = await games.submitMove({
        gameId, userId: user.id, expectedVersion,
        move: body.move as { from: string; to: string; promotion?: "q" | "r" | "b" | "n" },
      });
      else if (action === "resign") updated = await games.resign(gameId, user.id, expectedVersion);
      else if (action === "draw-offers") updated = await games.offerDraw(gameId, user.id, expectedVersion);
      else if (action === "draw-acceptance") updated = await games.acceptDraw(gameId, user.id, expectedVersion);
      else if (action === "draw-claims") updated = await games.claimDraw(gameId, user.id, expectedVersion);
      if (updated) {
        if (updated.phase === "completed") await processCompletedChallengeGame(updated.id);
        return send(response, 200, updated);
      }
    }
    return send(response, 405, { error: "METHOD_NOT_ALLOWED", message: "Method not allowed." });
  } catch (error) {
    if (error instanceof MatchmakingError) {
      const status = error.code === "QUEUE_NOT_CANCELLABLE" ? 409 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    if (error instanceof TournamentError) {
      const status = error.code.endsWith("_NOT_FOUND") ? 404 : error.code === "TOURNAMENT_FULL" || error.code === "ALREADY_REGISTERED" ? 409 : 400;
      return send(response,status,{error:error.code,message:error.message});
    }
    if (error instanceof ModerationError) {
      const status = error.code === "ADMIN_REQUIRED" || error.code === "PLAY_RESTRICTED" ? 403 :
        error.code.endsWith("_NOT_FOUND") ? 404 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    if (error instanceof AuthError) {
      const status = error.code === "UNAUTHORIZED" || error.code === "INVALID_REFRESH_TOKEN" ? 401 :
        error.code === "AUTH_UNAVAILABLE" ? 503 : error.code === "USER_NOT_FOUND" ? 404 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    if (error instanceof MpesaError) {
      const status = error.code === "PAYMENT_NOT_FOUND" ? 404 :
        error.code === "MPESA_NOT_CONFIGURED" || error.code === "MPESA_DISABLED" ? 503 :
        error.code === "MPESA_AUTH_FAILED" || error.code === "MPESA_STK_REJECTED" || error.code === "MPESA_REQUEST_FAILED" ? 502 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    if (error instanceof MarketplaceError) {
      const status = error.code === "WALLET_NOT_FOUND" || error.code === "CHALLENGE_UNAVAILABLE" ? 404 :
        error.code === "INSUFFICIENT_CREDITS" ? 409 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    if (error instanceof GameServiceError) {
      const status = error.code === "GAME_NOT_FOUND" ? 404 : error.code === "STALE_VERSION" ? 409 :
        error.code === "NOT_A_PLAYER" ? 403 : 400;
      return send(response, status, { error: error.code, message: error.message });
    }
    const message = error instanceof Error ? error.message : "An unexpected error occurred.";
    const badRequest = message.includes("32 KB") || message.includes("JSON object");
    return send(response, badRequest ? 400 : 500, {
      error: badRequest ? "INVALID_REQUEST" : "INTERNAL_ERROR",
      message: badRequest ? message : "An unexpected server error occurred.",
    });
  }
});


const io = new SocketIOServer(server, {
  serveClient: false, maxHttpBufferSize: 16_384, pingInterval: 25_000, pingTimeout: 20_000,
});
type RealtimeUser = NonNullable<typeof auth> extends AuthService ? ReturnType<AuthService["authenticate"]> : never;
type Ack = (result: { ok: boolean; game?: unknown; error?: { code: string; message: string } }) => void;

io.use((socket, next) => {
  if (!auth) return next(new Error("AUTH_UNAVAILABLE"));
  const authToken = socket.handshake.auth?.accessToken;
  const bearer = socket.handshake.headers.authorization ?? "";
  const headerToken = bearer.match(/^Bearer\s+(.+)$/i)?.[1];
  const token = typeof authToken === "string" ? authToken : headerToken;
  if (!token) return next(new Error("UNAUTHORIZED"));
  try { socket.data.user = auth.authenticate(token); next(); }
  catch { next(new Error("UNAUTHORIZED")); }
});

const roomFor = (id: string) => `game:${id}`;
const liveUser = (socket: Socket) => socket.data.user as RealtimeUser;
const enforceSocketRateLimit = (socket: Socket) => {
  const now = Date.now();
  const windowMs = 10_000;
  const maximumActions = 40;
  const recent = (socket.data.actionTimestamps as number[] | undefined ?? [])
    .filter((timestamp) => now - timestamp < windowMs);
  if (recent.length >= maximumActions) {
    throw new GameServiceError("RATE_LIMITED", "Too many game actions. Wait a few seconds and try again.");
  }
  recent.push(now);
  socket.data.actionTimestamps = recent;
};
const asObject = (value: unknown): Record<string, unknown> =>
  value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : {};
const readVersion = (value: unknown) => {
  const version = Number(value);
  if (!Number.isSafeInteger(version) || version < 1) throw new GameServiceError("INVALID_VERSION", "expectedVersion must be a positive integer.");
  return version;
};
const liveError = (error: unknown) => error instanceof AuthError || error instanceof GameServiceError || error instanceof ModerationError
  ? { code: error.code, message: error.message }
  : { code: "INTERNAL_ERROR", message: "The game action could not be completed." };

io.on("connection", (socket) => {
  const user = liveUser(socket);
  socket.on("game:join", async (raw: unknown, ack?: Ack) => {
    try {
      enforceSocketRateLimit(socket);
      const gameId = String(asObject(raw).gameId ?? "");
      if (!/^[a-f0-9-]{36}$/i.test(gameId)) throw new GameServiceError("INVALID_GAME_ID", "A valid gameId is required.");
      const snapshot = await games.getGame(gameId);
      if (!snapshot.players.some((player) => player.userId === user.id)) throw new GameServiceError("NOT_A_PLAYER", "Only players in this game may join its live room.");
      await socket.join(roomFor(gameId));
      socket.emit("game:state", snapshot);
      ack?.({ ok: true, game: snapshot });
    } catch (error) {
      const failure = liveError(error); socket.emit("game:error", failure); ack?.({ ok: false, error: failure });
    }
  });

  const mutate = async (raw: unknown, ack: Ack | undefined,
    operation: (gameId: string, version: number, body: Record<string, unknown>) => ReturnType<typeof games.getGame>) => {
    try {
      enforceSocketRateLimit(socket);
      const body = asObject(raw);
      const gameId = String(body.gameId ?? "");
      if (!/^[a-f0-9-]{36}$/i.test(gameId)) throw new GameServiceError("INVALID_GAME_ID", "A valid gameId is required.");
      if (!socket.rooms.has(roomFor(gameId))) throw new GameServiceError("GAME_ROOM_REQUIRED", "Join this game before sending live actions.");
      const snapshot = await operation(gameId, readVersion(body.expectedVersion), body);
      if (snapshot.phase === "completed") await processCompletedChallengeGame(snapshot.id);
      io.to(roomFor(gameId)).emit("game:state", snapshot);
      ack?.({ ok: true, game: snapshot });
    } catch (error) {
      const failure = liveError(error); socket.emit("game:error", failure); ack?.({ ok: false, error: failure });
    }
  };

  socket.on("game:move", (raw: unknown, ack?: Ack) => mutate(raw, ack, (gameId, version, body) => {
    const move = asObject(body.move);
    return games.submitMove({ gameId, userId: user.id, expectedVersion: version,
      move: { from: String(move.from ?? ""), to: String(move.to ?? ""),
        ...(typeof move.promotion === "string" ? { promotion: move.promotion as "q" | "r" | "b" | "n" } : {}) } });
  }));
  socket.on("game:draw:offer", (raw: unknown, ack?: Ack) => mutate(raw, ack,
    (gameId, version) => games.offerDraw(gameId, user.id, version)));
  socket.on("game:draw:accept", (raw: unknown, ack?: Ack) => mutate(raw, ack,
    (gameId, version) => games.acceptDraw(gameId, user.id, version)));
  socket.on("game:resign", (raw: unknown, ack?: Ack) => mutate(raw, ack,
    (gameId, version) => games.resign(gameId, user.id, version)));
  socket.on("game:draw:claim", (raw: unknown, ack?: Ack) => mutate(raw, ack,
    (gameId, version) => games.claimDraw(gameId, user.id, version)));
  socket.on("game:leave", (raw: unknown) => {
    const gameId = asObject(raw).gameId;
    if (typeof gameId === "string") void socket.leave(roomFor(gameId));
  });
});

// Export explicit test seams; production routes and authentication remain unchanged.
export { server, io, games, auth, authPool, matchmaking };

export async function closeServerForTests(): Promise<void> {
  await new Promise<void>((resolve) => io.close(() => resolve()));
  if ("close" in games && typeof games.close === "function") await games.close();
  await authPool?.end();
}

if (process.env.NODE_ENV !== "test") {
  server.listen(port, () => process.stdout.write(`Chess Underground API listening on ${port}\n`));
}
