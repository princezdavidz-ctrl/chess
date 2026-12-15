import 'package:chess_interface/arbiter/flutter_arbiter.dart';
import 'package:chess_interface/chess_board_widget.dart';
import 'package:chess_interface/chess_interface_dart.dart';
import 'package:chess_interface/env.dart';
import 'package:chess_interface/models/board_theme_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/underground_theme.dart';
import '../../marketplace/data/marketplace_api.dart';

class MatchReplayScreen extends StatefulWidget {
  const MatchReplayScreen({super.key, required this.gameId});
  final String gameId;

  @override
  State<MatchReplayScreen> createState() => _MatchReplayScreenState();
}

class _MatchReplayScreenState extends State<MatchReplayScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  late Future<Map<String, dynamic>> _replay;
  int _ply = 0;

  @override
  void initState() {
    super.initState();
    _replay = _api.matchReplay(widget.gameId);
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _openCase({required bool dispute}) async {
    final detailsController = TextEditingController();
    final categories =
        dispute
            ? <String, String>{
              'result_error': 'Result error',
              'clock_issue': 'Clock issue',
              'disconnect': 'Disconnection',
              'conduct': 'Player conduct',
              'other': 'Other',
            }
            : <String, String>{
              'suspected_engine_use': 'Suspected engine use',
              'collusion': 'Collusion',
              'abusive_behavior': 'Abusive behaviour',
              'stalling': 'Stalling',
              'other': 'Other',
            };
    var category = categories.keys.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: Text(
                    dispute ? 'Dispute this result' : 'Report this match',
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DropdownButtonFormField<String>(
                          value: category,
                          decoration: const InputDecoration(
                            labelText: 'Reason',
                          ),
                          items:
                              categories.entries
                                  .map(
                                    (entry) => DropdownMenuItem(
                                      value: entry.key,
                                      child: Text(entry.value),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null)
                              setDialogState(() => category = value);
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: detailsController,
                          minLines: 3,
                          maxLines: 5,
                          maxLength: 2000,
                          decoration: const InputDecoration(
                            labelText: 'Explain what happened',
                            hintText:
                                'Include specific moves, events or details.',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (detailsController.text.trim().length < 10) return;
                        Navigator.pop(dialogContext, true);
                      },
                      child: Text(dispute ? 'Submit dispute' : 'Submit report'),
                    ),
                  ],
                ),
          ),
    );
    if (confirmed == true) {
      try {
        if (dispute) {
          await _api.disputeGame(
            widget.gameId,
            category,
            detailsController.text.trim(),
          );
        } else {
          await _api.reportGame(
            widget.gameId,
            category,
            detailsController.text.trim(),
          );
        }
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                dispute
                    ? 'Dispute submitted for review.'
                    : 'Report submitted for review.',
              ),
            ),
          );
      } catch (error) {
        if (mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
    detailsController.dispose();
  }

  void _step(int next, int total) {
    setState(() => _ply = next.clamp(0, total).toInt());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Match replay'),
        actions: [
          IconButton(
            tooltip: 'Copy PGN',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              final replay = await _replay;
              await Clipboard.setData(
                ClipboardData(text: replay['pgn'].toString()),
              );
              if (mounted)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('PGN copied to clipboard')),
                );
            },
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _replay,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  snapshot.error.toString(),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator(color: UndergroundColors.gold));
          final data = snapshot.data!;
          final moves =
              (data['moves'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>();
          final players = data['players'] as Map<String, dynamic>? ?? {};
          final white = players['white'] as Map<String, dynamic>? ?? {};
          final black = players['black'] as Map<String, dynamic>? ?? {};
          final total = moves.length;
          final fen =
              _ply == 0
                  ? data['initialFen'].toString()
                  : moves[_ply - 1]['fen'].toString();
          final currentMove = _ply == 0 ? null : moves[_ply - 1];
          final moveText =
              currentMove == null
                  ? 'Starting position'
                  : '${((_ply - 1) ~/ 2) + 1}${currentMove['color'] == 'w' ? '.' : '...'} ${currentMove['san']}';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Text(
                        '${white['displayName'] ?? 'White'}  vs  ${black['displayName'] ?? 'Black'}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${data['result']} · ${data['reason']}',
                        style: const TextStyle(color: UndergroundColors.goldBright, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${data['initialTimeMs'] ~/ 60000} min + ${data['incrementMs'] ~/ 1000}s',
                        style: const TextStyle(color: UndergroundColors.muted),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: ChessBoardWidget(
                  key: ValueKey('replay-$_ply-$fen'),
                  game: ChessBoardInterface(fen: fen),
                  arbiter: FlutterArbiter(context: context),
                  playAs: PieceColor.white,
                  rotateBoard: false,
                  boardSize: (MediaQuery.sizeOf(context).width - 32).clamp(
                    260.0,
                    560.0,
                  ),
                  onMove: (_, __) {},
                  config: BoardThemeConfig(
                    boardColor: UndergroundColors.gold,
                    materialVariety: materialsResources.keys.first,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  moveText,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Slider(
                value: _ply.toDouble(),
                min: 0,
                max: total == 0 ? 1 : total.toDouble(),
                divisions: total == 0 ? null : total,
                onChanged:
                    total == 0 ? null : (value) => _step(value.round(), total),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: _ply == 0 ? null : () => _step(0, total),
                    icon: const Icon(Icons.first_page),
                    tooltip: 'Start',
                  ),
                  IconButton(
                    onPressed: _ply == 0 ? null : () => _step(_ply - 1, total),
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Previous move',
                  ),
                  Expanded(child: Center(child: Text('Ply $_ply / $total'))),
                  IconButton(
                    onPressed:
                        _ply == total ? null : () => _step(_ply + 1, total),
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Next move',
                  ),
                  IconButton(
                    onPressed: _ply == total ? null : () => _step(total, total),
                    icon: const Icon(Icons.last_page),
                    tooltip: 'Final position',
                  ),
                ],
              ),
              const Divider(height: 28),
              const Text(
                'Move list',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var index = 0; index < moves.length; index++)
                    ActionChip(
                      label: Text('${index + 1}. ${moves[index]['san']}'),
                      backgroundColor:
                          _ply == index + 1
                              ? UndergroundColors.goldDeep
                              : UndergroundColors.surfaceRaised,
                      onPressed: () => _step(index + 1, total),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Match integrity',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Reports are reviewed by a human moderator. A report does not automatically penalise either player.',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _openCase(dispute: true),
                        icon: const Icon(Icons.gavel_outlined),
                        label: const Text('Dispute result'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _openCase(dispute: false),
                        icon: const Icon(Icons.flag_outlined),
                        label: const Text('Report match'),
                      ),
                    ],
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: data['pgn'].toString()),
                  );
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('PGN copied to clipboard')),
                    );
                },
                icon: const Icon(Icons.file_copy_outlined),
                label: const Text('Copy PGN export'),
              ),
            ],
          );
        },
      ),
    );
  }
}
