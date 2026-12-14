export type ChessColor = "w" | "b";
export type PromotionPiece = "q" | "r" | "b" | "n";

export interface ChessMoveInput {
  from: string;
  to: string;
  promotion?: PromotionPiece;
}

export interface ChessMoveRecord {
  color: ChessColor;
  from: string;
  to: string;
  san: string;
  lan: string;
  piece: string;
  captured?: string;
  promotion?: PromotionPiece;
  flags: string;
}

export interface ChessPositionStatus {
  turn: ChessColor;
  inCheck: boolean;
  checkmate: boolean;
  stalemate: boolean;
  insufficientMaterial: boolean;
  threefoldClaimAvailable: boolean;
  fiftyMoveClaimAvailable: boolean;
  fivefoldRepetitionAutomatic: boolean;
  seventyFiveMoveAutomatic: boolean;
  automaticDraw: boolean;
  gameOver: boolean;
  fen: string;
}

export interface ChessRulesEngine {
  fen(): string;
  load(fen: string): void;
  legalMoves(square?: string): ChessMoveRecord[];
  makeMove(input: ChessMoveInput): ChessMoveRecord;
  undo(): ChessMoveRecord | null;
  status(): ChessPositionStatus;
  history(): ChessMoveRecord[];
  pgn(): string;
}
