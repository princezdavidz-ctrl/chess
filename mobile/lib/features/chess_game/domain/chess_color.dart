enum ChessColor { white, black }

extension ChessColorCode on ChessColor {
  String get fenCode => this == ChessColor.white ? 'w' : 'b';
  ChessColor get opposite =>
      this == ChessColor.white ? ChessColor.black : ChessColor.white;
}
