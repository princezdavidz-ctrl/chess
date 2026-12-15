import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';

import '../../marketplace/data/marketplace_api.dart';
import '../../chess_game/presentation/online_match_screen.dart';

class QuickPlayScreen extends StatefulWidget {
  const QuickPlayScreen({super.key});

  @override
  State<QuickPlayScreen> createState() => _QuickPlayScreenState();
}

class _QuickPlayScreenState extends State<QuickPlayScreen> {
  final MarketplaceApi _api = MarketplaceApi();
  Timer? _pollTimer;
  int _initialTimeMs = 300000;
  int _incrementMs = 0;
  bool _busy = false;
  bool _openingMatch = false;
  String _status = 'idle';
  String? _error;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final result = await _api.matchmakingStatus();
      if (!mounted) return;
      setState(() {
        _status = result['status']?.toString() ?? 'idle';
        if (result['initialTimeMs'] is num) _initialTimeMs = (result['initialTimeMs'] as num).toInt();
        if (result['incrementMs'] is num) _incrementMs = (result['incrementMs'] as num).toInt();
        if (_status == 'waiting' || _status == 'matching') {
          _startPolling();
        } else {
          _stopPolling();
        }
      });
      await _openIfMatched(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _startPolling() {
    _pollTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      _refreshStatus();
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _join() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.joinMatchmaking(
        initialTimeMs: _initialTimeMs,
        incrementMs: _incrementMs,
      );
      if (!mounted) return;
      setState(() {
        _status = result['status']?.toString() ?? 'waiting';
        if (result['initialTimeMs'] is num) _initialTimeMs = (result['initialTimeMs'] as num).toInt();
        if (result['incrementMs'] is num) _incrementMs = (result['incrementMs'] as num).toInt();
      });
      await _openIfMatched(result);
      if (_status == 'waiting' || _status == 'matching') _startPolling();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.cancelMatchmaking();
      if (!mounted) return;
      _stopPolling();
      setState(() {
        _status = 'idle';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openIfMatched(Map<String, dynamic> result) async {
    if (_openingMatch || result['status'] != 'matched') return;
    final gameId = result['gameId']?.toString();
    if (gameId == null || gameId.isEmpty) return;
    _openingMatch = true;
    _stopPolling();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OnlineMatchScreen(gameId: gameId),
    ));
    _openingMatch = false;
    if (mounted) {
      setState(() {
        _status = 'idle';
      });
    }
  }

  String get _timeLabel {
    final minutes = _initialTimeMs ~/ 60000;
    final seconds = (_initialTimeMs % 60000) ~/ 1000;
    return seconds == 0 ? '$minutes min' : '$minutes min $seconds sec';
  }

  @override
  void dispose() {
    _stopPolling();
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queued = _status == 'waiting' || _status == 'matching';
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Play')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: UndergroundColors.surfaceRaised,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: UndergroundColors.gold.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.bolt, size: 34, color: UndergroundColors.gold),
                const SizedBox(height: 12),
                Text('Find a human opponent', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 6),
                const Text(
                  'Quick Play matches you with another online player using the same time control and a nearby rating. Computer opponents are never placed in competitive queues.',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text('Time control', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _initialTimeMs,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 60000, child: Text('1 minute · Bullet')),
              DropdownMenuItem(value: 180000, child: Text('3 minutes · Blitz')),
              DropdownMenuItem(value: 300000, child: Text('5 minutes · Blitz')),
              DropdownMenuItem(value: 600000, child: Text('10 minutes · Rapid')),
              DropdownMenuItem(value: 1800000, child: Text('30 minutes · Rapid')),
              DropdownMenuItem(value: 5400000, child: Text('90 minutes · Classical')),
            ],
            onChanged: queued || _busy ? null : (value) {
              if (value != null) setState(() => _initialTimeMs = value);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _incrementMs,
            decoration: const InputDecoration(labelText: 'Increment', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 0, child: Text('+0 seconds')),
              DropdownMenuItem(value: 2000, child: Text('+2 seconds')),
              DropdownMenuItem(value: 5000, child: Text('+5 seconds')),
              DropdownMenuItem(value: 10000, child: Text('+10 seconds')),
            ],
            onChanged: queued || _busy ? null : (value) {
              if (value != null) setState(() => _incrementMs = value);
            },
          ),
          const SizedBox(height: 20),
          if (queued) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    const CircularProgressIndicator(color: UndergroundColors.gold),
                    const SizedBox(height: 14),
                    Text(
                      _status == 'matching' ? 'Preparing your match…' : 'Searching for an opponent…',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text('$_timeLabel · +${_incrementMs ~/ 1000}s', style: const TextStyle(color: UndergroundColors.muted)),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy || _status == 'matching' ? null : _cancel,
                      icon: const Icon(Icons.close),
                      label: Text(_status == 'matching' ? 'Match is being prepared' : 'Cancel search'),
                    ),
                    if (_status == 'matching')
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Your opponent has been found. The server is preparing the game.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: UndergroundColors.muted, fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ] else
            FilledButton.icon(
              onPressed: _busy ? null : _join,
              icon: const Icon(Icons.search),
              label: Text(_busy ? 'Connecting…' : 'Find opponent'),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: UndergroundColors.danger)),
            TextButton(onPressed: _refreshStatus, child: const Text('Retry status')),
          ],
          const SizedBox(height: 18),
          const Text(
            'Quick Play uses human-only, no-stake matchmaking. AI practice and tournament matches remain separate.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
