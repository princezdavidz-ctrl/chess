import test from "node:test";
import assert from "node:assert/strict";
import { ChessJsAdapter } from "../src/modules/chess/engine/chess-js.adapter";

test("supports kingside castling and records the special move", () => {
  const chess = new ChessJsAdapter("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1");
  const move = chess.makeMove({ from: "e1", to: "g1" });
  assert.equal(move.san, "O-O");
  assert.ok(move.flags.includes("k"));
  assert.equal(chess.fen().split(" ")[0], "r3k2r/8/8/8/8/8/8/R4RK1");
});

test("supports en passant capture and records the captured pawn", () => {
  const chess = new ChessJsAdapter("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2");
  const move = chess.makeMove({ from: "e5", to: "d6" });
  assert.equal(move.san, "exd6");
  assert.equal(move.captured, "p");
  assert.ok(move.flags.includes("e"));
  assert.equal(chess.fen().split(" ")[0], "4k3/8/3P4/8/8/8/8/4K3");
});

test("supports explicit knight promotion", () => {
  const chess = new ChessJsAdapter("4k3/P7/8/8/8/8/8/4K3 w - - 0 1");
  const move = chess.makeMove({ from: "a7", to: "a8", promotion: "n" });
  assert.equal(move.promotion, "n");
  assert.equal(move.san, "a8=N");
  assert.equal(chess.fen().split(" ")[0], "N3k3/8/8/8/8/8/8/4K3");
});

test("rejects promotion moves that omit the promotion piece", () => {
  const chess = new ChessJsAdapter("4k3/P7/8/8/8/8/8/4K3 w - - 0 1");
  assert.throws(() => chess.makeMove({ from: "a7", to: "a8" }));
  assert.equal(chess.fen().split(" ")[0], "4k3/P7/8/8/8/8/8/4K3");
});
