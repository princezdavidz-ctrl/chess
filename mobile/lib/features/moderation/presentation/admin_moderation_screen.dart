import 'package:flutter/material.dart';

import '../../marketplace/data/marketplace_api.dart';

class AdminModerationScreen extends StatefulWidget {
  const AdminModerationScreen({super.key});

  @override
  State<AdminModerationScreen> createState() => _AdminModerationScreenState();
}

class _AdminModerationScreenState extends State<AdminModerationScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  late Future<Map<String, dynamic>> _queue;

  @override
  void initState() {
    super.initState();
    _queue = _api.moderationQueue();
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final next = _api.moderationQueue();
    setState(() => _queue = next);
    await next;
  }

  Future<String?> _noteDialog(String title) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Moderator note',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().length >= 5) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _review(String type, String id, String status) async {
    final note = await _noteDialog('Review note');
    if (note == null) return;
    try {
      if (type == 'report') await _api.reviewReport(id, status, note);
      if (type == 'dispute') await _api.reviewDispute(id, status, note);
      if (type == 'signal') await _api.reviewSignal(id, status, note);
      await _refresh();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _issueSanction(String playerId, String username) async {
    final reasonController = TextEditingController();
    var type = 'warning';
    var duration = 24;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Player action · @$username'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'Action'),
                  items: const [
                    DropdownMenuItem(value: 'warning', child: Text('Formal warning')),
                    DropdownMenuItem(value: 'play_suspension', child: Text('Temporary play suspension')),
                    DropdownMenuItem(value: 'permanent_play_suspension', child: Text('Permanent play suspension')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => type = value);
                  },
                ),
                if (type == 'play_suspension')
                  DropdownButtonFormField<int>(
                    value: duration,
                    decoration: const InputDecoration(labelText: 'Duration'),
                    items: const [
                      DropdownMenuItem(value: 24, child: Text('24 hours')),
                      DropdownMenuItem(value: 72, child: Text('3 days')),
                      DropdownMenuItem(value: 168, child: Text('7 days')),
                      DropdownMenuItem(value: 720, child: Text('30 days')),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => duration = value);
                    },
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Evidence-based reason',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('A moderator must review the evidence before issuing a sanction. Automated signals alone are not proof.',
                    style: TextStyle(fontSize: 12, color: Colors.white60)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (reasonController.text.trim().length >= 10) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Issue action'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      try {
        await _api.issueSanction(
          playerId, type, reasonController.text.trim(),
          durationHours: type == 'play_suspension' ? duration : null,
        );
        if (mounted) _message('Player action recorded.');
        await _refresh();
      } catch (error) {
        if (mounted) _message(error.toString());
      }
    }
    reasonController.dispose();
  }

  Future<void> _revokeSanction(String id) async {
    final note = await _noteDialog('Why is this sanction being revoked?');
    if (note == null) return;
    try {
      await _api.revokeSanction(id, note);
      await _refresh();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _section(String title, List<dynamic> entries, Widget Function(Map<String, dynamic>) tile) {
    final rows = entries.cast<Map<String, dynamic>>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$title · ${rows.length}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Nothing waiting for review.', style: TextStyle(color: Colors.white54)),
              ),
            ...rows.map(tile),
          ],
        ),
      ),
    );
  }

  Widget _actionRow(String label, String subtitle, List<Widget> actions) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        Wrap(spacing: 6, children: actions),
        const Divider(height: 16),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Competition administration'),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh queue'),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _queue,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.admin_panel_settings_outlined, size: 48),
                  const SizedBox(height: 12),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  const Text('This console is restricted to accounts granted administrator access.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
                  TextButton(onPressed: _refresh, child: const Text('Try again')),
                ],
              ),
            ),
          );
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data!;
          final reports = data['reports'] as List<dynamic>? ?? const [];
          final disputes = data['disputes'] as List<dynamic>? ?? const [];
          final signals = data['signals'] as List<dynamic>? ?? const [];
          final sanctions = data['sanctions'] as List<dynamic>? ?? const [];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                const Text('Human review queue', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Signals are prompts for investigation, not automatic findings of cheating.',
                    style: TextStyle(color: Colors.white60)),
                const SizedBox(height: 12),
                _section('Player reports', reports, (row) => _actionRow(
                  '${row['category']} · @${row['reporter_username']} → @${row['target_username']}',
                  '${row['details']} · Match ${row['game_id']}',
                  [
                    TextButton(onPressed: () => _review('report', row['id'].toString(), 'reviewing'), child: const Text('Review')),
                    TextButton(onPressed: () => _review('report', row['id'].toString(), 'resolved'), child: const Text('Resolve')),
                    TextButton(onPressed: () => _review('report', row['id'].toString(), 'dismissed'), child: const Text('Dismiss')),
                    TextButton(onPressed: () => _issueSanction(row['target_id'].toString(), row['target_username'].toString()), child: const Text('Player action')),
                  ],
                )),
                _section('Match disputes', disputes, (row) => _actionRow(
                  '${row['category']} · @${row['opener_username']}',
                  '${row['details']} · Match ${row['game_id']}',
                  [
                    TextButton(onPressed: () => _review('dispute', row['id'].toString(), 'reviewing'), child: const Text('Review')),
                    TextButton(onPressed: () => _review('dispute', row['id'].toString(), 'upheld'), child: const Text('Uphold')),
                    TextButton(onPressed: () => _review('dispute', row['id'].toString(), 'rejected'), child: const Text('Reject')),
                    TextButton(onPressed: () => _review('dispute', row['id'].toString(), 'closed'), child: const Text('Close')),
                  ],
                )),
                _section('Fair-play signals', signals, (row) => _actionRow(
                  '${row['signal_code']} · @${row['player_username']} · ${row['confidence']} confidence',
                  '${row['evidence']} · Match ${row['game_id']}',
                  [
                    TextButton(onPressed: () => _review('signal', row['id'].toString(), 'reviewing'), child: const Text('Review')),
                    TextButton(onPressed: () => _review('signal', row['id'].toString(), 'cleared'), child: const Text('Clear')),
                    TextButton(onPressed: () => _review('signal', row['id'].toString(), 'actioned'), child: const Text('Actioned')),
                    TextButton(onPressed: () => _issueSanction(row['player_user_id'].toString(), row['player_username'].toString()), child: const Text('Player action')),
                  ],
                )),
                _section('Active sanctions', sanctions, (row) => _actionRow(
                  '@${row['player_username']} · ${row['sanction_type']}',
                  '${row['reason']} · ${row['expires_at'] ?? 'No expiry'}',
                  [
                    TextButton(onPressed: () => _revokeSanction(row['id'].toString()), child: const Text('Revoke')),
                  ],
                )),
                const SizedBox(height: 20),
              ],
            ),
          );
        },
      ),
    );
  }
}
