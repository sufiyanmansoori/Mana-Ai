import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../core/config/api_endpoint.dart';
import '../../../core/storage/secure_key_value_store.dart';

class LibraryFile {
  const LibraryFile({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    required this.createdAt,
  });

  final String id;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final DateTime createdAt;
}

class LibraryApiException implements Exception {
  const LibraryApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LibraryApiDataSource {
  LibraryApiDataSource({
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

  Future<List<LibraryFile>> listFiles() async {
    final response = await _request('GET', 'v1/library/files');
    final files = response['files'];
    if (files is! List) {
      throw const LibraryApiException(
        'The library returned an invalid file list.',
      );
    }
    return files.map((item) {
      if (item is! Map<String, dynamic> ||
          item['id'] is! String ||
          item['file_name'] is! String ||
          item['mime_type'] is! String ||
          item['byte_size'] is! num ||
          item['created_at'] is! String) {
        throw const LibraryApiException(
          'The library returned invalid file information.',
        );
      }
      final createdAt = DateTime.tryParse(item['created_at']! as String);
      if (createdAt == null) {
        throw const LibraryApiException(
          'The library returned an invalid upload date.',
        );
      }
      return LibraryFile(
        id: item['id']! as String,
        fileName: item['file_name']! as String,
        mimeType: item['mime_type']! as String,
        byteSize: (item['byte_size']! as num).toInt(),
        createdAt: createdAt,
      );
    }).toList(growable: false);
  }

  Future<void> upload({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final token = await _accessToken();
    final request = http.Request('POST', _endpoint.resolve('v1/library/files'))
      ..headers.addAll({
        'accept': 'application/json',
        'authorization': 'Bearer $token',
        'content-type': 'application/octet-stream',
        'x-file-name': Uri.encodeComponent(fileName),
        'x-file-mime-type': mimeType,
      })
      ..bodyBytes = bytes;
    await _send(request);
  }

  Future<Uint8List> download(String id) async {
    final token = await _accessToken();
    final request =
        http.Request('GET', _endpoint.resolve('v1/library/files/$id'))
          ..headers.addAll({
            'authorization': 'Bearer $token',
          });
    final response = await _send(request);
    return Uint8List.fromList(response.bodyBytes);
  }

  Future<void> delete(String id) async {
    final token = await _accessToken();
    final request = http.Request(
      'DELETE',
      _endpoint.resolve('v1/library/files/$id'),
    )..headers['authorization'] = 'Bearer $token';
    await _send(request);
  }

  Future<Map<String, dynamic>> _request(String method, String path) async {
    final token = await _accessToken();
    final request = http.Request(method, _endpoint.resolve(path))
      ..headers.addAll({
        'accept': 'application/json',
        'authorization': 'Bearer $token',
      });
    final response = await _send(request);
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      throw const LibraryApiException(
        'The library returned an invalid response.',
      );
    }
    throw const LibraryApiException(
      'The library returned an invalid response.',
    );
  }

  Future<http.Response> _send(http.BaseRequest request) async {
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      final response =
          await http.Response.fromStream(streamed).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LibraryApiException(_errorMessage(response));
      }
      return response;
    } on TimeoutException {
      throw const LibraryApiException(
        'The library request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const LibraryApiException(
        'The Mana AI file library could not be reached.',
      );
    }
  }

  Future<String> _accessToken() async {
    final token = _secureStorage.readAccessTokenSync() ??
        await _secureStorage.read('auth.access_token');
    if (token == null || token.trim().isEmpty) {
      throw const LibraryApiException('Sign in before using the file library.');
    }
    return token.trim();
  }

  String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      final error = decoded is Map<String, dynamic> ? decoded['error'] : null;
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message']! as String;
      }
    } on FormatException {
      return 'The library request failed (${response.statusCode}).';
    }
    return 'The library request failed (${response.statusCode}).';
  }
}
