import 'package:flutter/material.dart';

import '../../auth/presentation/player_auth_screen.dart';
import '../../marketplace/presentation/marketplace_screen.dart';
import '../../ratings/presentation/competitive_stats_screen.dart';
import '../../tournaments/presentation/tournament_screen.dart';
import '../../chess_game/presentation/chess_practice_screen.dart';
import '../../matchmaking/presentation/quick_play_screen.dart';

class ChessHomeShell extends StatefulWidget {
  const ChessHomeShell({super.key});

  @override
  State<ChessHomeShell> createState() => _ChessHomeShellState();
}

class _ChessHomeShellState extends State<ChessHomeShell> {
  int _index = 0;

  late final List<Widget> _pages = [
    _LobbyTab(onNavigate: _navigate),
    const MarketplaceScreen(),
    const TournamentScreen(),
    const CompetitiveStatsScreen(),
    const PlayerAuthScreen(),
  ];

  void _navigate(int index) {
    if (index < 0 || index >= _pages.length) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _navigate,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined),
            selectedIcon: Icon(Icons.sports_esports),
            label: 'Play',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events),
            label: 'Tournaments',
          ),
          NavigationDestination(
            icon: Icon(Icons.leaderboard_outlined),
            selectedIcon: Icon(Icons.leaderboard),
            label: 'Ratings',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

class _LobbyTab extends StatelessWidget {
  const _LobbyTab({required this.onNavigate});

  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('CHESS UNDERGROUND'),
        actions: [
          IconButton(
            tooltip: 'Account',
            onPressed: () => onNavigate(4),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Play. Compete. Improve.',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your chess lobby',
              style: TextStyle(color: Colors.white60),
            ),
            const SizedBox(height: 24),
            _LobbyAction(
              icon: Icons.bolt,
              title: 'Quick Play',
              subtitle: 'Find a human opponent by rating and time control.',
              onTap:
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const QuickPlayScreen(),
                    ),
                  ),
            ),
            _LobbyAction(
              icon: Icons.groups_outlined,
              title: 'Challenges & active matches',
              subtitle:
                  'Create or accept a challenge and resume an active game.',
              onTap: () => onNavigate(1),
            ),
            _LobbyAction(
              icon: Icons.smart_toy_outlined,
              title: 'Practice',
              subtitle: 'Open the current local practice board.',
              onTap:
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ChessPracticeScreen(),
                    ),
                  ),
            ),
            _LobbyAction(
              icon: Icons.emoji_events_outlined,
              title: 'Tournaments',
              subtitle: 'Register, follow rounds and view standings.',
              onTap: () => onNavigate(2),
            ),
            _LobbyAction(
              icon: Icons.leaderboard_outlined,
              title: 'Ratings & history',
              subtitle: 'Review your competitive progress.',
              onTap: () => onNavigate(3),
            ),
            const SizedBox(height: 16),
            const Text(
              'Quick Play is a lobby entry point. Rating-based matchmaking will be enabled after its queue and server lifecycle are implemented.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _LobbyAction extends StatelessWidget {
  const _LobbyAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: Icon(icon, color: const Color(0xFFB98B45), size: 28),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
