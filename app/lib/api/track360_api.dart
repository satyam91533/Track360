import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class Track360Api {
  Track360Api._();
  static final Track360Api instance = Track360Api._();
  static const String voiceSignalUrl = String.fromEnvironment('TRACK360_VOICE_SIGNAL_URL', defaultValue: '');
  static const String baseUrl = String.fromEnvironment(
    'TRACK360_API_BASE_URL',
    defaultValue: '',
  );
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _tokenKey = 'track360_access_token';
  static const String _refreshKey = 'track360_refresh_token';

  bool get isConfigured => baseUrl.trim().isNotEmpty;
  Future<bool> get isSignedIn async => (await _storage.read(key: _tokenKey)) != null;
  Future<String?> get accessToken => _storage.read(key: _tokenKey);
  Future<int?> get currentUserId async {
    final token = await _storage.read(key: _tokenKey);
    if (token == null) return null;
    try {
      final parts = token.split('.');
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return int.tryParse(payload['user_id'].toString());
    } catch (_) {
      return null;
    }
  }

  Uri _uri(String path) {
    if (!isConfigured) {
      throw Exception('Server URL is not configured in this build.');
    }
    return Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/${path.replaceFirst(RegExp(r'^/+'), '')}');
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth) {
      final token = await _storage.read(key: _tokenKey);
      if (token == null) throw Exception('Please sign in first.');
      headers['Authorization'] = 'Bearer $token';
    }
    final uri = _uri(path);
    Future<http.Response> send() {
      if (method == 'GET') return http.get(uri, headers: headers);
      if (method == 'POST') return http.post(uri, headers: headers, body: jsonEncode(body ?? {}));
      if (method == 'PATCH') return http.patch(uri, headers: headers, body: jsonEncode(body ?? {}));
      if (method == 'DELETE') return http.delete(uri, headers: headers);
      throw Exception('Unsupported request.');
    }

    var response = await send();
    if (auth && response.statusCode == 401) {
      final refresh = await _storage.read(key: _refreshKey);
      if (refresh != null) {
        final refreshResponse = await http.post(
          _uri('auth/token/refresh/'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'refresh': refresh}),
        );
        if (refreshResponse.statusCode == 200) {
          final tokenData = jsonDecode(refreshResponse.body) as Map<String, dynamic>;
          final newAccess = tokenData['access'] as String?;
          if (newAccess != null) {
            await _storage.write(key: _tokenKey, value: newAccess);
            headers['Authorization'] = 'Bearer $newAccess';
            response = await send();
          }
        } else {
          await signOut();
        }
      }
    }
    dynamic decoded;
    try {
      decoded = response.body.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
    } on FormatException {
      final contentType = response.headers['content-type'] ?? 'unknown';
      throw Exception(
        'Server returned an unexpected HTML/text response '
        '(HTTP ${response.statusCode}, ${contentType}). '
        'Please try again after the server is updated.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map
          ? (decoded['detail'] ?? decoded['non_field_errors'] ?? decoded).toString()
          : decoded.toString();
      throw Exception(message);
    }
    return decoded is Map<String, dynamic> ? decoded : {'items': decoded};
  }

  Future<void> signIn(String username, String password) async {
    final result = await _request('POST', 'auth/token/', body: {
      'username': username,
      'password': password,
    }, auth: false);
    final token = result['access'] as String?;
    final refresh = result['refresh'] as String?;
    if (token == null || refresh == null) throw Exception('The server did not return valid login tokens.');
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<void> register(String username, String email, String password) async {
    await _request('POST', 'auth/register/', body: {
      'username': username,
      'email': email,
      'password': password,
    }, auth: false);
    await signIn(username, password);
  }


  Future<Map<String, dynamic>> getMyProfile() => _request('GET', 'profile/');
  Future<Map<String, dynamic>> updateMyProfile({String? displayName, bool? phoneVisibleToFriends}) =>
      _request('PATCH', 'profile/', body: {
        if (displayName != null) 'display_name': displayName,
        if (phoneVisibleToFriends != null) 'phone_visible_to_friends': phoneVisibleToFriends,
      });

  Future<void> signInWithFirebasePhoneToken(String idToken) async {
    final result = await _request('POST', 'auth/phone/', body: {'id_token': idToken}, auth: false);
    final access = result['access'] as String?;
    final refresh = result['refresh'] as String?;
    if (access == null || refresh == null) {
      throw Exception('The server did not return valid phone login credentials.');
    }
    await _storage.write(key: _tokenKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<List<dynamic>> getLiveSpaces() async => (await _request('GET', 'spaces/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> createLiveSpace(String name, {int durationHours = 4}) =>
      _request('POST', 'spaces/', body: {'name': name, 'duration_hours': durationHours});
  Future<void> joinLiveSpace(String inviteCode) async =>
      _request('POST', 'spaces/join/', body: {'invite_code': inviteCode});
  Future<List<dynamic>> getLiveSpacePosts(int id) async =>
      (await _request('GET', 'spaces/$id/posts/'))['items'] as List<dynamic>;
  Future<void> addLiveSpacePost(int id, String body, {String type = 'message'}) async =>
      _request('POST', 'spaces/$id/posts/', body: {'body': body, 'post_type': type});

  Future<List<dynamic>> getLiveCircles() async => (await _request('GET', 'circles/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> createLiveCircle(String name, {int durationHours = 2}) =>
      _request('POST', 'circles/', body: {'name': name, 'duration_hours': durationHours});
  Future<void> joinLiveCircle(String inviteCode) async =>
      _request('POST', 'circles/join/', body: {'invite_code': inviteCode});
  Future<List<dynamic>> getCircleLocations(int id) async =>
      (await _request('GET', 'circles/$id/locations/'))['items'] as List<dynamic>;
  Future<void> updateCircleLocation(int id, double latitude, double longitude, {double? accuracy}) async =>
      _request('POST', 'circles/$id/locations/', body: {
        'latitude': latitude, 'longitude': longitude, 'accuracy_m': accuracy,
      });

  Future<List<dynamic>> getTogetherBoards() async => (await _request('GET', 'boards/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> createTogetherBoard(String title) =>
      _request('POST', 'boards/', body: {'title': title});
  Future<void> joinTogetherBoard(String inviteCode) async =>
      _request('POST', 'boards/join/', body: {'invite_code': inviteCode});
  Future<List<dynamic>> getBoardItems(int id) async =>
      (await _request('GET', 'boards/$id/items/'))['items'] as List<dynamic>;
  Future<void> addBoardItem(int id, String kind, Map<String, dynamic> content) async =>
      _request('POST', 'boards/$id/items/', body: {'kind': kind, 'content': content});
  Future<void> updateBoardItem(int boardId, int itemId, {bool? completed, Map<String, dynamic>? content}) async =>
      _request('PATCH', 'boards/$boardId/items/$itemId/', body: {
        if (completed != null) 'completed': completed,
        if (content != null) 'content': content,
      });

  Future<List<dynamic>> getTimeCapsules() async => (await _request('GET', 'capsules/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> createTimeCapsule({
    required String title, required String message, required DateTime unlockAt,
    String attachmentUrl = '', List<String> recipientUsernames = const [],
  }) => _request('POST', 'capsules/', body: {
    'title': title, 'message': message, 'unlock_at': unlockAt.toUtc().toIso8601String(),
    'attachment_url': attachmentUrl, 'recipient_usernames': recipientUsernames,
  });
  Future<Map<String, dynamic>> openTimeCapsule(int id) => _request('POST', 'capsules/$id/open/');

  Future<void> registerPushToken(String token, {String platform = 'android'}) async {
    await _request('POST', 'notifications/device/', body: {'token': token, 'platform': platform});
  }

  Future<void> unregisterPushToken(String token) async {
    await _request('DELETE', 'notifications/device/', body: {'token': token});
  }

  Future<void> signOut() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _refreshKey);
  }

  Future<void> submitLocation({
    required double latitude,
    required double longitude,
    double? accuracy,
    double? speedMps,
    double? heading,
  }) async {
    await _request('POST', 'location/', body: {
      'latitude': latitude,
      'longitude': longitude,
      'accuracy_m': accuracy,
      'speed_mps': speedMps,
      'heading': heading,
      'recorded_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<dynamic>> getChatContacts() async => (await _request('GET', 'chat/contacts/'))['items'] as List<dynamic>;
  Future<void> updateChatPresence({int? typingTo}) async {
    await _request('POST', 'chat/contacts/', body: {'typing_to': typingTo});
  }
  Future<void> heartbeatChatPresence() async {
    await _request('POST', 'chat/contacts/', body: {});
  }
  Future<List<dynamic>> getChatMessages(int peerId) async =>
      (await _request('GET', 'chat/messages/?peer_id=$peerId'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> sendChatMessage(int peerId, String body) async =>
      _request('POST', 'chat/messages/', body: {'peer_id': peerId, 'body': body});

  Future<List<dynamic>> getCallInvitations() async =>
      (await _request('GET', 'calls/invitations/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> createCallInvitation(int peerId, {bool video = false}) async =>
      _request('POST', 'calls/invitations/', body: {'peer_id': peerId, 'call_type': video ? 'video' : 'voice'});
  Future<Map<String, dynamic>> respondCallInvitation(int id, String action) async =>
      _request('POST', 'calls/invitations/$id/respond/', body: {'action': action});

  Future<Map<String, dynamic>> getVideoIce(int id) =>
      _request('GET', 'calls/invitations/$id/ice/').timeout(const Duration(seconds: 12));
  Future<Map<String, dynamic>> pollVideoSignals(int id, int after) =>
      _request('GET', 'calls/invitations/$id/signals/?after=$after').timeout(const Duration(seconds: 12));
  Future<void> sendVideoSignal(int id, Map<String, dynamic> signal) async {
    await _request('POST', 'calls/invitations/$id/signals/', body: signal)
        .timeout(const Duration(seconds: 12));
  }

  Future<List<dynamic>> getShares() async => (await _request('GET', 'shares/'))['items'] as List<dynamic>;
  Future<void> createShare(String username) async {
    await _request('POST', 'shares/', body: {'viewer_username': username});
  }
  Future<void> acceptShare(int id) async { await _request('POST', 'shares/$id/accept/'); }
  Future<void> rejectShare(int id) async { await _request('POST', 'shares/$id/reject/'); }
  Future<void> revokeShare(int id) async { await _request('POST', 'shares/$id/revoke/'); }
  Future<Map<String, dynamic>> getSharedLocation(int id) async => _request('GET', 'shares/$id/location/');

  Future<List<dynamic>> getGeofences() async => (await _request('GET', 'geofences/'))['items'] as List<dynamic>;
  Future<void> deleteGeofence(int id) async { await _request('DELETE', 'geofences/$id/'); }
  Future<void> createGeofence({
    required String name,
    required double latitude,
    required double longitude,
    required int radiusM,
  }) async {
    await _request('POST', 'geofences/', body: {
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'radius_m': radiusM,
      'enabled': true,
    });
  }

  Future<List<dynamic>> getAlerts() async => (await _request('GET', 'alerts/'))['items'] as List<dynamic>;
  Future<Map<String, dynamic>> getAlertPreferences() => _request('GET', 'alerts/preferences/');
  Future<void> updateAlertPreferences(int speedLimitKph) async {
    await _request('PATCH', 'alerts/preferences/', body: {'speed_limit_kph': speedLimitKph, 'enabled': true});
  }
  Future<void> acknowledgeAlert(int id) async { await _request('POST', 'alerts/$id/acknowledge/'); }
}
