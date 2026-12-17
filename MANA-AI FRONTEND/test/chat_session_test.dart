import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mana_ai_app/core/error/app_exception.dart';
import 'package:mana_ai_app/core/foundation/app_failure.dart';
import 'package:mana_ai_app/core/network/request_cancellation.dart';
import 'package:mana_ai_app/features/chat/data/datasources/chat_local_datasource.dart';
import 'package:mana_ai_app/features/chat/data/datasources/chat_remote_datasource.dart';
import 'package:mana_ai_app/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_attachment.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_message.dart';
import 'package:mana_ai_app/features/chat/domain/entities/stream_chunk_entity.dart';
import 'package:mana_ai_app/features/chat/domain/repositories/chat_conversation_repository.dart';
import 'package:mana_ai_app/features/chat/domain/usecases/send_message_usecase.dart';
import 'package:mana_ai_app/features/chat/presentation/controllers/chat_session_controller.dart';

void main() {
  test('streams deltas while persisting the complete exchange', () async {
    final local = _MemoryChatDataSource();
    final repository = _repository(local);
    final controller = _controller(repository);
    final observedAssistantContent = <String>[];
    controller.addListener(() {
      final assistantMessages = controller.messages
          .where((message) => message.role == ChatMessageRole.assistant);
      if (assistantMessages.isNotEmpty) {
        observedAssistantContent.add(assistantMessages.last.content);
      }
    });
    await controller.initialize();

    expect(
      await controller.sendMessage(content: '  Hello  ', model: 'mana-small'),
      isTrue,
    );
    expect(
      controller.messages.map((message) => message.content),
      ['Hello', 'Good morning'],
    );
    expect(
      observedAssistantContent,
      ['Good ', 'Good morning', 'Good morning'],
    );
    expect(
      local.messages.map((message) => message.content),
      ['Hello', 'Good morning'],
    );
    expect(controller.isGenerating, isFalse);
    controller.dispose();
  });

  test('retry replaces a partial answer and reuses the original attachments',
      () async {
    final local = _MemoryChatDataSource();
    final requestHistories = <List<ChatMessage>>[];
    final requestAttachments = <List<ChatAttachment>>[];
    final attachment = ChatAttachment(
      fileName: 'notes.txt',
      mimeType: 'text/plain',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    final repository = _repository(
      local,
      remote: _FakeRemote(
        (messages, cancellation, attachments) async* {
          requestHistories.add(List.of(messages));
          requestAttachments.add(List.of(attachments));
          if (requestHistories.length == 1) {
            yield const StreamChunkEntity(content: 'Partial response');
            throw const AppException(
              AppFailure(
                kind: FailureKind.unavailable,
                code: 'chat_stream_interrupted',
                message: 'The chat response could not be completed.',
                isRetryable: true,
              ),
            );
          }
          yield const StreamChunkEntity(content: 'Complete response');
          yield const StreamChunkEntity(isComplete: true);
        },
      ),
    );
    final controller = _controller(repository);
    await controller.initialize();

    expect(
      await controller.sendMessage(
        content: 'Explain this file',
        model: 'mana-small',
        attachments: [attachment],
      ),
      isFalse,
    );
    expect(controller.canRetry, isTrue);
    final originalUserMessage = controller.messages.first;
    expect(
      controller.messages.map((message) => message.content),
      ['Explain this file', 'Partial response'],
    );

    expect(await controller.retryLastMessage(), isTrue);

    expect(requestHistories, hasLength(2));
    expect(requestHistories.last, hasLength(1));
    expect(requestHistories.last.single.id, originalUserMessage.id);
    expect(requestHistories.last.single.content, 'Explain this file');
    expect(requestAttachments, [
      [attachment],
      [attachment],
    ]);
    expect(
      controller.messages.map((message) => message.content),
      ['Explain this file', 'Complete response'],
    );
    expect(local.messages, controller.messages);
    expect(controller.canRetry, isFalse);
    expect(controller.failure, isNull);
    controller.dispose();
  });

  test('keeps the user message and displays a service failure', () async {
    final local = _MemoryChatDataSource();
    final repository = _repository(
      local,
      remote: _FakeRemote(
        (messages, cancellation, _) async* {
          throw const AppException(
            AppFailure(
              kind: FailureKind.unavailable,
              code: 'offline',
              message: 'The chat service could not complete this request.',
              isRetryable: true,
            ),
          );
        },
      ),
    );
    final controller = _controller(repository);
    await controller.initialize();

    expect(
      await controller.sendMessage(content: 'Keep this', model: 'mana-small'),
      isFalse,
    );
    expect(controller.failure?.kind, FailureKind.unavailable);
    expect(controller.messages.single.content, 'Keep this');
    expect(local.messages.single.content, 'Keep this');
    expect(controller.isGenerating, isFalse);
    controller.dispose();
  });

  test('rejects invalid content without persisting an empty user turn',
      () async {
    final repository = _repository(_MemoryChatDataSource());
    final controller = _controller(repository);
    await controller.initialize();

    expect(
      await controller.sendMessage(content: ' \u0000 ', model: 'mana-small'),
      isFalse,
    );
    expect(controller.failure?.kind, FailureKind.validation);
    expect(controller.messages, isEmpty);
    controller.dispose();
  });

  test('editing a user message removes the old branch and regenerates it',
      () async {
    final local = _MemoryChatDataSource();
    final requestHistories = <List<ChatMessage>>[];
    final repository = _repository(
      local,
      remote: _FakeRemote(
        (messages, cancellation, _) async* {
          requestHistories.add(List.of(messages));
          yield const StreamChunkEntity(content: 'New answer');
          yield const StreamChunkEntity(isComplete: true);
        },
      ),
    );
    final controller = _controller(repository);
    await controller.initialize();

    await controller.sendMessage(content: 'First prompt', model: 'mana-small');
    await controller.sendMessage(content: 'Later prompt', model: 'mana-small');
    final originalUserMessage = controller.messages.first;

    expect(
      await controller.editMessage(
        messageId: originalUserMessage.id,
        content: 'Corrected prompt',
        model: 'mana-small',
      ),
      isTrue,
    );

    expect(requestHistories, hasLength(3));
    expect(requestHistories.last, hasLength(1));
    expect(requestHistories.last.single.id, originalUserMessage.id);
    expect(requestHistories.last.single.content, 'Corrected prompt');
    expect(controller.messages, hasLength(2));
    expect(controller.messages.first.id, originalUserMessage.id);
    expect(controller.messages.first.content, 'Corrected prompt');
    expect(controller.messages.last.content, 'New answer');
    expect(
      local.messages.map((message) => message.content),
      ['Corrected prompt', 'New answer'],
    );
    controller.dispose();
  });
}

ChatConversationRepository _repository(
  _MemoryChatDataSource local, {
  _FakeRemote? remote,
}) {
  return ChatConversationRepositoryImpl(
    localDataSource: local,
    remoteDataSource: remote ??
        _FakeRemote(
          (messages, cancellation, _) async* {
            yield const StreamChunkEntity(content: 'Good ');
            yield const StreamChunkEntity(content: 'morning');
            yield const StreamChunkEntity(isComplete: true);
          },
        ),
    clock: () => DateTime.utc(2026, 1, 1),
  );
}

ChatSessionController _controller(ChatConversationRepository repository) =>
    ChatSessionController(
      repository: repository,
      sendMessage: SendMessageUseCase(repository),
    );

final class _MemoryChatDataSource implements ChatLocalDataSource {
  List<ChatMessage> messages = [];

  @override
  Future<void> clearMessages(String conversationId) async {
    messages = [];
  }

  @override
  Future<List<ChatMessage>> loadMessages(String conversationId) async =>
      List.unmodifiable(messages);

  @override
  Future<void> saveMessages(
    String conversationId,
    List<ChatMessage> messages,
  ) async {
    this.messages = List.of(messages);
  }
}

final class _FakeRemote implements ChatRemoteDataSource {
  const _FakeRemote(this._stream);

  final Stream<StreamChunkEntity> Function(
    List<ChatMessage> messages,
    RequestCancellation cancellation,
    List<ChatAttachment> attachments,
  ) _stream;

  @override
  Stream<StreamChunkEntity> streamCompletion({
    required String model,
    required List<ChatMessage> messages,
    required RequestCancellation cancellation,
    List<ChatAttachment> attachments = const [],
  }) =>
      _stream(messages, cancellation, attachments);
}
