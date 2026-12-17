import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mana_ai_app/core/config/api_endpoint.dart';
import 'package:mana_ai_app/core/storage/secure_key_value_store.dart';
import 'package:mana_ai_app/features/integrations/data/integration_api_data_source.dart';
import 'package:mana_ai_app/features/library/data/library_api_data_source.dart';

void main() {
  test('Gmail search uses an encoded query and returns only message metadata',
      () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/gmail/messages');
      expect(
        request.url.queryParameters['q'],
        'from:person@example.com subject:hello',
      );
      expect(request.headers['authorization'], 'Bearer access-token');
      return http.Response(
        jsonEncode({
          'email': 'user@example.com',
          'messages': [
            {
              'id': 'message-1',
              'from': 'person@example.com',
              'subject': 'Hello',
              'date': 'Mon, 1 Jan 2026 10:00:00 +0000',
              'snippet': 'A matching message.',
            },
          ],
        }),
        200,
      );
    });
    final source = IntegrationApiDataSource(
      endpoint: ApiEndpoint('https://api.example.test'),
      client: client,
      secureStorage: _FakeSecureStorage(),
    );

    final messages = await source.searchGmail(
      'from:person@example.com subject:hello',
    );
    expect(messages.single.subject, 'Hello');
    expect(messages.single.snippet, 'A matching message.');
    client.close();
  });

  test('library uploads binary bytes with encoded filename and MIME metadata',
      () async {
    final content = Uint8List.fromList([0x50, 0x44, 0x46, 0x2d]);
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/library/files');
      expect(request.headers['authorization'], 'Bearer access-token');
      expect(request.headers['content-type'], 'application/octet-stream');
      expect(request.headers['x-file-name'], Uri.encodeComponent('résumé.pdf'));
      expect(request.headers['x-file-mime-type'], 'application/pdf');
      expect(request.bodyBytes, content);
      return http.Response('{}', 201);
    });
    final source = LibraryApiDataSource(
      endpoint: ApiEndpoint('https://api.example.test'),
      client: client,
      secureStorage: _FakeSecureStorage(),
    );

    await source.upload(
      fileName: 'résumé.pdf',
      mimeType: 'application/pdf',
      bytes: content,
    );
    client.close();
  });
}

final class _FakeSecureStorage implements SecureKeyValueStore {
  @override
  String? readAccessTokenSync() => 'access-token';

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}

  @override
  Future<void> deleteAll() async {}
}
