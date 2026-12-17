import 'dart:convert';

import '../../../../core/error/app_exception.dart';
import '../../../../core/foundation/app_failure.dart';
import '../../domain/entities/stream_chunk_entity.dart';

final class StreamChunkModel {
  const StreamChunkModel({
    this.content = '',
    this.isComplete = false,
  });

  factory StreamChunkModel.fromEventData(String data) {
    if (data.trim() == '[DONE]') {
      return const StreamChunkModel(isComplete: true);
    }

    final decoded = jsonDecode(data);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The chat stream event is invalid.');
    }
    final error = decoded['error'];
    if (error != null) {
      final code = error is Map<String, dynamic> && error['code'] is String
          ? error['code'] as String
          : null;
      throw AppException(_failureForProviderError(code));
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      return const StreamChunkModel();
    }

    final firstChoice = choices.first;
    if (firstChoice is! Map<String, dynamic>) {
      throw const FormatException('The chat stream choice is invalid.');
    }
    final delta = firstChoice['delta'];
    if (delta is! Map<String, dynamic>) {
      throw const FormatException('The chat stream delta is invalid.');
    }

    final content = delta['content'];
    if (content != null && content is! String) {
      throw const FormatException('The chat stream content is invalid.');
    }
    return StreamChunkModel(
      content: content as String? ?? '',
      isComplete: firstChoice['finish_reason'] != null,
    );
  }

  final String content;
  final bool isComplete;

  StreamChunkEntity toEntity() => StreamChunkEntity(
        content: content,
        isComplete: isComplete,
      );

  static AppFailure _failureForProviderError(String? code) {
    return switch (code) {
      'ai_provider_timeout' || 'ai_provider_stream_timeout' => const AppFailure(
          kind: FailureKind.timeout,
          code: 'ai_provider_timeout',
          message: 'AI response timed out. Please try again.',
          isRetryable: true,
        ),
      'ai_provider_busy' || 'ai_provider_rate_limited' => const AppFailure(
          kind: FailureKind.rateLimited,
          code: 'ai_provider_busy',
          message: 'The AI service is busy. Please wait a moment and retry.',
          isRetryable: true,
        ),
      'ai_provider_not_configured' => const AppFailure(
          kind: FailureKind.unavailable,
          code: 'ai_provider_not_configured',
          message: 'Add the AI provider key to the backend server environment. '
              'Do not put provider keys in the Flutter app.',
        ),
      'vision_not_supported' => const AppFailure(
          kind: FailureKind.server,
          code: 'vision_not_supported',
          message: 'The selected AI provider cannot process images. Choose a '
              'vision-enabled provider or remove the image attachment.',
        ),
      'ai_provider_unavailable' ||
      'ai_provider_stream_disconnected' ||
      'chat_stream_incomplete' ||
      'chat_stream_failed' =>
        const AppFailure(
          kind: FailureKind.unavailable,
          code: 'ai_provider_unavailable',
          message: 'The AI connection was interrupted. Please try again.',
          isRetryable: true,
        ),
      _ => const AppFailure(
          kind: FailureKind.server,
          code: 'chat_stream_failed',
          message: 'The AI could not finish this response. Please try again.',
          isRetryable: true,
        ),
    };
  }
}
