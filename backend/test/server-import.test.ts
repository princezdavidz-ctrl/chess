import test from "node:test";
import assert from "node:assert/strict";

test("server module can be imported without binding a network port", async () => {
  const previousNodeEnv = process.env.NODE_ENV;
  const previousDatabaseUrl = process.env.DATABASE_URL;
  const previousAuthSecret = process.env.AUTH_ACCESS_SECRET;

  process.env.NODE_ENV = "test";
  delete process.env.DATABASE_URL;
  delete process.env.AUTH_ACCESS_SECRET;

  try {
    const { server, io } = await import("../src/server");
    assert.equal(server.listening, false);
    assert.ok(io);
  } finally {
    if (previousNodeEnv === undefined) delete process.env.NODE_ENV;
    else process.env.NODE_ENV = previousNodeEnv;
    if (previousDatabaseUrl === undefined) delete process.env.DATABASE_URL;
    else process.env.DATABASE_URL = previousDatabaseUrl;
    if (previousAuthSecret === undefined) delete process.env.AUTH_ACCESS_SECRET;
    else process.env.AUTH_ACCESS_SECRET = previousAuthSecret;
  }
});
