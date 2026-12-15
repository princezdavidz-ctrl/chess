import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/underground_theme.dart';

class PlayerNotificationsScreen extends StatelessWidget {
  const PlayerNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: UndergroundColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    color: UndergroundColors.gold.withValues(alpha: .12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.notifications_none_rounded, color: UndergroundColors.gold, size: 40),
                ),
                const SizedBox(height: 18),
                Text('You’re all caught up', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                const Text(
                  'Tournament updates, match invitations and account alerts will appear here when the notification service is connected.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: UndergroundColors.muted, height: 1.5),
                ),
                const SizedBox(height: 18),
                const GoldEyebrow('Chess Underground'),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _InfoTile(
            icon: Icons.emoji_events_outlined,
            title: 'Tournament updates',
            subtitle: 'Registration, round pairings and final standings.',
          ),
          const _InfoTile(
            icon: Icons.sports_esports_outlined,
            title: 'Match activity',
            subtitle: 'Challenge invitations and match results.',
          ),
          const _InfoTile(
            icon: Icons.shield_outlined,
            title: 'Account and security',
            subtitle: 'Important account and fair-play notices.',
          ),
        ],
      ),
    ),
  );
}

class PlayerSettingsScreen extends StatefulWidget {
  const PlayerSettingsScreen({super.key});

  @override
  State<PlayerSettingsScreen> createState() => _PlayerSettingsScreenState();
}

class _PlayerSettingsScreenState extends State<PlayerSettingsScreen> {
  bool _sound = true;
  bool _vibration = true;
  bool _coordinates = true;
  bool _confirmResign = true;
  String _boardStyle = 'Classic gold';
  bool _preferencesLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _sound = preferences.getBool('player_sound') ?? true;
      _vibration = preferences.getBool('player_vibration') ?? true;
      _coordinates = preferences.getBool('player_coordinates') ?? true;
      _confirmResign = preferences.getBool('player_confirm_resign') ?? true;
      _boardStyle = preferences.getString('player_board_style') ?? 'Classic gold';
      _preferencesLoaded = true;
    });
  }

  Future<void> _saveBool(String key, bool value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(key, value);
  }

  Future<void> _saveBoardStyle(String value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('player_board_style', value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          const GoldEyebrow('Personalise your arena'),
          const SizedBox(height: 8),
          Text('Your preferences', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 18),
          const _SectionLabel('GAMEPLAY'),
          _PreferenceSwitch(
            icon: Icons.volume_up_outlined,
            title: 'Game sounds',
            subtitle: 'Move, capture and match sounds.',
            value: _sound,
            onChanged: (value) { setState(() => _sound = value); _saveBool('player_sound', value); },
          ),
          _PreferenceSwitch(
            icon: Icons.vibration_rounded,
            title: 'Vibration',
            subtitle: 'Haptic feedback during play.',
            value: _vibration,
            onChanged: (value) { setState(() => _vibration = value); _saveBool('player_vibration', value); },
          ),
          _PreferenceSwitch(
            icon: Icons.grid_4x4_rounded,
            title: 'Board coordinates',
            subtitle: 'Show file and rank labels on the board.',
            value: _coordinates,
            onChanged: (value) { setState(() => _coordinates = value); _saveBool('player_coordinates', value); },
          ),
          _PreferenceSwitch(
            icon: Icons.warning_amber_rounded,
            title: 'Confirm before resigning',
            subtitle: 'Ask before ending an active match.',
            value: _confirmResign,
            onChanged: (value) { setState(() => _confirmResign = value); _saveBool('player_confirm_resign', value); },
          ),
          const SizedBox(height: 18),
          const _SectionLabel('BOARD APPEARANCE'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.palette_outlined, color: UndergroundColors.gold),
                      SizedBox(width: 10),
                      Text('Board theme', style: TextStyle(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _boardStyle,
                    decoration: const InputDecoration(labelText: 'Colour style'),
                    items: const [
                      DropdownMenuItem(value: 'Classic gold', child: Text('Classic gold')),
                      DropdownMenuItem(value: 'Wood and ivory', child: Text('Wood and ivory')),
                      DropdownMenuItem(value: 'Midnight', child: Text('Midnight')),
                    ],
                    onChanged: (value) {
                      if (value != null) { setState(() => _boardStyle = value); _saveBoardStyle(value); }
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The Chess Underground dark interface and gold brand colours remain consistent across the app.',
                    style: TextStyle(color: UndergroundColors.muted, fontSize: 12, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _SectionLabel('ACCOUNT & SUPPORT'),
          const _InfoTile(
            icon: Icons.lock_outline_rounded,
            title: 'Security',
            subtitle: 'Password recovery and verified sessions will be available when account security flows are completed.',
          ),
          const _InfoTile(
            icon: Icons.support_agent_rounded,
            title: 'Help and support',
            subtitle: 'Support centre integration is not connected yet.',
          ),
          const _InfoTile(
            icon: Icons.policy_outlined,
            title: 'Privacy and fair play',
            subtitle: 'Review the rules and responsible competition guidance.',
          ),
          const SizedBox(height: 14),
          const Text(
            'Your gameplay and board preferences are saved on this device. Push notifications will appear here when the notification service is connected.',
            textAlign: TextAlign.center,
            style: TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.45),
          ),
        ],
      ),
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9, left: 2),
    child: Text(label, style: const TextStyle(color: UndergroundColors.gold, fontWeight: FontWeight.w900, fontSize: 10, letterSpacing: 1.5)),
  );
}

class _PreferenceSwitch extends StatelessWidget {
  const _PreferenceSwitch({required this.icon, required this.title, required this.subtitle, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: SwitchListTile(
      value: value,
      onChanged: onChanged,
      secondary: Icon(icon, color: UndergroundColors.gold),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      subtitle: Text(subtitle, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11)),
      activeColor: UndergroundColors.gold,
    ),
  );
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon, color: UndergroundColors.gold),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      subtitle: Text(subtitle, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.35)),
    ),
  );
}
