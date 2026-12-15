import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';
import '../../auth/presentation/player_auth_screen.dart';
import '../../marketplace/presentation/marketplace_screen.dart';
import '../../ratings/presentation/competitive_stats_screen.dart';
import '../../tournaments/presentation/tournament_screen.dart';
import '../../chess_game/presentation/chess_practice_screen.dart';
import '../../matchmaking/presentation/quick_play_screen.dart';
import '../../account/presentation/player_hub_screens.dart';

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
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.bolt_outlined), selectedIcon: Icon(Icons.bolt_rounded), label: 'Play'),
          NavigationDestination(icon: Icon(Icons.emoji_events_outlined), selectedIcon: Icon(Icons.emoji_events_rounded), label: 'Tournaments'),
          NavigationDestination(icon: Icon(Icons.leaderboard_outlined), selectedIcon: Icon(Icons.leaderboard_rounded), label: 'Ratings'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Account'),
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
        title: Row(
          children: [
            const UndergroundMark(size: 34),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CHESS UNDERGROUND', style: TextStyle(fontSize: 13, letterSpacing: 1.05, fontWeight: FontWeight.w900)),
                Text('PLAY · COMPETE · IMPROVE', style: TextStyle(fontSize: 8, color: UndergroundColors.muted, letterSpacing: 1.15)),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Account',
            onPressed: () => onNavigate(4),
            icon: const Icon(Icons.account_circle_outlined),
          ),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlayerNotificationsScreen())),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlayerSettingsScreen())),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
          children: [
            const Text('WELCOME BACK', style: TextStyle(color: UndergroundColors.gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.8)),
            const SizedBox(height: 6),
            Text('Make your next move.', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900, color: UndergroundColors.ivory)),
            const SizedBox(height: 18),
            _FeaturedPlayCard(onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QuickPlayScreen()))),
            const SizedBox(height: 24),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('QUICK ACCESS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 12)),
                Text('CHOOSE YOUR GAME', style: TextStyle(color: UndergroundColors.muted, fontSize: 9, letterSpacing: .8)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _QuickAction(icon: Icons.emoji_events_rounded, title: 'Tournaments', subtitle: 'Global events', onTap: () => onNavigate(2))),
                const SizedBox(width: 10),
                Expanded(child: _QuickAction(icon: Icons.smart_toy_rounded, title: 'Practice', subtitle: 'Train with AI', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChessPracticeScreen())))),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _QuickAction(icon: Icons.groups_rounded, title: 'Challenges', subtitle: 'Play a person', onTap: () => onNavigate(1))),
                const SizedBox(width: 10),
                Expanded(child: _QuickAction(icon: Icons.query_stats_rounded, title: 'Ratings', subtitle: 'Track progress', onTap: () => onNavigate(3))),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('YOUR CHESS ARENA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 12)),
                TextButton(onPressed: () => onNavigate(1), child: const Text('OPEN LOBBY')),
              ],
            ),
            _LobbyAction(
              icon: Icons.sports_esports_rounded,
              title: 'Challenges & active matches',
              subtitle: 'Create a challenge or continue a match in progress.',
              onTap: () => onNavigate(1),
            ),
            _LobbyAction(
              icon: Icons.workspace_premium_rounded,
              title: 'Global tournaments',
              subtitle: 'Explore events, entry details and live standings.',
              onTap: () => onNavigate(2),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: UndergroundColors.surface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: Colors.white10),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, color: UndergroundColors.gold, size: 19),
                  SizedBox(width: 10),
                  Expanded(child: Text('Competitive entry and wallet balances currently use simulated credits. Cash deposits and prize payouts are not enabled.', style: TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.45))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeaturedPlayCard extends StatelessWidget {
  const _FeaturedPlayCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: UndergroundColors.surfaceRaised,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(19),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: UndergroundColors.gold.withValues(alpha: .55)),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF342817), Color(0xFF171B24), Color(0xFF10141B)],
          ),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GoldEyebrow('The arena is open'),
                  SizedBox(height: 9),
                  Text('Challenge a worthy opponent.', style: TextStyle(fontSize: 21, height: 1.12, fontWeight: FontWeight.w900, color: UndergroundColors.ivory)),
                  SizedBox(height: 8),
                  Text('Find a human player and make your move.', style: TextStyle(color: UndergroundColors.muted, fontSize: 12, height: 1.35)),
                  SizedBox(height: 15),
                  _GoldPill(label: 'FIND AN OPPONENT', icon: Icons.arrow_forward_rounded),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Text('♞', style: TextStyle(fontSize: 88, height: 1, color: UndergroundColors.gold, shadows: [Shadow(color: UndergroundColors.goldDeep, blurRadius: 22)])),
          ],
        ),
      ),
    ),
  );
}

class _GoldPill extends StatelessWidget {
  const _GoldPill({required this.label, required this.icon});
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(color: UndergroundColors.gold, borderRadius: BorderRadius.circular(10)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(color: Color(0xFF17120A), fontWeight: FontWeight.w900, fontSize: 9, letterSpacing: .55)),
      const SizedBox(width: 7),
      Icon(icon, size: 14, color: const Color(0xFF17120A)),
    ]),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: UndergroundColors.surface,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: UndergroundColors.gold, size: 25),
          const SizedBox(height: 13),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: UndergroundColors.muted, fontSize: 10)),
        ]),
      ),
    ),
  );
}

class _LobbyAction extends StatelessWidget {
  const _LobbyAction({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 9),
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: UndergroundColors.gold.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: UndergroundColors.gold),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
      subtitle: Text(subtitle, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11)),
      trailing: const Icon(Icons.chevron_right_rounded, color: UndergroundColors.muted),
    ),
  );
}
