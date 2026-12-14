import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

/// Authenticated transport for server-authoritative online chess sessions.
class ChessRealtimeClient {
  ChessRealtimeClient({required this.serverUrl, required this.accessToken});

  final String serverUrl;
  final String accessToken;
  final StreamController<Map<String, dynamic>> _states =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _errors =
      StreamController<Map<String, dynamic>>.broadcast();

  IO.Socket? _socket;
  String? _joinedGameId;

  Stream<Map<String, dynamic>> get states => _states.stream;
  Stream<Map<String, dynamic>> get errors => _errors.stream;
  bool get isConnected => _socket?.connected ?? false;

  void connect() {
    if (_socket != null) return;
    final socket = IO.io(
      serverUrl,
      IO.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'accessToken': accessToken})
          .disableAutoConnect()
          .build(),
    );
    _socket = socket;
    socket.onConnect((_) {
      final gameId = _joinedGameId;
      if (gameId != null) joinGame(gameId);
    });
    socket.on('game:state', (dynamic value) {
      final snapshot = _asMap(value);
      if (snapshot != null) _states.add(snapshot);
    });
    socket.on('game:error', (dynamic value) {
      final error = _asMap(value);
      if (error != null) _errors.add(error);
    });
    socket.onConnectError((dynamic value) {
      _errors.add({'code': 'CONNECTION_ERROR', 'message': value.toString()});
    });
    socket.connect();
  }

  void joinGame(String gameId) {
    _joinedGameId = gameId;
    if (isConnected) _socket!.emit('game:join', {'gameId': gameId});
  }

  void submitMove({
    required String gameId,
    required int expectedVersion,
    required String from,
    required String to,
    String? promotion,
  }) {
    _requireJoined(gameId);
    _socket!.emit('game:move', {
      'gameId': gameId,
      'expectedVersion': expectedVersion,
      'move': {
        'from': from,
        'to': to,
        if (promotion != null) 'promotion': promotion,
      },
    });
  }

  void offerDraw({required String gameId, required int expectedVersion}) =>
      _sendVersioned('game:draw:offer', gameId, expectedVersion);

  void acceptDraw({required String gameId, required int expectedVersion}) =>
      _sendVersioned('game:draw:accept', gameId, expectedVersion);

  void resign({required String gameId, required int expectedVersion}) =>
      _sendVersioned('game:resign', gameId, expectedVersion);

  void leaveGame(String gameId) {
    if (_joinedGameId == gameId) _joinedGameId = null;
    if (isConnected) _socket!.emit('game:leave', {'gameId': gameId});
  }

  void _sendVersioned(String event, String gameId, int version) {
    _requireJoined(gameId);
    _socket!.emit(event, {'gameId': gameId, 'expectedVersion': version});
  }

  void _requireJoined(String gameId) {
    if (!isConnected || _joinedGameId != gameId) {
      throw StateError('Connect and join this game before sending an action.');
    }
  }

  Map<String, dynamic>? _asMap(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;

  Future<void> dispose() async {
    _socket?.dispose();
    _socket = null;
    _joinedGameId = null;
    await _states.close();
    await _errors.close();
  }
}
