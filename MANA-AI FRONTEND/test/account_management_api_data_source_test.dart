import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mana_ai_app/core/config/api_endpoint.dart';
import 'package:mana_ai_app/core/storage/secure_key_value_store.dart';
import 'package:mana_ai_app/features/account/data/account_management_api_data_source.dart';

void main() {
  test('loads authenticated identity and preferences', () async {
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer access-token');
      if (request.url.path == '/v1/me') {
        return http.Response(jsonEncode({'subject': 'local-user'}), 200);
      }
      expect(request.url.path, '/v1/preferences');
      return http.Response(
        jsonEncode({
          'data': {
            'locale': 'en',
            'theme_mode': 'dark',
            'default_model': 'qwen2.5:7b',
          },
        }),
        200,
      );
    });
    final source = AccountManagementApiDataSource(
      endpoint: ApiEndpoint('https://api.example.test'),
      client: client,
      secureStorage: _FakeSecureStorage(),
    );

    final profile = await source.load();

    expect(profile.subject, 'local-user');
    expect(profile.locale, 'en');
    expect(profile.themeMode, 'dark');
    expect(profile.defaultModel, 'qwen2.5:7b');
    client.close();
  });

  test('resets preferences using the authenticated endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'DELETE');
      expect(request.url.path, '/v1/preferences');
      expect(request.headers['authorization'], 'Bearer access-token');
      return http.Response('', 204);
    });
    final source = AccountManagementApiDataSource(
      endpoint: ApiEndpoint('https://api.example.test'),
      client: client,
      secureStorage: _FakeSecureStorage(),
    );

    await expectLater(source.resetPreferences(), completes);
    client.close();
  });

  test('reports missing authentication instead of showing a connected account',
      () async {
    final source = AccountManagementApiDataSource(
      endpoint: ApiEndpoint('https://api.example.test'),
      client: MockClient((_) async => http.Response('', 500)),
      secureStorage: _FakeSecureStorage(token: null),
    );

    await expectLater(
      source.load(),
      throwsA(
        isA<AccountManagementException>().having(
          (error) => error.message,
          'message',
          contains('No authenticated Mana AI session'),
        ),
      ),
    );
  });
}

final class _FakeSecureStorage implements SecureKeyValueStore {
  _FakeSecureStorage({this.token = 'access-token'});

  final String? token;

  @override
  String? readAccessTokenSync() => token;

  @override
  Future<String?> read(String key) async => token;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}

  @override
  Future<void> deleteAll() async {}
}
