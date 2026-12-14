import 'package:flutter/material.dart';

import '../../marketplace/data/marketplace_api.dart';

class PlayerModerationStatusScreen extends StatefulWidget {
  const PlayerModerationStatusScreen({super.key});

  @override
  State<PlayerModerationStatusScreen> createState() => _PlayerModerationStatusScreenState();
}

class _PlayerModerationStatusScreenState extends State<PlayerModerationStatusScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  late Future<List<Map<String, dynamic>>> _sanctions;

  @override
  void initState() {
    super.initState();
    _sanctions = _api.mySanctions();
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final next = _api.mySanctions();
    setState(() => _sanctions = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fair-play status')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _sanctions,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(snapshot.error.toString(), textAlign: TextAlign.center),
            ),
          );
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final entries = snapshot.data!;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: entries.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Icon(Icons.verified_user_outlined, size: 48, color: Colors.greenAccent),
                      SizedBox(height: 12),
                      Center(child: Text('No warnings or active play restrictions.')),
                      SizedBox(height: 6),
                      Center(child: Text('Keep matches fair and respectful.',
                          style: TextStyle(color: Colors.white60))),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('Account notices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ...entries.map((entry) {
                        final expires = DateTime.tryParse(entry['expires_at']?.toString() ?? '');
                        final started = DateTime.tryParse(entry['starts_at']?.toString() ?? '');
                        final active = expires == null || expires.isAfter(DateTime.now());
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              entry['sanction_type'] == 'warning' ? Icons.info_outline : Icons.gavel_outlined,
                              color: active ? const Color(0xFFE2B96F) : Colors.white38,
                            ),
                            title: Text(entry['sanction_type'].toString().replaceAll('_', ' ').toUpperCase()),
                            subtitle: Text(
                              '${entry['reason']}\n'
                              '${started == null ? '' : 'Issued ${started.toLocal()}'}'
                              '${expires == null ? ' · No expiry' : ' · Expires ${expires.toLocal()}'}',
                            ),
                            trailing: Text(active ? 'Current' : 'Expired',
                                style: TextStyle(color: active ? Colors.orangeAccent : Colors.white54)),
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
