import '../domain/chess_color.dart';

enum BoardOrientation { whiteAtBottom, blackAtBottom }

extension PlayerBoardOrientation on ChessColor {
  BoardOrientation get boardOrientation => this == ChessColor.white
      ? BoardOrientation.whiteAtBottom
      : BoardOrientation.blackAtBottom;
}
