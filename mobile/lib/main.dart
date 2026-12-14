import 'package:chess_interface/providers/chess_board_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/chess_game/presentation/chess_practice_screen.dart';
import 'features/auth/presentation/player_auth_screen.dart';
import 'features/marketplace/presentation/marketplace_screen.dart';
import 'features/ratings/presentation/competitive_stats_screen.dart';
import 'features/moderation/presentation/admin_moderation_screen.dart';
import 'features/moderation/presentation/player_moderation_status_screen.dart';
import 'features/tournaments/presentation/tournament_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ListenableProvider(
      create: (_) => ChessBoardProvider(),
      child: const ChessUndergroundApp(),
    ),
  );
}

class ChessUndergroundApp extends StatelessWidget {
  const ChessUndergroundApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chess Underground',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB98B45),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101216),
        useMaterial3: true,
      ),
      home: const FoundationScreen(),
    );
  }
}

class FoundationScreen extends StatelessWidget {
  const FoundationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.grid_view_rounded,
                  size: 64,
                  color: Color(0xFFB98B45),
                ),
                const SizedBox(height: 20),
                Text(
                  'CHESS UNDERGROUND',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Play. Compete. Improve.',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Colors.white70,
                      ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ChessPracticeScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.sports_esports),
                  label: const Text('Open chessboard preview'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<bool>(builder: (_) => const PlayerAuthScreen()),
                  ),
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Sign in / create account'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const MarketplaceScreen()),
                  ),
                  icon: const Icon(Icons.emoji_events_outlined),
                  label: const Text('Open challenge marketplace'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const TournamentScreen()),
                  ),
                  icon: const Icon(Icons.emoji_events_outlined),
                  label: const Text('Tournaments'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CompetitiveStatsScreen()),
                  ),
                  icon: const Icon(Icons.leaderboard_outlined),
                  label: const Text('Ratings & leaderboards'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const PlayerModerationStatusScreen()),
                  ),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('Fair-play status'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AdminModerationScreen()),
                  ),
                  icon: const Icon(Icons.admin_panel_settings_outlined),
                  label: const Text('Competition administration'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Practice is free · Match credits are simulated only',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
