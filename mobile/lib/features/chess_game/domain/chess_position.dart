import 'chess_color.dart';

class ChessPosition {
  const ChessPosition({
    required this.fen,
    required this.activeColor,
    required this.moveNumber,
    required this.version,
  });

  final String fen;
  final ChessColor activeColor;
  final int moveNumber;

  /// Monotonically increasing server version used to reject stale move intents.
  final int version;

  bool get isWhiteToMove => activeColor == ChessColor.white;
}
