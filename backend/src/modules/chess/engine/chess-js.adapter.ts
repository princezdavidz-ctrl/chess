import { Chess, type Move, type PieceSymbol, type Square } from "chess.js";
import type {
  ChessMoveInput,
  ChessMoveRecord,
  ChessPositionStatus,
  PromotionPiece,
  ChessRulesEngine,
} from "../domain/chess-rules-engine";

function isPromotionPiece(piece: PieceSymbol): piece is PromotionPiece {
  return piece === "q" || piece === "r" || piece === "b" || piece === "n";
}

function toRecord(move: Move): ChessMoveRecord {
  return {
    color: move.color,
    from: move.from,
    to: move.to,
    san: move.san,
    lan: move.lan,
    piece: move.piece,
    ...(move.captured ? { captured: move.captured } : {}),
    ...(move.promotion && isPromotionPiece(move.promotion)
      ? { promotion: move.promotion }
      : {}),
    flags: move.flags,
  };
}

function repetitionKey(fen: string): string {
  // FEN fields 1-4 capture placement, side to move, castling rights and EP.
  return fen.trim().split(/\s+/).slice(0, 4).join(" ");
}

/**
 * Package adapter. The adapter deliberately separates claimable draws from
 * automatic endings; chess.js convenience isGameOver() includes claimable
 * draw conditions and must not be used as the competition adjudicator.
 */
export class ChessJsAdapter implements ChessRulesEngine {
  private game: Chess;
  private positionKeys: string[];

  constructor(fen?: string) {
    this.game = fen ? new Chess(fen) : new Chess();
    this.positionKeys = [repetitionKey(this.game.fen())];
  }

  fen(): string {
    return this.game.fen();
  }

  load(fen: string): void {
    this.game.load(fen);
    this.positionKeys = [repetitionKey(this.game.fen())];
  }

  legalMoves(square?: string): ChessMoveRecord[] {
    const options = square
      ? { verbose: true as const, square: square as Square }
      : { verbose: true as const };
    return this.game.moves(options).map(toRecord);
  }

  makeMove(input: ChessMoveInput): ChessMoveRecord {
    const move = this.game.move({
      from: input.from,
      to: input.to,
      ...(input.promotion ? { promotion: input.promotion } : {}),
    });
    this.positionKeys.push(repetitionKey(this.game.fen()));
    return toRecord(move);
  }

  undo(): ChessMoveRecord | null {
    const move = this.game.undo();
    if (!move) return null;
    this.positionKeys.pop();
    return toRecord(move);
  }

  status(): ChessPositionStatus {
    const checkmate = this.game.isCheckmate();
    const stalemate = this.game.isStalemate();
    const insufficientMaterial = this.game.isInsufficientMaterial();
    const threefoldClaimAvailable = this.game.isThreefoldRepetition();
    const halfmoveClock = Number(this.game.fen().split(/\s+/)[4] ?? "0");
    const fiftyMoveClaimAvailable = halfmoveClock >= 100;
    const fivefoldRepetitionAutomatic =
      this.positionKeys.filter((key) => key === repetitionKey(this.game.fen())).length >= 5;
    const seventyFiveMoveAutomatic = halfmoveClock >= 150;
    const automaticDraw =
      stalemate ||
      insufficientMaterial ||
      fivefoldRepetitionAutomatic ||
      seventyFiveMoveAutomatic;

    return {
      turn: this.game.turn(),
      inCheck: this.game.isCheck(),
      checkmate,
      stalemate,
      insufficientMaterial,
      threefoldClaimAvailable,
      fiftyMoveClaimAvailable,
      fivefoldRepetitionAutomatic,
      seventyFiveMoveAutomatic,
      automaticDraw,
      gameOver: checkmate || automaticDraw,
      fen: this.game.fen(),
    };
  }

  history(): ChessMoveRecord[] {
    return this.game.history({ verbose: true }).map(toRecord);
  }

  pgn(): string {
    return this.game.pgn();
  }
}
