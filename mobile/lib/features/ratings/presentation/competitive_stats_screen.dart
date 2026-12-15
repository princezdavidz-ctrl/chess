import 'package:flutter/material.dart';
import '../../../core/theme/underground_theme.dart';

import '../../marketplace/data/marketplace_api.dart';
import 'match_replay_screen.dart';
import 'player_profile_screen.dart';

class CompetitiveStatsScreen extends StatefulWidget {
  const CompetitiveStatsScreen({super.key});

  @override
  State<CompetitiveStatsScreen> createState() => _CompetitiveStatsScreenState();
}

class _CompetitiveStatsScreenState extends State<CompetitiveStatsScreen>
    with SingleTickerProviderStateMixin {
  final MarketplaceApi _api = MarketplaceApi();
  late final TabController _tabs;
  String _category = 'rapid';
  late Future<_StatsData> _data;

  static const _categories = <String, String>{
    'bullet': 'Bullet',
    'blitz': 'Blitz',
    'rapid': 'Rapid',
    'classical': 'Classical',
  };

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _data = _load();
  }

  Future<_StatsData> _load() async {
    final values = await Future.wait<dynamic>([
      _api.myRatings(),
      _api.matchHistory(),
      _api.leaderboard(_category),
    ]);
    return _StatsData(
      ratings: values[0] as List<Map<String, dynamic>>,
      history: values[1] as List<Map<String, dynamic>>,
      leaderboard: values[2] as List<Map<String, dynamic>>,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _data = next);
    await next;
  }

  void _changeCategory(String? value) {
    if (value == null || value == _category) return;
    setState(() {
      _category = value;
      _data = _load();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Competitive profile'),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Ratings'),
            Tab(text: 'History'),
            Tab(text: 'Leaderboard'),
          ],
        ),
      ),
      body: FutureBuilder<_StatsData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 40, color: UndergroundColors.gold),
                    const SizedBox(height: 12),
                    Text(snapshot.error.toString(), textAlign: TextAlign.center),
                    TextButton(onPressed: _refresh, child: const Text('Try again')),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data!;
          return TabBarView(
            controller: _tabs,
            children: [
              _buildRatings(data.ratings),
              _buildHistory(data.history),
              _buildLeaderboard(data.leaderboard),
            ],
          );
        },
      ),
    );
  }

  Widget _buildRatings(List<Map<String, dynamic>> ratings) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Your competitive ratings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('Only completed human challenge matches affect these ratings.',
              style: TextStyle(color: Colors.white60)),
          const SizedBox(height: 16),
          ...ratings.map((rating) {
            final category = rating['category'].toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: const Icon(Icons.emoji_events_outlined, color: UndergroundColors.gold, size: 30),
                title: Text(_categories[category] ?? category),
                subtitle: Text(
                  '${rating['gamesPlayed']} games · ${rating['wins']}W ${rating['draws']}D ${rating['losses']}L',
                ),
                trailing: Text(
                  '${rating['rating']}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: UndergroundColors.goldBright),
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          const Text('Starting rating: 1,200 · Elo K-factor: 32',
              style: TextStyle(color: Colors.white54, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildHistory(List<Map<String, dynamic>> matches) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: matches.isEmpty
          ? ListView(children: const [
              SizedBox(height: 140),
              Icon(Icons.history, size: 48, color: Colors.white38),
              SizedBox(height: 12),
              Center(child: Text('Your completed challenge matches will appear here.')),
            ])
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: matches.length,
              itemBuilder: (context, index) {
                final match = matches[index];
                final result = match['result'].toString();
                final opponent = match['opponent'] as Map<String, dynamic>? ?? {};
                final delta = match['ratingDelta'] as num?;
                final time = DateTime.tryParse(match['completedAt']?.toString() ?? '');
                final timeLabel = time == null ? '' : '${time.toLocal()}'.split('.').first;
                return Card(
                  child: ListTile(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => MatchReplayScreen(gameId: match['gameId'].toString()),
                    )),
                    leading: Icon(
                      result == 'win' ? Icons.emoji_events : result == 'draw' ? Icons.handshake_outlined : Icons.close,
                      color: result == 'win' ? const UndergroundColors.goldBright : Colors.white60,
                    ),
                    title: Text('${result.toUpperCase()} · ${opponent['displayName'] ?? opponent['username'] ?? 'Opponent'}'),
                    subtitle: Text(
                      '${match['category']} · ${match['initialTimeMs'] ~/ 60000} min · KES ${(match['stakeMinor'] as num) / 100} · $timeLabel',
                    ),
                    trailing: delta == null
                        ? const Text('—')
                        : Text(
                            '${delta >= 0 ? '+' : ''}${delta.toInt()}',
                            style: TextStyle(
                              color: delta >= 0 ? Colors.greenAccent : Colors.redAccent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildLeaderboard(List<Map<String, dynamic>> players) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(child: Text('Top players', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              DropdownButton<String>(
                value: _category,
                items: _categories.entries.map((entry) => DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value),
                )).toList(),
                onChanged: _changeCategory,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: Text('No rated players in this category yet.')),
            ),
          ...players.map((player) => Card(
            child: ListTile(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => PlayerProfileScreen(playerId: player['userId'].toString()),
              )),
              leading: CircleAvatar(
                backgroundColor: const UndergroundColors.gold.withValues(alpha: 0.18),
                child: Text('${player['rank']}'),
              ),
              title: Text(player['displayName']?.toString() ?? player['username'].toString()),
              subtitle: Text('${player['gamesPlayed']} games · ${player['wins']} wins'),
              trailing: Text(
                player['rating'].toString(),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: UndergroundColors.goldBright),
              ),
            ),
          )),
        ],
      ),
    );
  }
}

class _StatsData {
  const _StatsData({required this.ratings, required this.history, required this.leaderboard});
  final List<Map<String, dynamic>> ratings;
  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> leaderboard;
}
