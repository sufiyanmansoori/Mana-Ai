import 'dart:typed_data';

class ChatAttachment {
  const ChatAttachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });

  static const maximumFileBytes = 4 * 1024 * 1024;
  static const maximumTotalBytes = 6 * 1024 * 1024;
  static const maximumFiles = 4;

  final String fileName;
  final String mimeType;
  final Uint8List bytes;
}
