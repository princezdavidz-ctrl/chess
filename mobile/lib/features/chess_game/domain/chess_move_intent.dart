enum PromotionPiece { queen, rook, bishop, knight }

class ChessMoveIntent {
  const ChessMoveIntent({
    required this.from,
    required this.to,
    this.promotion,
  });

  final String from;
  final String to;
  final PromotionPiece? promotion;

  Map<String, Object?> toJson() => {
        'from': from,
        'to': to,
        if (promotion != null)
          'promotion': switch (promotion!) {
            PromotionPiece.queen => 'q',
            PromotionPiece.rook => 'r',
            PromotionPiece.bishop => 'b',
            PromotionPiece.knight => 'n',
          },
      };
}
