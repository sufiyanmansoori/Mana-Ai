import '../entities/chat_message.dart';
import '../entities/chat_attachment.dart';

abstract interface class ChatConversationRepository {
  List<ChatMessage> get messages;

  bool get isGenerating;

  Future<void> initialize();

  Stream<ChatMessage> sendMessage({
    required String content,
    required String model,
    List<ChatAttachment> attachments = const [],
  });

  Stream<ChatMessage> editMessage({
    required String messageId,
    required String content,
    required String model,
    List<ChatAttachment> attachments = const [],
  });

  void stopGeneration();

  Future<void> clearMessages();
}
