import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/api_endpoint.dart';
import '../../../core/storage/secure_key_value_store.dart';

class AccountProfile {
  const AccountProfile({
    required this.subject,
    required this.locale,
    required this.themeMode,
    required this.defaultModel,
  });

  final String subject;
  final String locale;
  final String themeMode;
  final String defaultModel;
}

class AccountManagementException implements Exception {
  const AccountManagementException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AccountManagementApiDataSource {
  AccountManagementApiDataSource({
    required ApiEndpoint endpoint,
    required http.Client client,
    required SecureKeyValueStore secureStorage,
  })  : _endpoint = endpoint,
        _client = client,
        _secureStorage = secureStorage;

  static const _requestTimeout = Duration(seconds: 12);

  final ApiEndpoint _endpoint;
  final http.Client _client;
  final SecureKeyValueStore _secureStorage;

  Future<AccountProfile> load() async {
    final me = await _request('GET', 'v1/me');
    final preferences = await _request('GET', 'v1/preferences');
    final subject = me['subject'];
    final data = preferences['data'];
    if (subject is! String || data is! Map<String, dynamic>) {
      throw const AccountManagementException(
        'The server returned invalid account information.',
      );
    }

    return AccountProfile(
      subject: subject,
      locale: _stringValue(data['locale'], 'en'),
      themeMode: _stringValue(data['theme_mode'], 'system'),
      defaultModel: _stringValue(data['default_model'], 'default'),
    );
  }

  Future<void> resetPreferences() async {
    await _request('DELETE', 'v1/preferences');
  }

  Future<Map<String, dynamic>> _request(String method, String path) async {
    final token = _secureStorage.readAccessTokenSync() ??
        await _secureStorage.read('auth.access_token');
    if (token == null || token.trim().isEmpty) {
      throw const AccountManagementException(
        'No authenticated Mana AI session is available.',
      );
    }

    http.Response response;
    try {
      final request = http.Request(method, _endpoint.resolve(path))
        ..headers.addAll({
          'accept': 'application/json',
          'authorization': 'Bearer ${token.trim()}',
        });
      final streamed = await _client.send(request).timeout(_requestTimeout);
      response = await http.Response.fromStream(streamed).timeout(
        _requestTimeout,
      );
    } on TimeoutException {
      throw const AccountManagementException(
        'Account information timed out. Please try again.',
      );
    } on http.ClientException {
      throw const AccountManagementException(
        'The Mana AI account service could not be reached.',
      );
    }

    if (response.statusCode == 204) return const {};
    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      payload = decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      throw const AccountManagementException(
        'The server returned an invalid account response.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = payload['error'];
      throw AccountManagementException(
        error is Map<String, dynamic> && error['message'] is String
            ? error['message'] as String
            : 'Account request failed.',
      );
    }
    return payload;
  }

  String _stringValue(Object? value, String fallback) {
    return value is String && value.isNotEmpty ? value : fallback;
  }
}
