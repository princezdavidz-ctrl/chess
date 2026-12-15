import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';
import '../../ratings/presentation/match_replay_screen.dart';

class MatchResultScreen extends StatelessWidget {
  const MatchResultScreen({
    super.key,
    required this.gameId,
    required this.game,
    required this.currentUserId,
  });

  final String gameId;
  final Map<String, dynamic> game;
  final String? currentUserId;

  @override
  Widget build(BuildContext context) {
    final result = game['result'] is Map
        ? Map<String, dynamic>.from(game['result'] as Map)
        : <String, dynamic>{};
    final players = (game['players'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((player) => Map<String, dynamic>.from(player))
        .toList();
    final winnerId = (result['winnerUserId'] ??
            result['winnerId'] ??
            game['winnerUserId'])
        ?.toString();
    final isDraw = result['outcome']?.toString().toLowerCase() == 'draw' ||
        result['outcome']?.toString().toLowerCase() == 'drawn';
    final won = winnerId != null && winnerId == currentUserId;
    final lost = winnerId != null && currentUserId != null && !won;
    final title = isDraw
        ? 'A hard-fought draw'
        : won
            ? 'Victory is yours'
            : lost
                ? 'Match complete'
                : 'Match completed';
    final subtitle = isDraw
        ? 'Neither player takes the win. Your draw result has been recorded.'
        : won
            ? 'Congratulations. You outplayed your opponent.'
            : lost
                ? 'Good game. Review the moves and prepare for your next match.'
                : 'The final result has been recorded.';
    final opponent = players.firstWhere(
      (player) => player['userId']?.toString() != currentUserId,
      orElse: () => <String, dynamic>{},
    );
    final opponentName = opponent['displayName']?.toString() ??
        opponent['username']?.toString() ??
        'Opponent';
    final reason = (result['reason'] ?? game['completionReason'])?.toString();

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Match result'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF3B2D19), Color(0xFF1A1D24), Color(0xFF11151C)],
                      ),
                      border: Border.all(color: UndergroundColors.gold.withValues(alpha: .55)),
                    ),
                    child: Column(
                      children: [
                        const UndergroundMark(size: 82, withGlow: true),
                        const SizedBox(height: 22),
                        Icon(
                          isDraw
                              ? Icons.handshake_rounded
                              : won
                                  ? Icons.emoji_events_rounded
                                  : Icons.sports_score_rounded,
                          size: 48,
                          color: UndergroundColors.goldBright,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          title.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: UndergroundColors.ivory,
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: UndergroundColors.muted,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: UndergroundColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'FINAL RESULT',
                          style: TextStyle(
                            color: UndergroundColors.gold,
                            fontWeight: FontWeight.w900,
                            fontSize: 10,
                            letterSpacing: 1.7,
                          ),
                        ),
                        const SizedBox(height: 13),
                        Row(
                          children: [
                            Expanded(
                              child: _PlayerResult(
                                label: won ? 'YOU · WINNER' : 'YOU',
                                name: 'Your side',
                                icon: Icons.person_rounded,
                                highlighted: won,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                'VS',
                                style: TextStyle(
                                  color: UndergroundColors.gold,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            Expanded(
                              child: _PlayerResult(
                                label: isDraw ? 'DRAW' : 'OPPONENT',
                                name: opponentName,
                                icon: Icons.person_outline_rounded,
                                highlighted: lost,
                              ),
                            ),
                          ],
                        ),
                        if (reason != null && reason.isNotEmpty) ...[
                          const SizedBox(height: 15),
                          Text(
                            reason.replaceAll('_', ' ').toUpperCase(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: UndergroundColors.muted,
                              fontSize: 10,
                              letterSpacing: .8,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MatchReplayScreen(gameId: gameId),
                        ),
                      );
                    },
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('VIEW MATCH REPLAY'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('RETURN TO ARENA'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Match result and rating updates are recorded by the game server. Wallet settlement uses simulated credits in this development build.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: UndergroundColors.muted,
                      fontSize: 10,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerResult extends StatelessWidget {
  const _PlayerResult({
    required this.label,
    required this.name,
    required this.icon,
    required this.highlighted,
  });

  final String label;
  final String name;
  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
      decoration: BoxDecoration(
        color: highlighted
            ? UndergroundColors.gold.withValues(alpha: .10)
            : Colors.white.withValues(alpha: .025),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: highlighted ? UndergroundColors.gold.withValues(alpha: .5) : Colors.white10,
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            color: highlighted ? UndergroundColors.goldBright : UndergroundColors.muted,
            size: 25,
          ),
          const SizedBox(height: 7),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: highlighted ? UndergroundColors.goldBright : UndergroundColors.muted,
              fontSize: 8,
              fontWeight: FontWeight.w900,
              letterSpacing: .6,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: UndergroundColors.ivory,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
