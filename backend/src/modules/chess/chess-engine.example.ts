import { ChessJsAdapter } from "./engine/chess-js.adapter";

const engine = new ChessJsAdapter();
const acceptedMove = engine.makeMove({ from: "e2", to: "e4" });

process.stdout.write(
  JSON.stringify(
    { acceptedMove, fen: engine.fen(), status: engine.status() },
    null,
    2,
  ) + "\n",
);
