import { createHash, randomBytes, randomUUID } from "node:crypto";
import { Pool, type PoolClient } from "pg";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";

export interface AuthUser {
  id: string;
  email: string;
  username: string;
  displayName: string;
}
export interface AuthTokens {
  accessToken: string;
  refreshToken: string;
  tokenType: "Bearer";
  expiresIn: number;
  user: AuthUser;
}
interface UserRow { id: string; email_normalized: string; username_normalized: string; display_name: string | null; password_hash: string; is_active: boolean; }
const hashToken = (token: string) => createHash("sha256").update(token).digest("hex");
const normalizeEmail = (email: string) => email.trim().toLowerCase();
const normalizeUsername = (username: string) => username.trim().toLowerCase();

export class AuthError extends Error {
  constructor(public readonly code: string, message: string) { super(message); this.name = "AuthError"; }
}

export class AuthService {
  constructor(
    private readonly pool: Pool,
    private readonly accessSecret: string,
    private readonly accessTtlSeconds = 900,
    private readonly refreshTtlDays = 30,
  ) {
    if (accessSecret.length < 32) throw new Error("AUTH_ACCESS_SECRET must contain at least 32 characters.");
  }

  async register(input: { email: string; username: string; password: string; displayName?: string }): Promise<AuthTokens> {
    const email = normalizeEmail(input.email ?? "");
    const username = normalizeUsername(input.username ?? "");
    const password = input.password ?? "";
    const displayName = (input.displayName ?? input.username ?? "").trim().slice(0, 80);
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
      throw new AuthError("INVALID_EMAIL", "Enter a valid email address.");
    }
    if (!/^[a-z0-9_]{3,24}$/.test(username)) {
      throw new AuthError("INVALID_USERNAME", "Username must be 3–24 characters using letters, numbers or underscores.");
    }
    if (password.length < 10 || password.length > 72) {
      throw new AuthError("INVALID_PASSWORD", "Password must contain 10–72 characters.");
    }
    if (!displayName) throw new AuthError("INVALID_DISPLAY_NAME", "Display name is required.");
    const passwordHash = await bcrypt.hash(password, 12);
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const inserted = await client.query<UserRow>(
        `INSERT INTO app_users (email,username,email_normalized,username_normalized,password_hash,display_name)
         VALUES ($1,$2,$1,$2,$3,$4)
         RETURNING id,email_normalized,username_normalized,display_name,password_hash,is_active`,
        [email, username, passwordHash, displayName],
      );
      const user = inserted.rows[0];
      const tokens = await this.issueTokens(client, user);
      await client.query("COMMIT");
      return tokens;
    } catch (error) {
      await client.query("ROLLBACK");
      if ((error as { code?: string }).code === "23505") {
        throw new AuthError("ACCOUNT_EXISTS", "That email or username is already registered.");
      }
      throw error;
    } finally { client.release(); }
  }

  async login(identifier: string, password: string): Promise<AuthTokens> {
    const key = identifier.trim().toLowerCase();
    const result = await this.pool.query<UserRow>(
      `SELECT id,email_normalized,username_normalized,display_name,password_hash,is_active
       FROM app_users WHERE email_normalized=$1 OR username_normalized=$1 LIMIT 1`, [key],
    );
    const user = result.rows[0];
    if (!user || !user.is_active || !user.password_hash || !(await bcrypt.compare(password, user.password_hash))) {
      throw new AuthError("INVALID_CREDENTIALS", "Email/username or password is incorrect.");
    }
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const tokens = await this.issueTokens(client, user);
      await client.query("COMMIT");
      return tokens;
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async refresh(refreshToken: string): Promise<AuthTokens> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const found = await client.query<UserRow & { session_id: string; expires_at: Date; revoked_at: Date | null }>(
        `SELECT u.id,u.email_normalized,u.username_normalized,u.display_name,u.password_hash,u.is_active,
                s.id AS session_id,s.expires_at,s.revoked_at
         FROM auth_refresh_sessions s JOIN app_users u ON u.id=s.user_id
         WHERE s.token_hash=$1 FOR UPDATE OF s`, [hashToken(refreshToken)],
      );
      const row = found.rows[0];
      if (!row || row.revoked_at || row.expires_at.getTime() <= Date.now() || !row.is_active) {
        throw new AuthError("INVALID_REFRESH_TOKEN", "Refresh token is invalid or expired. Sign in again.");
      }
      await client.query("UPDATE auth_refresh_sessions SET revoked_at=now(),last_used_at=now() WHERE id=$1", [row.session_id]);
      const tokens = await this.issueTokens(client, row);
      await client.query("UPDATE auth_refresh_sessions SET replaced_by=(SELECT id FROM auth_refresh_sessions WHERE token_hash=$1) WHERE id=$2",
        [hashToken(tokens.refreshToken), row.session_id]);
      await client.query("COMMIT");
      return tokens;
    } catch (error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async logout(refreshToken: string): Promise<void> {
    await this.pool.query(
      "UPDATE auth_refresh_sessions SET revoked_at=COALESCE(revoked_at,now()),last_used_at=now() WHERE token_hash=$1",
      [hashToken(refreshToken)],
    );
  }

  authenticate(accessToken: string): AuthUser {
    try {
      const payload = jwt.verify(accessToken, this.accessSecret, { algorithms: ["HS256"] }) as jwt.JwtPayload;
      if (typeof payload.sub !== "string" || typeof payload.email !== "string" ||
          typeof payload.username !== "string" || typeof payload.displayName !== "string") {
        throw new Error("Invalid access token claims.");
      }
      return { id: payload.sub, email: payload.email, username: payload.username, displayName: payload.displayName };
    } catch { throw new AuthError("UNAUTHORIZED", "A valid access token is required."); }
  }

  async getProfile(userId: string): Promise<AuthUser> {
    const result = await this.pool.query<{ id: string; email_normalized: string; username_normalized: string; display_name: string }>(
      "SELECT id,email_normalized,username_normalized,display_name FROM app_users WHERE id=$1 AND is_active=true",
      [userId],
    );
    const user = result.rows[0];
    if (!user) throw new AuthError("USER_NOT_FOUND", "Player account was not found.");
    return { id: user.id, email: user.email_normalized, username: user.username_normalized, displayName: user.display_name };
  }

  private async issueTokens(client: PoolClient, row: UserRow): Promise<AuthTokens> {
    const user: AuthUser = {
      id: row.id, email: row.email_normalized, username: row.username_normalized,
      displayName: row.display_name ?? row.username_normalized,
    };
    const accessToken = jwt.sign({
      email: user.email, username: user.username, displayName: user.displayName,
    }, this.accessSecret, { algorithm: "HS256", subject: user.id, expiresIn: this.accessTtlSeconds, jwtid: randomUUID() });
    const refreshToken = randomBytes(48).toString("base64url");
    const sessionId = randomUUID();
    const expiresAt = new Date(Date.now() + this.refreshTtlDays * 86_400_000);
    await client.query(
      "INSERT INTO auth_refresh_sessions (id,user_id,token_hash,expires_at) VALUES ($1,$2,$3,$4)",
      [sessionId, user.id, hashToken(refreshToken), expiresAt],
    );
    return { accessToken, refreshToken, tokenType: "Bearer", expiresIn: this.accessTtlSeconds, user };
  }
}
