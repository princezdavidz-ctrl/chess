import 'dart:math' as math;

import 'package:chess_interface/arbiter/flutter_arbiter.dart';
import 'package:chess_interface/chess_board_widget.dart';
import 'package:chess_interface/chess_interface_dart.dart';
import 'package:chess_interface/env.dart';
import 'package:chess_interface/extensions/piece_color.dart';
import 'package:chess_interface/models/board_theme_config.dart';
import 'package:chess_interface/providers/chess_board_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class ChessPracticeScreen extends StatefulWidget {
  const ChessPracticeScreen({super.key});

  @override
  State<ChessPracticeScreen> createState() => _ChessPracticeScreenState();
}

class _ChessPracticeScreenState extends State<ChessPracticeScreen> {
  static const _startingPosition =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  ChessBoardInterface? _game;
  int _gameRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startNewGame());
  }

  void _startNewGame() {
    if (!mounted) return;

    final provider = context.read<ChessBoardProvider>();
    provider.init(ChessBoardInterface(fen: _startingPosition));

    setState(() {
      _game = provider.game;
      _gameRevision++;
    });
  }

  void _refreshBoardAfterMove() {
    if (mounted) setState(() {});
  }

  String _gameStatus(ChessBoardInterface game) {
    if (game.isCheckmate()) {
      return game.turn == PieceColor.white
          ? 'Black wins by checkmate'
          : 'White wins by checkmate';
    }
    if (game.isStalemate()) return 'Draw by stalemate';
    if (game.isInsufficientMaterial()) return 'Draw by insufficient material';
    if (game.isThreefoldRepetition()) return 'Draw by threefold repetition';
    if (game.isFiftyMoveDraw()) return 'Draw by the fifty-move rule';
    if (game.isDraw) return 'Draw';
    if (game.isKingInCheck()) {
      return game.turn == PieceColor.white
          ? 'White is in check'
          : 'Black is in check';
    }
    return game.turn == PieceColor.white ? 'White to move' : 'Black to move';
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ChessBoardProvider>();
    final game = _game;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Practice board'),
        actions: [
          IconButton(
            tooltip: 'Restart practice',
            onPressed: _startNewGame,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: game == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  const horizontalPadding = 32.0;
                  final availableWidth = math.max(
                    0.0,
                    constraints.maxWidth - horizontalPadding,
                  );
                  final preferredSize = math.max(
                    240.0,
                    constraints.maxHeight - 150,
                  );
                  final boardSize = math
                      .min(availableWidth, preferredSize)
                      .clamp(0.0, 640.0)
                      .toDouble();

                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _buildPlayerLabels(),
                        const SizedBox(height: 12),
                        ChessBoardWidget(
                          key: ValueKey('practice-$_gameRevision'),
                          game: game,
                          arbiter: FlutterArbiter(context: context),
                          playAs: PieceColor.white,
                          rotateBoard: true,
                          boardSize: boardSize,
                          onMove: (_, __) => _refreshBoardAfterMove(),
                          config: BoardThemeConfig(
                            boardColor: const Color(0xFFB98B45),
                            materialVariety: materialsResources.keys.first,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildPlayerLabels(showWhiteAtBottom: true),
                        const SizedBox(height: 18),
                        Text(
                          _gameStatus(game),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _startNewGame,
                          icon: const Icon(Icons.restart_alt),
                          label: const Text('New practice game'),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'This board is a local practice preview. Online matches will use server-validated moves and server-controlled clocks.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildPlayerLabels({bool showWhiteAtBottom = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          showWhiteAtBottom ? 'WHITE' : 'BLACK',
          style: const TextStyle(letterSpacing: 2),
        ),
        Text(
          showWhiteAtBottom
              ? 'Board orientation: White at bottom'
              : 'LOCAL PRACTICE',
          style: const TextStyle(color: Colors.white54),
        ),
      ],
    );
  }
}
