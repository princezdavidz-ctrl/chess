import 'package:flutter/material.dart';

import '../../marketplace/data/marketplace_api.dart';
import 'match_replay_screen.dart';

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
    'bullet': 'Bullet', 'blitz': 'Blitz', 'rapid': 'Rapid', 'classical': 'Classical',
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
          if (snapshot.hasError) return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(snapshot.error.toString(), textAlign: TextAlign.center),
            ),
          );
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data!;
          final player = data['player'] as Map<String, dynamic>? ?? {};
          final record = data['record'] as Map<String, dynamic>? ?? {};
          final ratings = (data['ratings'] as List<dynamic>? ?? const [])
              .cast<Map<String, dynamic>>();
          final joined = DateTime.tryParse(player['joinedAt']?.toString() ?? '');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const CircleAvatar(
                        radius: 38,
                        backgroundColor: Color(0xFF3A3020),
                        child: Icon(Icons.person, size: 42, color: Color(0xFFE2B96F)),
                      ),
                      const SizedBox(height: 12),
                      Text(player['displayName']?.toString() ?? 'Chess player',
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      Text('@${player['username'] ?? ''}', style: const TextStyle(color: Colors.white60)),
                      if (joined != null) Text('Member since ${joined.toLocal().year}',
                          style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Competitive record', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('Matches', record['matches']),
                      _stat('Wins', record['wins']),
                      _stat('Draws', record['draws']),
                      _stat('Losses', record['losses']),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Ratings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ...ratings.map((rating) => Card(
                child: ListTile(
                  title: Text(_labels[rating['category']] ?? rating['category'].toString()),
                  subtitle: Text('${rating['gamesPlayed']} games · ${rating['wins']}W ${rating['draws']}D ${rating['losses']}L'),
                  trailing: Text(rating['rating'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 21, color: Color(0xFFE2B96F))),
                ),
              )),
              const SizedBox(height: 8),
              const Text('Only competitive challenge statistics are displayed.',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String label, dynamic value) => Column(
    children: [
      Text('${value ?? 0}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
    ],
  );
}
