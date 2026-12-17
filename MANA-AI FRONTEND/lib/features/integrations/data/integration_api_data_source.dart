import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/api_endpoint.dart';
import '../../../core/storage/secure_key_value_store.dart';

class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;
}

class DeepResearchResult {
  const DeepResearchResult({
    required this.answer,
    required this.sources,
  });

  final String answer;
  final List<WebSearchResult> sources;
}

class GmailStatus {
  const GmailStatus({
    required this.configured,
    required this.connected,
    this.email,
  });

  final bool configured;
  final bool connected;
  final String? email;
}

class GmailMessage {
  const GmailMessage({
    required this.id,
    required this.from,
    required this.subject,
    required this.date,
    required this.snippet,
  });

  final String id;
  final String from;
  final String subject;
  final String date;
  final String snippet;
}

class IntegrationApiException implements Exception {
  const IntegrationApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class IntegrationApiDataSource {
  IntegrationApiDataSource({
    required ApiEndpoint endpoint,
    required http.Client client,
    required SecureKeyValueStore secureStorage,
  })  : _endpoint = endpoint,
        _client = client,
        _secureStorage = secureStorage;

  static const _timeout = Duration(seconds: 30);

  final ApiEndpoint _endpoint;
  final http.Client _client;
  final SecureKeyValueStore _secureStorage;

  Future<List<WebSearchResult>> searchWeb(String query) async {
    final payload = await _post('v1/tools/web-search', {'query': query});
    final results = payload['data'];
    if (results is! List) {
      throw const IntegrationApiException(
        'Web search returned an invalid response.',
      );
    }
    return results.map(_parseSearchResult).toList(growable: false);
  }

  Future<DeepResearchResult> research(String query) async {
    final payload = await _post('v1/tools/deep-research', {'query': query});
    final answer = payload['answer'];
    final sources = payload['sources'];
    if (answer is! String || sources is! List) {
      throw const IntegrationApiException(
        'Deep research returned an invalid response.',
      );
    }
    return DeepResearchResult(
      answer: answer,
      sources: sources.map(_parseSearchResult).toList(growable: false),
    );
  }

  Future<GmailStatus> gmailStatus() async {
    final payload = await _get('v1/gmail/status');
    if (payload['configured'] is! bool ||
        payload['connected'] is! bool ||
        (payload['email'] != null && payload['email'] is! String)) {
      throw const IntegrationApiException(
        'Gmail returned an invalid connection status.',
      );
    }
    return GmailStatus(
      configured: payload['configured']! as bool,
      connected: payload['connected']! as bool,
      email: payload['email'] as String?,
    );
  }

  Future<Uri> gmailAuthorizationUrl() async {
    final payload = await _get('v1/gmail/connect');
    final value = payload['authorizationUrl'];
    final uri = value is String ? Uri.tryParse(value) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'accounts.google.com') {
      throw const IntegrationApiException(
        'The Gmail authorization link was invalid.',
      );
    }
    return uri;
  }

  Future<List<GmailMessage>> searchGmail(String query) async {
    final payload = await _get(
      'v1/gmail/messages',
      queryParameters: {'q': query},
    );
    final messages = payload['messages'];
    if (messages is! List) {
      throw const IntegrationApiException(
        'Gmail returned an invalid message list.',
      );
    }
    return messages.map((message) {
      if (message is! Map<String, dynamic> ||
          message['id'] is! String ||
          message['from'] is! String ||
          message['subject'] is! String ||
          message['date'] is! String ||
          message['snippet'] is! String) {
        throw const IntegrationApiException(
          'Gmail returned invalid message details.',
        );
      }
      return GmailMessage(
        id: message['id']! as String,
        from: message['from']! as String,
        subject: message['subject']! as String,
        date: message['date']! as String,
        snippet: message['snippet']! as String,
      );
    }).toList(growable: false);
  }

  Future<void> disconnectGmail() async {
    await _request('DELETE', 'v1/gmail/connection');
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object> body,
  ) async {
    final token = await _accessToken();
    final request = http.Request('POST', _endpoint.resolve(path))
      ..headers.addAll({
        'accept': 'application/json',
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
      })
      ..body = jsonEncode(body);
    final response = await _send(request);
    return _decode(response);
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final response = await _request(
      'GET',
      path,
      queryParameters: queryParameters,
    );
    return _decode(response);
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final token = await _accessToken();
    final uri =
        _endpoint.resolve(path).replace(queryParameters: queryParameters);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'accept': 'application/json',
        'authorization': 'Bearer $token',
      });
    return _send(request);
  }

  Future<http.Response> _send(http.BaseRequest request) async {
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      final response =
          await http.Response.fromStream(streamed).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw IntegrationApiException(_errorMessage(response));
      }
      return response;
    } on TimeoutException {
      throw const IntegrationApiException(
        'The integration request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const IntegrationApiException(
        'The Mana AI integration service could not be reached.',
      );
    }
  }

  Future<String> _accessToken() async {
    final token = _secureStorage.readAccessTokenSync() ??
        await _secureStorage.read('auth.access_token');
    if (token == null || token.trim().isEmpty) {
      throw const IntegrationApiException('Sign in before using integrations.');
    }
    return token.trim();
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      throw const IntegrationApiException(
        'The integration service returned an invalid response.',
      );
    }
    throw const IntegrationApiException(
      'The integration service returned an invalid response.',
    );
  }

  WebSearchResult _parseSearchResult(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['title'] is! String ||
        value['url'] is! String ||
        value['snippet'] is! String) {
      throw const IntegrationApiException(
        'Search returned invalid source details.',
      );
    }
    return WebSearchResult(
      title: value['title']! as String,
      url: value['url']! as String,
      snippet: value['snippet']! as String,
    );
  }

  String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      final error = decoded is Map<String, dynamic> ? decoded['error'] : null;
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message']! as String;
      }
    } on FormatException {
      return 'Integration request failed (${response.statusCode}).';
    }
    return 'Integration request failed (${response.statusCode}).';
  }
}
