import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mana_ai_app/app.dart';
import 'package:mana_ai_app/core/config/app_config.dart';
import 'package:mana_ai_app/core/error/app_exception.dart';
import 'package:mana_ai_app/core/foundation/app_failure.dart';
import 'package:mana_ai_app/core/l10n/generated/app_localizations.dart';
import 'package:mana_ai_app/features/chat/data/repositories/local_chat_repository.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_attachment.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_message.dart';
import 'package:mana_ai_app/features/chat/domain/repositories/chat_conversation_repository.dart';
import 'package:mana_ai_app/features/chat/presentation/pages/chat_page.dart';
import 'package:mana_ai_app/features/chat/domain/usecases/send_message_usecase.dart';
import 'package:mana_ai_app/features/chat/presentation/chat_controller.dart';
import 'package:mana_ai_app/features/chat/presentation/controllers/chat_session_controller.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ManaAiApp(
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: null,
        ),
        chatController: ChatController(LocalChatRepository()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders the Mana AI chat home and sends a local message',
      (tester) async {
    await pumpApp(tester);

    expect(find.text('Mana AI'), findsOneWidget);
    expect(find.text('Good to see you.'), findsOneWidget);
    expect(find.text('New chat'), findsOneWidget);
    expect(find.text('Images'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Local preview'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Hello Mana');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(find.text('Hello Mana'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the workspace appearance when remote chat is connected',
      (tester) async {
    final responseGate = Completer<void>();
    final repository = _WidgetConversationRepository(
      responseGate: responseGate,
    );
    final session = ChatSessionController(
      repository: repository,
      sendMessage: SendMessageUseCase(repository),
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(
      ManaAiApp(
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: null,
        ),
        chatController: ChatController(LocalChatRepository()),
        chatSessionController: session,
        modelIds: const ['model-a'],
        chatModel: 'model-a',
        initialConversationId: 'test-conversation',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Good to see you.'), findsOneWidget);
    expect(find.text('New chat'), findsOneWidget);
    expect(find.text('Upgrade'), findsNWidgets(2));
    expect(find.text('model-a'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Hello Mana');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
    expect(find.text('Hello from remote Mana AI'), findsNothing);
    responseGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Hello from remote Mana AI'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks Mana AI a question about selected assistant text',
      (tester) async {
    final repository = _WidgetConversationRepository();
    final session = ChatSessionController(
      repository: repository,
      sendMessage: SendMessageUseCase(repository),
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(
      ManaAiApp(
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: null,
        ),
        chatController: ChatController(LocalChatRepository()),
        chatSessionController: session,
        modelIds: const ['model-a'],
        chatModel: 'model-a',
        initialConversationId: 'selection-follow-up',
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'Initial question');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    final answerFinder = find.text('Hello from remote Mana AI');
    final answerRect = tester.getRect(answerFinder);
    final gesture = await tester.startGesture(
      Offset(answerRect.left + 2, answerRect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(
      Offset(
        answerRect.left + answerRect.width * 0.6,
        answerRect.center.dy,
      ),
    );
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ask Mana AI about selected text'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'Explain this part',
    );
    await tester.pump();
    await tester.tap(find.text('Ask').last);
    await tester.pumpAndSettle();

    final followUp = session.messages
        .where((message) => message.role == ChatMessageRole.user)
        .last;
    expect(followUp.content, contains('Explain this part'));
    expect(followUp.content, contains('Selected chat text:'));
    expect(followUp.content, contains('Hello from'));
    expect(
      session.messages
          .where((message) => message.role == ChatMessageRole.user)
          .length,
      2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('plus menu selects and sends files through remote chat',
      (tester) async {
    final attachmentBytes = Uint8List.fromList([
      0x89,
      0x50,
      0x4e,
      0x47,
      0x0d,
      0x0a,
      0x1a,
      0x0a,
    ]);
    final attachment = ChatAttachment(
      fileName: 'photo.png',
      mimeType: 'image/png',
      bytes: attachmentBytes,
    );
    final repository = _WidgetConversationRepository();
    final session = ChatSessionController(
      repository: repository,
      sendMessage: SendMessageUseCase(repository),
    );
    final controller = ChatController(LocalChatRepository());
    addTearDown(session.dispose);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ChatPage(
          controller: controller,
          chatSessionController: session,
          model: 'model-a',
          chatFilePicker: () async => FilePickerResult([
            PlatformFile(
              name: attachment.fileName,
              size: attachmentBytes.length,
              bytes: attachmentBytes,
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add photos & files'));
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Summarize this file');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(repository.receivedAttachments, hasLength(1));
    expect(repository.receivedAttachments.single.fileName, attachment.fileName);
    expect(repository.receivedAttachments.single.mimeType, attachment.mimeType);
    expect(repository.receivedAttachments.single.bytes, attachment.bytes);
    expect(
      session.messages.first.content,
      'Summarize this file',
    );

    await tester.tap(find.byTooltip('Add tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add from library'));
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retries an interrupted remote response from the chat banner',
      (tester) async {
    final repository =
        _WidgetConversationRepository(failAfterUserMessage: true);
    final session = ChatSessionController(
      repository: repository,
      sendMessage: SendMessageUseCase(repository),
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(
      ManaAiApp(
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: null,
        ),
        chatController: ChatController(LocalChatRepository()),
        chatSessionController: session,
        modelIds: const ['model-a'],
        chatModel: 'model-a',
        initialConversationId: 'test-conversation',
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'Hello Mana');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(
      session.messages
          .where((message) => message.role == ChatMessageRole.user)
          .length,
      1,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
    expect(
      find.text('The chat response could not be completed.'),
      findsOneWidget,
    );
    expect(find.text('Partial remote response'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Updated remote Mana AI response'), findsOneWidget);
    expect(find.text('Partial remote response'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(
      session.messages
          .where((message) => message.role == ChatMessageRole.user)
          .length,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps invalid input in the composer and announces the error',
      (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byType(TextField).last, 'bad\u0000input');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(
      find.text('Message contains unsupported control characters.'),
      findsOneWidget,
    );
    expect(find.text('bad\u0000input'), findsOneWidget);
  });

  testWidgets('starts a separate conversation and keeps the previous one',
      (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byType(TextField).last, 'First conversation');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New chat').first);
    await tester.pumpAndSettle();
    expect(find.text('Good to see you.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Second conversation');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(find.text('First conversation'), findsOneWidget);
    expect(find.text('Second conversation'), findsNWidgets(2));

    final firstConversation = find.text('First conversation').first;
    await tester.ensureVisible(firstConversation);
    await tester.pumpAndSettle();
    await tester.tap(firstConversation);
    await tester.pumpAndSettle();
    expect(find.text('First conversation'), findsNWidgets(2));
  });

  testWidgets('searches recent conversations from the sidebar', (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byType(TextField).last, 'Project launch plan');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search chats').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'launch');
    await tester.pumpAndSettle();

    expect(find.text('Project launch plan'), findsOneWidget);
    expect(find.text('Search results'), findsOneWidget);
  });

  testWidgets('shows backend setup instead of claiming unavailable tools work',
      (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();

    expect(find.text('Images'), findsWidgets);
    expect(find.text('Backend setup required'), findsOneWidget);
    expect(
      find.textContaining('Connect a secure image generation service'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the chat workspace usable on a narrow viewport',
      (tester) async {
    tester.view.physicalSize = const Size(560, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpApp(tester);
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    expect(find.text('Good to see you.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Open navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Images'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

final class _WidgetConversationRepository
    implements ChatConversationRepository {
  _WidgetConversationRepository({
    this.failAfterUserMessage = false,
    this.responseGate,
  });

  final bool failAfterUserMessage;
  final Completer<void>? responseGate;
  final _messages = <ChatMessage>[];
  List<ChatAttachment> receivedAttachments = [];
  bool _isGenerating = false;
  bool _hasFailed = false;

  @override
  List<ChatMessage> get messages => List.unmodifiable(_messages);

  @override
  bool get isGenerating => _isGenerating;

  @override
  Future<void> initialize() async {}

  @override
  Stream<ChatMessage> sendMessage({
    required String content,
    required String model,
    List<ChatAttachment> attachments = const [],
  }) async* {
    _isGenerating = true;
    receivedAttachments = List.of(attachments);
    final now = DateTime.now();
    final userMessage = ChatMessage(
      id: 'remote-user',
      role: ChatMessageRole.user,
      content: content,
      createdAt: now,
    );
    _messages.add(userMessage);
    yield userMessage;
    if (failAfterUserMessage && !_hasFailed) {
      _hasFailed = true;
      final partialMessage = ChatMessage(
        id: 'remote-partial',
        role: ChatMessageRole.assistant,
        content: 'Partial remote response',
        createdAt: now,
      );
      _messages.add(partialMessage);
      yield partialMessage;
      _isGenerating = false;
      throw const AppException(
        AppFailure(
          kind: FailureKind.unavailable,
          code: 'chat_stream_interrupted',
          message: 'The chat response could not be completed.',
          isRetryable: true,
        ),
      );
    }
    if (responseGate != null) await responseGate!.future;

    final assistantMessage = ChatMessage(
      id: 'remote-assistant',
      role: ChatMessageRole.assistant,
      content: 'Hello from remote Mana AI',
      createdAt: now,
    );
    _messages.add(assistantMessage);
    yield assistantMessage;
    _isGenerating = false;
  }

  @override
  Stream<ChatMessage> editMessage({
    required String messageId,
    required String content,
    required String model,
    List<ChatAttachment> attachments = const [],
  }) async* {
    _isGenerating = true;
    try {
      final index = _messages.indexWhere(
        (message) => message.id == messageId,
      );
      if (index < 0 || _messages[index].role != ChatMessageRole.user) {
        throw ArgumentError.value(messageId, 'messageId');
      }

      final editedMessage = ChatMessage(
        id: messageId,
        role: ChatMessageRole.user,
        content: content,
        createdAt: DateTime.now(),
      );
      _messages.removeRange(index, _messages.length);
      _messages.add(editedMessage);
      yield editedMessage;
      if (responseGate != null) await responseGate!.future;
      final assistantMessage = ChatMessage(
        id: 'remote-assistant-edited',
        role: ChatMessageRole.assistant,
        content: 'Updated remote Mana AI response',
        createdAt: DateTime.now(),
      );
      _messages.add(assistantMessage);
      yield assistantMessage;
    } finally {
      _isGenerating = false;
    }
  }

  @override
  void stopGeneration() {
    _isGenerating = false;
  }

  @override
  Future<void> clearMessages() async {
    _messages.clear();
  }
}
