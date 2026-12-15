import 'dart:async';
import '../../../core/theme/underground_theme.dart';
import 'dart:convert';

import 'package:chess_interface/arbiter/flutter_arbiter.dart';
import 'package:chess_interface/chess_board_widget.dart';
import 'package:chess_interface/chess_interface_dart.dart';
import 'package:chess_interface/env.dart';
import 'package:chess_interface/models/board_theme_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'match_result_screen.dart';

class OnlineMatchScreen extends StatefulWidget {
  const OnlineMatchScreen({super.key, required this.gameId});
  final String gameId;

  @override
  State<OnlineMatchScreen> createState() => _OnlineMatchScreenState();
}

class _OnlineMatchScreenState extends State<OnlineMatchScreen> {
  static const _baseUrl = String.fromEnvironment(
    'CHESS_API_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );
  final _storage = const FlutterSecureStorage();
  final _client = http.Client();
  Map<String, dynamic>? _game;
  io.Socket? _socket;
  String? _userId;
  String? _error;
  bool _busy = false;
  bool _connected = false;
  int _boardRevision = 0;
  Timer? _clockTimer;
  int _now = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now().millisecondsSinceEpoch);
    });
    _connect();
  }

  Future<Map<String, dynamic>> _getGame(String token) async {
    final response = await _client.get(
      Uri.parse('$_baseUrl/games/${widget.gameId}'),
      headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['message'] ?? 'Could not load match.');
    }
    return body;
  }

  Future<void> _connect() async {
    try {
      final token = await _storage.read(key: 'access_token');
      if (token == null || token.isEmpty)
        throw Exception('Sign in again to join this match.');
      final profileResponse = await _client.get(
        Uri.parse('$_baseUrl/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (profileResponse.statusCode < 200 ||
          profileResponse.statusCode >= 300) {
        throw Exception('Your session has expired. Sign in again.');
      }
      final profile = jsonDecode(profileResponse.body) as Map<String, dynamic>;
      _userId = profile['id']?.toString();
      final snapshot = await _getGame(token);
      if (!(snapshot['players'] as List<dynamic>).any(
        (p) => p is Map && p['userId'] == _userId,
      )) {
        throw Exception('This account is not a player in this match.');
      }
      if (!mounted) return;
      setState(() => _game = snapshot);
      final socket = io.io(
        _baseUrl,
        io.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .setAuth({'accessToken': token})
            .build(),
      );
      _socket = socket;
      socket.onConnect((_) {
        if (!mounted) return;
        setState(() {
          _connected = true;
          _error = null;
        });
        socket.emitWithAck(
          'game:join',
          {'gameId': widget.gameId},
          ack: (data) {
            if (data is Map && data['ok'] == true && data['game'] is Map) {
              _applySnapshot(Map<String, dynamic>.from(data['game'] as Map));
            } else if (data is Map && data['error'] is Map) {
              _showError(
                (data['error'] as Map)['message']?.toString() ??
                    'Could not join match.',
              );
            }
          },
        );
      });
      socket.onDisconnect((_) {
        if (mounted) setState(() => _connected = false);
      });
      socket.onConnectError((error) {
        if (mounted)
          setState(() {
            _connected = false;
            _error = 'Live connection interrupted. Reconnecting…';
          });
      });
      socket.on('game:state', (data) {
        if (data is Map) _applySnapshot(Map<String, dynamic>.from(data));
      });
      socket.on('game:error', (data) {
        if (data is Map)
          _showError(data['message']?.toString() ?? 'Game action failed.');
      });
      socket.connect();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _applySnapshot(Map<String, dynamic> snapshot) {
    if (!mounted) return;
    final currentVersion = _game?['version'] as int? ?? 0;
    final nextVersion = snapshot['version'] as int? ?? 0;
    if (nextVersion >= currentVersion) setState(() => _game = snapshot);
  }

  Future<void> _sendAction(String event, [Map<String, dynamic>? extra]) async {
    final game = _game;
    final socket = _socket;
    if (game == null ||
        socket == null ||
        !_connected ||
        _busy ||
        game['phase'] != 'active')
      return;
    setState(() => _busy = true);
    final payload = <String, dynamic>{
      'gameId': widget.gameId,
      'expectedVersion': game['version'],
      ...?extra,
    };
    var acknowledged = false;
    Timer? acknowledgementTimer;
    socket.emitWithAck(
      event,
      payload,
      ack: (data) async {
        acknowledged = true;
        acknowledgementTimer?.cancel();
        if (!mounted) return;
        if (data is Map && data['ok'] == true && data['game'] is Map) {
          _applySnapshot(Map<String, dynamic>.from(data['game'] as Map));
        } else if (data is Map && data['error'] is Map) {
          final message =
              (data['error'] as Map)['message']?.toString() ??
              'Action rejected.';
          _showError(message);
          await _reload();
        } else {
          _showError('The server returned an invalid response.');
          await _reload();
        }
        if (mounted) setState(() => _busy = false);
      },
    );
    acknowledgementTimer = Timer(const Duration(seconds: 12), () {
      if (acknowledged || !mounted) return;
      setState(() => _busy = false);
      _showError('The server did not acknowledge the action. Match state is being refreshed.');
      _reload();
    });
  }

  Future<void> _reload() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null) return;
    try {
      final snapshot = await _getGame(token);
      if (mounted)
        setState(() {
          _game = snapshot;
          _boardRevision++;
        });
    } catch (_) {}
  }

  void _onMove(Position from, Position to) {
    String square(Position position) =>
        '${String.fromCharCode(97 + position.col)}${8 - position.row}';
    _sendAction('game:move', {
      'move': {'from': square(from), 'to': square(to)},
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  int _remaining(String color) {
    final clock = _game?['clock'] as Map<String, dynamic>?;
    if (clock == null) return 0;
    final base =
        (color == 'w' ? clock['whiteRemainingMs'] : clock['blackRemainingMs'])
            as num? ??
        0;
    if (clock['activeColor'] != color || clock['lastStartedAt'] == null)
      return base.toInt();
    final started = (clock['lastStartedAt'] as num).toInt();
    return (base.toInt() - (_now - started)).clamp(0, 1 << 31);
  }

  String _clockLabel(int milliseconds) {
    final seconds = (milliseconds / 1000).ceil();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _socket?.emit('game:leave', {'gameId': widget.gameId});
    _socket?.dispose();
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    final players = game?['players'] as List<dynamic>? ?? const [];
    final mySeat =
        players
            .whereType<Map>()
            .cast<Map>()
            .where((p) => p['userId'] == _userId)
            .toList();
    final myColor =
        mySeat.isEmpty ? 'w' : mySeat.first['color']?.toString() ?? 'w';
    final opponent =
        players
            .whereType<Map>()
            .cast<Map>()
            .where((p) => p['userId'] != _userId)
            .toList();
    final opponentId =
        opponent.isEmpty ? 'Opponent' : opponent.first['userId'].toString();
    final opponentColor = myColor == 'w' ? 'b' : 'w';
    final fen =
        game?['fen']?.toString() ??
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    final completed = game?['phase'] == 'completed';
    if (completed && game != null) {
      return MatchResultScreen(
        gameId: widget.gameId,
        game: game,
        currentUserId: _userId,
      );
    }
    final activeColor =
        (game?['clock'] as Map<String, dynamic>?)?['activeColor'];
    final boardSize = (MediaQuery.sizeOf(context).width - 32).clamp(
      260.0,
      560.0,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live match'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 9,
                  color: _connected ? UndergroundColors.success : UndergroundColors.gold,
                ),
                const SizedBox(width: 6),
                Text(
                  _connected ? 'LIVE' : 'RECONNECTING',
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
      body:
          game == null
              ? Center(
                child:
                    _error == null
                        ? const CircularProgressIndicator(color: UndergroundColors.gold)
                        : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_error!, textAlign: TextAlign.center),
                        ),
              )
              : SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _playerBar(
                      opponentColor == 'w' ? 'WHITE' : 'BLACK',
                      opponentId,
                      _clockLabel(_remaining(opponentColor)),
                      activeColor == opponentColor,
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: ChessBoardWidget(
                        key: ValueKey(
                          '${game['version']}:$fen:$_boardRevision',
                        ),
                        game: ChessBoardInterface(fen: fen),
                        arbiter: FlutterArbiter(context: context),
                        playAs:
                            myColor == 'w'
                                ? PieceColor.white
                                : PieceColor.black,
                        rotateBoard: myColor == 'b',
                        boardSize: boardSize,
                        onMove: _onMove,
                        config: BoardThemeConfig(
                          boardColor: UndergroundColors.gold,
                          materialVariety: materialsResources.keys.first,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _playerBar(
                      myColor == 'w' ? 'WHITE' : 'BLACK',
                      _userId ?? 'You',
                      _clockLabel(_remaining(myColor)),
                      activeColor == myColor,
                    ),
                    const SizedBox(height: 16),
                    if (completed)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Match completed · ${(game['result'] as Map?)?['outcome'] ?? 'Result recorded'}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      )
                    else ...[
                      if (game['drawOfferBy'] != null &&
                          game['drawOfferBy'] != _userId)
                        FilledButton.tonal(
                          onPressed:
                              _busy
                                  ? null
                                  : () => _sendAction('game:draw:accept'),
                          child: const Text('Accept draw offer'),
                        ),
                      OutlinedButton.icon(
                        onPressed:
                            _busy || !_connected
                                ? null
                                : () => _sendAction('game:draw:claim'),
                        icon: const Icon(Icons.handshake_outlined),
                        label: const Text('Claim draw · threefold / 50-move'),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed:
                                  _busy || !_connected
                                      ? null
                                      : () => _sendAction('game:draw:offer'),
                              child: const Text('Offer draw'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed:
                                  _busy || !_connected
                                      ? null
                                      : () => _confirmResign(),
                              child: const Text('Resign'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: UndergroundColors.danger),
                        ),
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'Moves, clocks and match results are validated by the Chess Underground server.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: UndergroundColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
    );
  }

  Widget _playerBar(String color, String id, String clock, bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: active ? UndergroundColors.surfaceSoft : UndergroundColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? UndergroundColors.gold : Colors.white12,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$color · ${id.length > 12 ? id.substring(0, 8) : id}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            clock,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmResign() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Resign this match?'),
            content: const Text(
              'The server will record the result and settle the simulated stakes.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep playing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Resign'),
              ),
            ],
          ),
    );
    if (confirm == true) _sendAction('game:resign');
  }
}
