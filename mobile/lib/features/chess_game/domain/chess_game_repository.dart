import 'chess_move_intent.dart';
import 'chess_position.dart';

abstract interface class ChessGameRepository {
  Future<ChessPosition> fetchPosition(String matchId);

  /// Sends a move intent. The returned position must come from the server;
  /// clients must never locally decide the official result.
  Future<ChessPosition> submitMove({
    required String matchId,
    required int expectedVersion,
    required ChessMoveIntent move,
  });
}
