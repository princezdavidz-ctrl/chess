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
  ChessBoardInterface? _game;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startPractice());
  }

  void _startPractice() {
    final provider = context.read<ChessBoardProvider>();
    provider.init(
      ChessBoardInterface(
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      ),
    );
    setState(() => _game = provider.game);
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
            onPressed: _startPractice,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child:
            game == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                  builder: (context, constraints) {
                    final boardSize = math
                        .min(constraints.maxWidth, constraints.maxHeight - 150)
                        .clamp(240.0, 640.0);
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('BLACK', style: TextStyle(letterSpacing: 2)),
                              Text(
                                'LOCAL PRACTICE',
                                style: TextStyle(color: Colors.white54),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ChessBoardWidget(
                            game: game,
                            arbiter: FlutterArbiter(context: context),
                            playAs: PieceColor.white,
                            rotateBoard: true,
                            boardSize: boardSize,
                            onMove: (from, to) => setState(() {}),
                            config: BoardThemeConfig(
                              boardColor: const Color(0xFFB98B45),
                              materialVariety: materialsResources.keys.first,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('WHITE', style: TextStyle(letterSpacing: 2)),
                              Text(
                                'Board orientation: White at bottom',
                                style: TextStyle(color: Colors.white54),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Text(
                            game.isCheckmate()
                                ? 'Checkmate'
                                : game.isStalemate()
                                ? 'Draw by stalemate'
                                : game.isKingInCheck()
                                ? 'Check'
                                : 'Your move',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _startPractice,
                            icon: const Icon(Icons.restart_alt),
                            label: const Text('New practice game'),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'This board is a local practice preview. Online matches will use server-validated moves and server-controlled clocks.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
      ),
    );
  }
}
