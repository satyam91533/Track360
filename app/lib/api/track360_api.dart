import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class Track360Api {
  Track360Api._();
  static final Track360Api instance = Track360Api._();
  static const String baseUrl = String.fromEnvironment(
    'TRACK360_API_BASE_URL',
    defaultValue: '',
  );
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _tokenKey = 'track360_access_token';

  bool get isConfigured => baseUrl.trim().isNotEmpty;
  Future<bool> get isSignedIn async => (await _storage.read(key: _tokenKey)) != null;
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
    late http.Response response;
    if (method == 'GET') {
      response = await http.get(uri, headers: headers);
    } else if (method == 'POST') {
      response = await http.post(uri, headers: headers, body: jsonEncode(body ?? {}));
    } else if (method == 'PATCH') {
      response = await http.patch(uri, headers: headers, body: jsonEncode(body ?? {}));
    } else {
      throw Exception('Unsupported request.');
    }
    final decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? (decoded['detail'] ?? decoded['non_field_errors'] ?? decoded).toString() : decoded.toString();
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
    if (token == null) throw Exception('The server did not return an access token.');
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<void> register(String username, String email, String password) async {
    await _request('POST', 'auth/register/', body: {
      'username': username,
      'email': email,
      'password': password,
    }, auth: false);
    await signIn(username, password);
  }

  Future<void> signOut() => _storage.delete(key: _tokenKey);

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

  Future<List<dynamic>> getShares() async => (await _request('GET', 'shares/'))['items'] as List<dynamic>;
  Future<void> createShare(String username) async {
    await _request('POST', 'shares/', body: {'viewer_username': username});
  }
  Future<void> acceptShare(int id) async { await _request('POST', 'shares/$id/accept/'); }
  Future<void> revokeShare(int id) async { await _request('POST', 'shares/$id/revoke/'); }
  Future<Map<String, dynamic>> getSharedLocation(int id) async => _request('GET', 'shares/$id/location/');

  Future<List<dynamic>> getGeofences() async => (await _request('GET', 'geofences/'))['items'] as List<dynamic>;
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
