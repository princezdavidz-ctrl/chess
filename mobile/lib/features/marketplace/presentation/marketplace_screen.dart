import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/marketplace_api.dart';
import '../../chess_game/presentation/online_match_screen.dart';

class MarketplaceScreen extends StatefulWidget {
  const MarketplaceScreen({super.key});

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  late Future<_MarketplaceData> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_MarketplaceData> _load() async {
    await _api.ensureWallet('KES');
    final values = await Future.wait<dynamic>([
      _api.wallet('KES'),
      _api.challenges(),
      _api.activeGames(),
    ]);
    return _MarketplaceData(
      wallet: values[0] as Map<String, dynamic>,
      challenges: values[1] as List<Map<String, dynamic>>,
      activeGames: values[2] as List<Map<String, dynamic>>,
    );
  }

  void _refresh() => setState(() => _data = _load());

  Future<void> _topUpWithMpesa() async {
    final phoneController = TextEditingController(text: '254');
    final amountController = TextEditingController(text: '100');
    final submitted = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('M-Pesa sandbox top-up'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number',
                    hintText: '2547XXXXXXXX',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Amount (KES)',
                    hintText: '100',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'This adds only simulated non-redeemable wallet credits after a successful sandbox callback.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Send STK Push'),
              ),
            ],
          ),
    );
    if (submitted != true) {
      phoneController.dispose();
      amountController.dispose();
      return;
    }
    final phone = phoneController.text.trim();
    final amountKes = int.tryParse(amountController.text.trim());
    phoneController.dispose();
    amountController.dispose();
    if (amountKes == null || amountKes <= 0) {
      _message('Enter a valid positive KES amount.');
      return;
    }
    try {
      await _api.initiateMpesaTopUp(phone: phone, amountMinor: amountKes * 100);
      if (!mounted) return;
      _message(
        'STK Push sent. Enter your M-Pesa PIN, then refresh the wallet.',
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _addTestCredits() async {
    try {
      await _api.addDevelopmentCredits('KES', 100000);
      if (!mounted) return;
      _refresh();
      _message('Added 1,000.00 simulated KES credits.');
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _createChallenge() async {
    final stakeController = TextEditingController(text: '10000');
    var initialTimeMs = 300000;
    var incrementMs = 0;
    final created = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Create a challenge'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: stakeController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Stake in minor units',
                          helperText: 'Example: 10000 = KES 100.00',
                        ),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<int>(
                        value: initialTimeMs,
                        decoration: const InputDecoration(
                          labelText: 'Initial time',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 60000,
                            child: Text('1 minute · Bullet'),
                          ),
                          DropdownMenuItem(
                            value: 180000,
                            child: Text('3 minutes · Blitz'),
                          ),
                          DropdownMenuItem(
                            value: 300000,
                            child: Text('5 minutes · Blitz'),
                          ),
                          DropdownMenuItem(
                            value: 600000,
                            child: Text('10 minutes · Rapid'),
                          ),
                          DropdownMenuItem(
                            value: 1800000,
                            child: Text('30 minutes · Rapid'),
                          ),
                          DropdownMenuItem(
                            value: 5400000,
                            child: Text('90 minutes · Classical'),
                          ),
                        ],
                        onChanged:
                            (value) => setDialogState(() {
                              if (value != null) initialTimeMs = value;
                            }),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        value: incrementMs,
                        decoration: const InputDecoration(
                          labelText: 'Move increment',
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('+0 seconds')),
                          DropdownMenuItem(
                            value: 2000,
                            child: Text('+2 seconds'),
                          ),
                          DropdownMenuItem(
                            value: 5000,
                            child: Text('+5 seconds'),
                          ),
                          DropdownMenuItem(
                            value: 10000,
                            child: Text('+10 seconds'),
                          ),
                        ],
                        onChanged:
                            (value) => setDialogState(() {
                              if (value != null) incrementMs = value;
                            }),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Publish challenge'),
                    ),
                  ],
                ),
          ),
    );
    if (created != true) {
      stakeController.dispose();
      return;
    }
    final stake = int.tryParse(stakeController.text.trim());
    stakeController.dispose();
    if (stake == null || stake <= 0) {
      _message('Enter a valid positive stake amount.');
      return;
    }
    try {
      await _api.createChallenge(
        stakeMinor: stake,
        currencyCode: 'KES',
        initialTimeMs: initialTimeMs,
        incrementMs: incrementMs,
      );
      if (!mounted) return;
      _refresh();
      _message('Challenge published.');
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _accept(String id) async {
    try {
      final result = await _api.acceptChallenge(id);
      if (!mounted) return;
      final gameId = result['gameId']?.toString();
      if (gameId == null || gameId.isEmpty) {
        throw Exception('The server did not return a game ID.');
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OnlineMatchScreen(gameId: gameId),
        ),
      );
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _timeLabel(int milliseconds) {
    final minutes = milliseconds ~/ 60000;
    final seconds = (milliseconds % 60000) ~/ 1000;
    return seconds == 0 ? '${minutes}m' : '${minutes}m ${seconds}s';
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Challenge marketplace'),
        actions: [
          IconButton(
            onPressed: _refresh,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createChallenge,
        icon: const Icon(Icons.add),
        label: const Text('Create challenge'),
      ),
      body: FutureBuilder<_MarketplaceData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 42,
                      color: Color(0xFFB98B45),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.error.toString(),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    if (kDebugMode &&
                        !snapshot.error.toString().contains('Sign in'))
                      OutlinedButton.icon(
                        onPressed: _addTestCredits,
                        icon: const Icon(Icons.science_outlined),
                        label: const Text('Add development credits'),
                      ),
                    TextButton(
                      onPressed: _refresh,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator());
          final data = snapshot.data!;
          final available =
              (data.wallet['availableMinor'] as num).toDouble() / 100;
          final reserved =
              (data.wallet['reservedMinor'] as num).toDouble() / 100;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF20242B),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFFB98B45).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SIMULATED WALLET · KES',
                        style: TextStyle(
                          color: Colors.white60,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'KES ${available.toStringAsFixed(2)}',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reserved: KES ${reserved.toStringAsFixed(2)}',
                        style: const TextStyle(color: Colors.white60),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: _topUpWithMpesa,
                              icon: const Icon(Icons.phone_android),
                              label: const Text('M-Pesa top-up'),
                            ),
                            if (kDebugMode)
                              TextButton(
                                onPressed: _addTestCredits,
                                child: const Text('Add test credits'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Your active matches',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      '${data.activeGames.length}',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (data.activeGames.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No active matches. Accepted challenges will appear here.',
                    ),
                  ),
                ...data.activeGames.map((game) {
                  final players = game['players'] as List<dynamic>? ?? const [];
                  final mySeat = players
                      .whereType<Map>()
                      .cast<Map>()
                      .firstWhere(
                        (player) => player['userId'] != null,
                        orElse: () => <String, dynamic>{},
                      );
                  final fen = game['fen']?.toString() ?? '';
                  final turn =
                      fen.contains(' b ') ? 'Black to move' : 'White to move';
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const Icon(
                        Icons.sports_esports,
                        color: Color(0xFFB98B45),
                      ),
                      title: Text(
                        'Match · ${game['id'].toString().substring(0, 8)}',
                      ),
                      subtitle: Text('$turn · Version ${game['version']}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => OnlineMatchScreen(
                                    gameId: game['id'] as String,
                                  ),
                            ),
                          ),
                    ),
                  );
                }),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Open challenges',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      '${data.challenges.length}',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (data.challenges.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: Text(
                        'No open challenges yet. Create one to get started.',
                      ),
                    ),
                  ),
                ...data.challenges.map((challenge) {
                  final stake =
                      (challenge['stakeMinor'] as num).toDouble() / 100;
                  final time = _timeLabel(challenge['initialTimeMs'] as int);
                  final increment = (challenge['incrementMs'] as int) ~/ 1000;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    color: const Color(0xFF1A1E24),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.person_outline,
                                color: Color(0xFFB98B45),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Player ${challenge['creatorUserId'].toString().substring(0, 8)}',
                                ),
                              ),
                              Text(
                                'KES ${stake.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFE2B96F),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$time + $increment sec · ${challenge['currencyCode']}',
                            style: const TextStyle(color: Colors.white60),
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed:
                                  () => _accept(challenge['id'] as String),
                              child: const Text('Accept challenge'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MarketplaceData {
  const _MarketplaceData({
    required this.wallet,
    required this.challenges,
    required this.activeGames,
  });
  final Map<String, dynamic> wallet;
  final List<Map<String, dynamic>> challenges;
  final List<Map<String, dynamic>> activeGames;
}
