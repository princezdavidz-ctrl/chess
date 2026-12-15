import 'dart:async';
import '../../../core/theme/underground_theme.dart';
import 'dart:convert';
import 'dart:math' as math;

import 'package:chess_interface/arbiter/flutter_arbiter.dart';
import 'package:chess_interface/chess_board_widget.dart';
import 'package:chess_interface/chess_interface_dart.dart';
import 'package:chess_interface/env.dart';
import 'package:chess_interface/extensions/piece_color.dart';
import 'package:chess_interface/models/board_theme_config.dart';
import 'package:chess_interface/providers/chess_board_provider.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

enum _PracticeDifficulty { beginner, intermediate, advanced }

extension on _PracticeDifficulty {
  String get apiValue => name;
  String get label => switch (this) {
        _PracticeDifficulty.beginner => 'Beginner',
        _PracticeDifficulty.intermediate => 'Intermediate',
        _PracticeDifficulty.advanced => 'Advanced',
      };
}

class ChessPracticeScreen extends StatefulWidget {
  const ChessPracticeScreen({super.key});

  @override
  State<ChessPracticeScreen> createState() => _ChessPracticeScreenState();
}

class _ChessPracticeScreenState extends State<ChessPracticeScreen> {
  static const _baseUrl = String.fromEnvironment(
    'CHESS_API_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );
  static const _initialFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  final http.Client _client = http.Client();
  ChessBoardInterface? _game;
  _PracticeDifficulty _difficulty = _PracticeDifficulty.beginner;
  bool _engineThinking = false;
  String? _error;
  String? _lastEngineMove;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startPractice());
  }

  void _startPractice() {
    if (!mounted) return;
    final provider = context.read<ChessBoardProvider>();
    final game = ChessBoardInterface(fen: _initialFen);
    provider.init(game);
    setState(() {
      _game = provider.game;
      _engineThinking = false;
      _error = null;
      _lastEngineMove = null;
      _revision++;
    });
  }

  Future<void> _onHumanMove() async {
    if (_engineThinking || !mounted) return;
    // chess_interface updates its local board before notifying onMove.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (!mounted) return;
    final game = context.read<ChessBoardProvider>().game;
    if (game.isCheckmate() || game.isStalemate() || game.isDraw) {
      setState(() {});
      return;
    }
    if (game.turn != PieceColor.black) {
      setState(() {});
      return;
    }
    await _requestEngineMove(game.toFEN());
  }

  Future<void> _requestEngineMove(String fen) async {
    setState(() {
      _engineThinking = true;
      _error = null;
    });
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/practice/engine-move'),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'fen': fen,
              'difficulty': _difficulty.apiValue,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded['message']?.toString() ?? 'The computer could not find a move.');
      }
      final nextFen = decoded['fen'];
      final move = decoded['move'];
      if (nextFen is! String || move is! Map) {
        throw Exception('The computer returned an invalid move response.');
      }
      if (!mounted) return;
      final provider = context.read<ChessBoardProvider>();
      final nextGame = ChessBoardInterface(fen: nextFen);
      provider.init(nextGame);
      setState(() {
        _game = provider.game;
        _lastEngineMove = move['san']?.toString() ?? '${move['from']}-${move['to']}';
        _revision++;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _engineThinking = false);
    }
  }

  String _status(ChessBoardInterface game) {
    if (game.isCheckmate()) return 'Checkmate';
    if (game.isStalemate()) return 'Draw by stalemate';
    if (game.isInsufficientMaterial()) return 'Draw by insufficient material';
    if (game.isThreefoldRepetition()) return 'Threefold repetition';
    if (game.isFiftyMoveDraw()) return 'Fifty-move draw';
    if (game.isKingInCheck()) return game.turn == PieceColor.white ? 'Your king is in check' : 'Computer is in check';
    return game.turn == PieceColor.white ? 'Your move' : 'Computer to move';
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ChessBoardProvider>();
    final game = _game;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Computer practice'),
        actions: [
          IconButton(
            tooltip: 'Restart practice',
            onPressed: _startPractice,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: game == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final boardSize = math
                      .min(constraints.maxWidth, constraints.maxHeight - 210)
                      .clamp(240.0, 640.0);
                  final finished = game.isCheckmate() ||
                      game.isStalemate() ||
                      game.isInsufficientMaterial() ||
                      game.isThreefoldRepetition() ||
                      game.isFiftyMoveDraw() ||
                      game.isDraw;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('COMPUTER', style: TextStyle(letterSpacing: 2)),
                            DropdownButton<_PracticeDifficulty>(
                              value: _difficulty,
                              onChanged: _engineThinking || game.history.isNotEmpty
                                  ? null
                                  : (value) {
                                      if (value != null) setState(() => _difficulty = value);
                                    },
                              items: _PracticeDifficulty.values
                                  .map((value) => DropdownMenuItem(
                                        value: value,
                                        child: Text(value.label),
                                      ))
                                  .toList(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ChessBoardWidget(
                          key: ValueKey('practice-$_revision'),
                          game: game,
                          arbiter: FlutterArbiter(context: context),
                          playAs: PieceColor.white,
                          rotateBoard: true,
                          boardSize: boardSize,
                          onMove: (from, to) => _onHumanMove(),
                          config: BoardThemeConfig(
                            boardColor: const UndergroundColors.gold,
                            materialVariety: materialsResources.keys.first,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('YOU · WHITE', style: TextStyle(letterSpacing: 2)),
                            Text('White at bottom', style: TextStyle(color: Colors.white54)),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_engineThinking) ...[
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 10),
                              const Text('Computer is thinking…'),
                            ] else
                              Text(_status(game), style: Theme.of(context).textTheme.titleMedium),
                          ],
                        ),
                        if (_lastEngineMove != null) ...[
                          const SizedBox(height: 6),
                          Text('Computer played $_lastEngineMove', style: const TextStyle(color: Colors.white60)),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orangeAccent)),
                          TextButton(
                            onPressed: game.turn == PieceColor.black && !_engineThinking
                                ? () => _requestEngineMove(game.toFEN())
                                : null,
                            child: const Text('Retry computer move'),
                          ),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _engineThinking ? null : _startPractice,
                          icon: const Icon(Icons.restart_alt),
                          label: Text(finished ? 'Play again' : 'New game'),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Practice games are free, unranked and separate from human challenges and tournaments.',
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
}
