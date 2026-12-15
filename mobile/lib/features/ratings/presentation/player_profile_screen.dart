import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';
import '../../marketplace/data/marketplace_api.dart';

class PlayerProfileScreen extends StatefulWidget {
  const PlayerProfileScreen({super.key, required this.playerId});
  final String playerId;

  @override
  State<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends State<PlayerProfileScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  late Future<Map<String, dynamic>> _profile;

  static const _labels = {
    'bullet': 'Bullet',
    'blitz': 'Blitz',
    'rapid': 'Rapid',
    'classical': 'Classical',
  };

  @override
  void initState() {
    super.initState();
    _profile = _api.playerProfile(widget.playerId);
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Player profile')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _profile,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded, color: UndergroundColors.gold, size: 38),
                    const SizedBox(height: 12),
                    Text(snapshot.error.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => setState(() => _profile = _api.playerProfile(widget.playerId)),
                      child: const Text('TRY AGAIN'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator(color: UndergroundColors.gold));
          }

          final data = snapshot.data!;
          final player = data['player'] as Map<String, dynamic>? ?? {};
          final record = data['record'] as Map<String, dynamic>? ?? {};
          final ratings = (data['ratings'] as List<dynamic>? ?? const [])
              .cast<Map<String, dynamic>>();
          final joined = DateTime.tryParse(player['joinedAt']?.toString() ?? '');
          final displayName = player['displayName']?.toString() ??
              player['username']?.toString() ??
              'Chess player';

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF3B2D19), Color(0xFF1A1D24), Color(0xFF11151C)],
                  ),
                  border: Border.all(color: UndergroundColors.gold.withValues(alpha: .45)),
                ),
                child: Column(
                  children: [
                    const UndergroundMark(size: 76, withGlow: true),
                    const SizedBox(height: 15),
                    Text(
                      displayName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: UndergroundColors.ivory,
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${player['username'] ?? ''}',
                      style: const TextStyle(color: UndergroundColors.muted, fontSize: 13),
                    ),
                    if (joined != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'MEMBER SINCE ${joined.toLocal().year}',
                        style: const TextStyle(
                          color: UndergroundColors.gold,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const _SectionHeading(title: 'COMPETITIVE RECORD', subtitle: 'OFFICIAL MATCHES'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
                decoration: BoxDecoration(
                  color: UndergroundColors.surface,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: Colors.white10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _Stat(label: 'Matches', value: record['matches']),
                    _Stat(label: 'Wins', value: record['wins'], gold: true),
                    _Stat(label: 'Draws', value: record['draws']),
                    _Stat(label: 'Losses', value: record['losses']),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const _SectionHeading(title: 'RATING CATEGORIES', subtitle: 'SEPARATE SKILL RATINGS'),
              const SizedBox(height: 10),
              if (ratings.isEmpty)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: UndergroundColors.surface,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Text(
                    'This player has not completed a rated match yet.',
                    style: TextStyle(color: UndergroundColors.muted),
                  ),
                ),
              ...ratings.map((rating) {
                final category = rating['category']?.toString() ?? '';
                return Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  decoration: BoxDecoration(
                    color: UndergroundColors.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: UndergroundColors.gold.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.military_tech_rounded, color: UndergroundColors.gold),
                    ),
                    title: Text(
                      _labels[category] ?? category.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${rating['gamesPlayed'] ?? 0} games · ${rating['wins'] ?? 0}W  ${rating['draws'] ?? 0}D  ${rating['losses'] ?? 0}L',
                      style: const TextStyle(color: UndergroundColors.muted, fontSize: 11),
                    ),
                    trailing: Text(
                      rating['rating']?.toString() ?? '1200',
                      style: const TextStyle(
                        color: UndergroundColors.goldBright,
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 10),
              const Text(
                'Practice games and AI matches are excluded from competitive statistics.',
                textAlign: TextAlign.center,
                style: TextStyle(color: UndergroundColors.muted, fontSize: 10, height: 1.4),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: .9)),
          Text(subtitle, style: const TextStyle(color: UndergroundColors.muted, fontSize: 8, letterSpacing: .7)),
        ],
      );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.gold = false});
  final String label;
  final dynamic value;
  final bool gold;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(
            '${value ?? 0}',
            style: TextStyle(
              color: gold ? UndergroundColors.goldBright : UndergroundColors.ivory,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(color: UndergroundColors.muted, fontSize: 10)),
        ],
      );
}
