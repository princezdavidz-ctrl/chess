import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class MarketplaceApiException implements Exception {
  MarketplaceApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class MarketplaceApi {
  MarketplaceApi({http.Client? client, FlutterSecureStorage? storage})
    : _client = client ?? http.Client(),
      _storage = storage ?? const FlutterSecureStorage();

  static const _baseUrl = String.fromEnvironment(
    'CHESS_API_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );

  final http.Client _client;
  final FlutterSecureStorage _storage;
  Future<bool>? _refreshFuture;

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw MarketplaceApiException(
        'Sign in to view the challenge marketplace.',
      );
    }
    return token;
  }

  Future<http.Response> _send(
    String method,
    Uri uri,
    Map<String, String> headers, {
    Map<String, dynamic>? body,
  }) {
    switch (method) {
      case 'GET':
        return _client.get(uri, headers: headers);
      case 'POST':
        return _client.post(
          uri,
          headers: headers,
          body: jsonEncode(body ?? <String, dynamic>{}),
        );
      case 'PATCH':
        return _client.patch(
          uri,
          headers: headers,
          body: jsonEncode(body ?? <String, dynamic>{}),
        );
      default:
        throw MarketplaceApiException('Unsupported request method.');
    }
  }

  Future<bool> _refreshSession() {
    final activeRefresh = _refreshFuture;
    if (activeRefresh != null) return activeRefresh;
    final pending = _performRefresh();
    _refreshFuture = pending;
    return pending.whenComplete(() => _refreshFuture = null);
  }

  Future<bool> _performRefresh() async {
    final refreshToken = await _storage.read(key: 'refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) return false;
    try {
      final response = await _client.post(
        Uri.parse('$_baseUrl/auth/refresh'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'refreshToken': refreshToken}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await _storage.delete(key: 'access_token');
        await _storage.delete(key: 'refresh_token');
        return false;
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final accessToken = decoded['accessToken'];
      final rotatedRefreshToken = decoded['refreshToken'];
      if (accessToken is! String || rotatedRefreshToken is! String) {
        await _storage.delete(key: 'access_token');
        await _storage.delete(key: 'refresh_token');
        return false;
      }
      await _storage.write(key: 'access_token', value: accessToken);
      await _storage.write(key: 'refresh_token', value: rotatedRefreshToken);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    Future<http.Response> sendWithToken(String token) => _send(method, uri, {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    }, body: body);

    String token;
    try {
      token = await _token();
    } catch (_) {
      if (!await _refreshSession()) rethrow;
      token = await _token();
    }
    var response = await sendWithToken(token);
    if (response.statusCode == 401 && await _refreshSession()) {
      token = await _token();
      response = await sendWithToken(token);
    }
    final decoded =
        response.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MarketplaceApiException(
        decoded['message']?.toString() ??
            (response.statusCode == 401
                ? 'Your session expired. Sign in again.'
                : 'Request failed.'),
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _publicPost(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _client.post(
      Uri.parse('$_baseUrl$path'),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode(body),
    );
    final decoded =
        response.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MarketplaceApiException(
        decoded['message']?.toString() ?? 'Authentication request failed.',
      );
    }
    final accessToken = decoded['accessToken'];
    final refreshToken = decoded['refreshToken'];
    if (accessToken is String) {
      await _storage.write(key: 'access_token', value: accessToken);
    }
    if (refreshToken is String) {
      await _storage.write(key: 'refresh_token', value: refreshToken);
    }
    return decoded;
  }

  Future<void> login(String identifier, String password) async {
    await _publicPost('/auth/login', {
      'identifier': identifier,
      'password': password,
    });
  }

  Future<void> register({
    required String email,
    required String username,
    required String password,
  }) async {
    await _publicPost('/auth/register', {
      'email': email,
      'username': username,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> joinMatchmaking({
    required int initialTimeMs,
    int incrementMs = 0,
  }) => _request(
    'POST',
    '/matchmaking/join',
    body: {'initialTimeMs': initialTimeMs, 'incrementMs': incrementMs},
  );

  Future<Map<String, dynamic>> matchmakingStatus() =>
      _request('GET', '/matchmaking/status');

  Future<void> cancelMatchmaking() async {
    await _request('POST', '/matchmaking/cancel');
  }

  Future<void> logout() async {
    final refreshToken = await _storage.read(key: 'refresh_token');
    try {
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _client.post(
          Uri.parse('$_baseUrl/auth/logout'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'refreshToken': refreshToken}),
        );
      }
    } finally {
      await _storage.delete(key: 'access_token');
      await _storage.delete(key: 'refresh_token');
    }
  }

  Future<void> ensureWallet(String currencyCode) async {
    await _request('POST', '/wallet/$currencyCode');
  }

  Future<Map<String, dynamic>> wallet(String currencyCode) =>
      _request('GET', '/wallet/$currencyCode');

  Future<Map<String, dynamic>> initiateMpesaTopUp({
    required String phone,
    required int amountMinor,
  }) => _request(
    'POST',
    '/payments/mpesa/stk-push',
    body: {'phone': phone, 'amountMinor': amountMinor},
  );

  Future<List<Map<String, dynamic>>> challenges() async {
    final result = await _request('GET', '/challenges?currency=KES');
    return (result['challenges'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<void> addDevelopmentCredits(
    String currencyCode,
    int amountMinor,
  ) async {
    await _request(
      'POST',
      '/wallet/development-credits',
      body: {'currencyCode': currencyCode, 'amountMinor': amountMinor},
    );
  }

  Future<void> createChallenge({
    required int stakeMinor,
    required String currencyCode,
    required int initialTimeMs,
    required int incrementMs,
  }) async {
    await _request(
      'POST',
      '/challenges',
      body: {
        'stakeMinor': stakeMinor,
        'currencyCode': currencyCode,
        'initialTimeMs': initialTimeMs,
        'incrementMs': incrementMs,
      },
    );
  }

  Future<List<Map<String, dynamic>>> activeGames() async {
    final result = await _request('GET', '/games?limit=50');
    return (result['games'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> acceptChallenge(String challengeId) =>
      _request('POST', '/challenges/$challengeId/accept');

  Future<void> cancelChallenge(String challengeId) async {
    await _request('POST', '/challenges/$challengeId/cancel');
  }

  Future<List<Map<String, dynamic>>> myRatings() async {
    final result = await _request('GET', '/ratings/me');
    return (result['ratings'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> leaderboard(String category) async {
    final result = await _request(
      'GET',
      '/leaderboards?category=$category&limit=50',
    );
    return (result['players'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> matchHistory() async {
    final result = await _request('GET', '/games/history?limit=50');
    return (result['matches'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> playerProfile(String playerId) =>
      _request('GET', '/players/$playerId/profile');

  Future<Map<String, dynamic>> matchReplay(String gameId) =>
      _request('GET', '/games/$gameId/replay');

  Future<Map<String, dynamic>> currentProfile() => _request('GET', '/auth/me');

  Future<String> currentUserId() async {
    final result = await _request('GET', '/auth/me');
    return result['id']?.toString() ?? '';
  }

  Future<List<Map<String, dynamic>>> tournaments() async {
    final result = await _request('GET', '/tournaments');
    return (result['tournaments'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> tournament(String id) async {
    final result = await _request('GET', '/tournaments/$id');
    return Map<String, dynamic>.from(result['tournament'] as Map);
  }

  Future<Map<String, dynamic>> tournamentRegistration(String id) =>
      _request('GET', '/tournaments/$id/registration');

  Future<Map<String, dynamic>> registerForTournament(String id) =>
      _request('POST', '/tournaments/$id/register');

  Future<Map<String, dynamic>> withdrawFromTournament(String id) =>
      _request('POST', '/tournaments/$id/withdraw');

  Future<List<Map<String, dynamic>>> tournamentRounds(String id) async {
    final result = await _request('GET', '/tournaments/$id/rounds');
    return (result['rounds'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> tournamentStandings(String id) async {
    final result = await _request('GET', '/tournaments/$id/standings');
    return (result['standings'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<void> reportGame(
    String gameId,
    String category,
    String details,
  ) async {
    await _request(
      'POST',
      '/games/$gameId/reports',
      body: {'category': category, 'details': details},
    );
  }

  Future<void> disputeGame(
    String gameId,
    String category,
    String details,
  ) async {
    await _request(
      'POST',
      '/games/$gameId/disputes',
      body: {'category': category, 'details': details},
    );
  }

  Future<List<Map<String, dynamic>>> mySanctions() async {
    final result = await _request('GET', '/moderation/me');
    return (result['sanctions'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> moderationQueue() =>
      _request('GET', '/admin/moderation/queue?limit=50');

  Future<void> reviewReport(String id, String status, String note) async {
    await _request(
      'PATCH',
      '/admin/reports/$id',
      body: {'status': status, 'note': note},
    );
  }

  Future<void> reviewDispute(String id, String status, String note) async {
    await _request(
      'PATCH',
      '/admin/disputes/$id',
      body: {'status': status, 'note': note},
    );
  }

  Future<void> reviewSignal(String id, String status, String note) async {
    await _request(
      'PATCH',
      '/admin/signals/$id',
      body: {'status': status, 'note': note},
    );
  }

  Future<void> issueSanction(
    String playerId,
    String type,
    String reason, {
    int? durationHours,
  }) async {
    await _request(
      'POST',
      '/admin/players/$playerId/sanctions',
      body: {
        'type': type,
        'reason': reason,
        if (durationHours != null) 'durationHours': durationHours,
      },
    );
  }

  Future<void> revokeSanction(String id, String note) async {
    await _request('POST', '/admin/sanctions/$id/revoke', body: {'note': note});
  }

  void dispose() => _client.close();
}
