import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mana_ai_app/core/services/secure_id_generator.dart';

import '../../../../core/l10n/generated/app_localizations.dart';
import '../../data/repositories/local_chat_repository.dart';
import '../../domain/entities/chat_attachment.dart';
import '../../domain/entities/chat_message.dart';
import '../chat_controller.dart';
import '../controllers/chat_session_controller.dart';
import '../widgets/auto_scroll_message_list.dart';
import '../widgets/message_composer.dart';
import '../widgets/memory_detail_panel.dart';
import '../widgets/workspace_sidebar.dart';
import '../widgets/composer_tools_menu.dart';
import '../../../admin/presentation/controllers/feature_flags_controller.dart';
import '../../../admin/presentation/pages/feature_page.dart';
import '../../../account/data/account_management_api_data_source.dart';
import '../../../account/presentation/account_management_dialog.dart';
import '../../../image_generation/data/datasources/image_generation_api_data_source.dart';
import '../../../image_generation/presentation/pages/image_generation_workspace.dart';
import '../../../search_history/data/search_history_api_data_source.dart';
import '../../../library/data/library_api_data_source.dart';
import '../../../library/presentation/library_page.dart';
import '../../../integrations/data/integration_api_data_source.dart';
import '../../../search_history/presentation/search_history_page.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    required this.controller,
    this.chatSessionController,
    this.createChatSession,
    this.initialConversationId,
    this.model = 'gpt-4o-mini',
    this.models = const [],
    this.startupMessage,
    this.accountManagementDataSource,
    this.adminFeatureFlagsController,
    this.imageGenerationDataSource,
    this.searchHistoryDataSource,
    this.libraryDataSource,
    this.integrationDataSource,
    this.chatFilePicker,
    super.key,
  });

  final ChatController controller;
  final ChatSessionController? chatSessionController;
  final ChatSessionController Function(String conversationId)?
      createChatSession;
  final String? initialConversationId;
  final String model;
  final List<String> models;
  final String? startupMessage;
  final AccountManagementApiDataSource? accountManagementDataSource;
  final AdminFeatureFlagsController? adminFeatureFlagsController;
  final ImageGenerationApiDataSource? imageGenerationDataSource;
  final SearchHistoryApiDataSource? searchHistoryDataSource;
  final LibraryApiDataSource? libraryDataSource;
  final IntegrationApiDataSource? integrationDataSource;
  final Future<FilePickerResult?> Function()? chatFilePicker;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  static const _compactBreakpoint = 600.0;
  static const _desktopBreakpoint = 1200.0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final List<SidebarConversation> _conversations = [];
  late SidebarConversation _activeConversation;
  late String _selectedModel;
  String _selectedSection = 'Chat';
  bool _sidebarCollapsed = false;
  bool _showConversation = false;
  bool _hasSampleMemory = true;
  bool _showStartupMessage = true;
  List<ChatAttachment> _selectedFiles = [];

  @override
  void initState() {
    super.initState();
    _activeConversation = _ConversationEntry(
      id: widget.initialConversationId ?? 'current',
      controller: widget.controller,
      ownsController: false,
      sessionController: widget.chatSessionController,
    );
    _conversations.add(_activeConversation);
    _selectedModel = widget.model;
  }

  @override
  void dispose() {
    for (final conversation in _conversations) {
      if (conversation.ownsController) conversation.controller.dispose();
    }
    super.dispose();
  }

  bool _sendMessage(String content) {
    if (_selectedFiles.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selected files are not uploaded in local preview. Remove the '
            'file chips before sending this text-only message.',
          ),
        ),
      );
      return false;
    }
    final sent = _activeConversation.controller.sendMessage(content);
    if (!sent) return false;

    setState(() {
      _selectedSection = 'Chat';
      _showConversation = true;
      _activeConversation.recordMessage(content);
    });
    unawaited(_saveChatSearch(content));
    return true;
  }

  Future<bool> _sendRemoteMessage(
    String content, {
    VoidCallback? onAccepted,
  }) async {
    final session = _activeConversation.sessionController;
    if (session == null) {
      final sent = _sendMessage(content);
      if (sent) onAccepted?.call();
      return sent;
    }

    final previousMessageCount = session.messages.length;
    setState(() {
      _selectedSection = 'Chat';
      _showConversation = true;
    });
    final sent = await session.sendMessage(
      content: content,
      model: _selectedModel,
      attachments: _selectedFiles,
      onAccepted: onAccepted,
    );
    if (!mounted) return sent;

    final addedUserMessage = session.messages
        .skip(previousMessageCount)
        .any((message) => message.role == ChatMessageRole.user);
    if (addedUserMessage) {
      _activeConversation.controller.sendMessage(content);
      _activeConversation.recordMessage(content);
      _selectedFiles = [];
    }
    if (sent || addedUserMessage) {
      unawaited(_saveChatSearch(content));
    }
    setState(() {});
    return sent || addedUserMessage;
  }

  void _askAboutSelection(String prompt) {
    if (_selectedFiles.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Remove pending files before asking about selected chat text.',
          ),
        ),
      );
      return;
    }
    if (_activeConversation.sessionController?.isGenerating == true) return;

    final session = _activeConversation.sessionController;
    if (session == null) {
      _sendMessage(prompt);
    } else {
      unawaited(_sendRemoteMessage(prompt));
    }
  }

  Future<bool> _editMessage(String messageId, String content) async {
    final session = _activeConversation.sessionController;
    if (session == null || session.isGenerating) return false;

    final edited = await session.editMessage(
      messageId: messageId,
      content: content,
      model: _selectedModel,
    );
    if (edited) unawaited(_saveChatSearch(content));
    return edited;
  }

  Future<void> _saveChatSearch(String content) async {
    final dataSource = widget.searchHistoryDataSource;
    if (dataSource == null) return;
    try {
      await dataSource.save(
        query: content,
        searchType: 'ai_chat',
        source: 'chat_composer',
        conversationId: _activeConversation.id,
        status: 'submitted',
        idempotencyKey: SecureIdGenerator().nextUuid(),
      );
    } catch (_) {
      // Search history synchronization must not block or fail chat delivery.
    }
  }

  void _startNewChat() {
    final conversationId = widget.createChatSession == null
        ? null
        : SecureIdGenerator().nextUuid();
    final sessionController = conversationId == null
        ? null
        : widget.createChatSession!(conversationId);
    final conversation = _ConversationEntry(
      id: conversationId ?? 'local-${DateTime.now().microsecondsSinceEpoch}',
      controller: ChatController(LocalChatRepository()),
      ownsController: true,
      sessionController: sessionController,
    );
    if (sessionController != null) {
      sessionController.initialize();
    }
    setState(() {
      _conversations.insert(0, conversation);
      _activeConversation = conversation;
      _selectedSection = 'Chat';
      _showConversation = false;
      _selectedFiles = [];
    });
    _closeMobileDrawer();
  }

  void _openConversation(SidebarConversation conversation) {
    final session = conversation.sessionController;
    if (session != null) {
      session.initialize();
    }
    setState(() {
      _activeConversation = conversation;
      _selectedSection = 'Chat';
      _showConversation = conversation.hasMessages;
      _selectedFiles = [];
    });
    _closeMobileDrawer();
  }

  void _handleComposerTool(ComposerToolAction action) {
    switch (action) {
      case ComposerToolAction.addPhotosAndFiles:
        unawaited(_pickAttachments());
        break;
      case ComposerToolAction.addFromLibrary:
        unawaited(_openLibraryPicker());
        break;
      case ComposerToolAction.createImage:
        _openSection('Images');
        break;
      case ComposerToolAction.webSearch:
        unawaited(_runWebSearch());
        break;
      case ComposerToolAction.deepResearch:
        unawaited(_runDeepResearch());
        break;
      case ComposerToolAction.sketch:
        _showUnavailable('Sketch');
        break;
      case ComposerToolAction.thinking:
        _showUnavailable('Thinking mode');
        break;
      case ComposerToolAction.manaAiPlatform:
        _showUnavailable('Mana AI Platform');
        break;
      case ComposerToolAction.gmail:
        unawaited(_openGmail());
        break;
    }
  }

  Future<void> _openLibraryPicker() async {
    final dataSource = widget.libraryDataSource;
    if (dataSource == null) {
      await _pickAttachments();
      return;
    }
    final selectedFile = await showDialog<LibraryFile>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add from library'),
        content: SizedBox(
          width: 440,
          height: 360,
          child: FutureBuilder<List<LibraryFile>>(
            future: dataSource.listFiles(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text(snapshot.error.toString()));
              }
              final files = snapshot.data ?? const <LibraryFile>[];
              if (files.isEmpty) {
                return const Center(child: Text('Your file library is empty.'));
              }
              return ListView.builder(
                itemCount: files.length,
                itemBuilder: (context, index) {
                  final file = files[index];
                  return ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(
                      file.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${file.byteSize} bytes · ${file.mimeType}'),
                    onTap: () => Navigator.of(dialogContext).pop(file),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (selectedFile != null) await _attachLibraryFile(selectedFile);
  }

  Future<void> _attachLibraryFile(LibraryFile file) async {
    final dataSource = widget.libraryDataSource;
    if (dataSource == null) return;
    const supportedMimeTypes = {
      'image/jpeg',
      'image/png',
      'image/webp',
      'application/pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'text/plain',
      'text/markdown',
      'text/csv',
      'application/json',
      'audio/mpeg',
      'audio/wav',
      'audio/mp4',
      'audio/ogg',
      'audio/webm',
      'video/mp4',
      'video/webm',
      'video/quicktime',
    };
    if (!supportedMimeTypes.contains(file.mimeType)) {
      _showIntegrationError(
        'This library file type cannot be attached to chat.',
      );
      return;
    }
    try {
      final bytes = await dataSource.download(file.id);
      final totalBytes = _selectedFiles.fold<int>(
        0,
        (total, selected) => total + selected.bytes.length,
      );
      if (bytes.isEmpty ||
          bytes.length > ChatAttachment.maximumFileBytes ||
          totalBytes + bytes.length > ChatAttachment.maximumTotalBytes ||
          _selectedFiles.length >= ChatAttachment.maximumFiles) {
        _showIntegrationError(
          'This file exceeds the chat attachment limits (4 MB per file, 6 MB total).',
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _selectedFiles.add(
          ChatAttachment(
            fileName: file.fileName,
            mimeType: file.mimeType,
            bytes: bytes,
          ),
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${file.fileName} added to this chat.')),
      );
    } on Exception catch (error) {
      _showIntegrationError(error.toString());
    }
  }

  Future<String?> _askIntegrationQuery({
    required String title,
    required String hint,
  }) async {
    final controller = TextEditingController();
    final query = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          maxLength: 500,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.of(dialogContext).pop(value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return query;
  }

  Future<void> _runWebSearch() async {
    final dataSource = widget.integrationDataSource;
    if (dataSource == null) {
      _showUnavailable('Web search');
      return;
    }
    final query = await _askIntegrationQuery(
      title: 'Search the web',
      hint: 'What would you like to find?',
    );
    if (query == null) return;
    try {
      final results = await dataSource.searchWeb(query);
      if (mounted) {
        await _showIntegrationResults(
          title: 'Web search results',
          results: results,
        );
      }
    } on Exception catch (error) {
      _showIntegrationError(error.toString());
    }
  }

  Future<void> _runDeepResearch() async {
    final dataSource = widget.integrationDataSource;
    if (dataSource == null) {
      _showUnavailable('Deep research');
      return;
    }
    final query = await _askIntegrationQuery(
      title: 'Deep research',
      hint: 'What question should Mana AI research?',
    );
    if (query == null) return;
    try {
      final result = await dataSource.research(query);
      if (mounted) {
        await _showIntegrationResults(
          title: 'Research report',
          answer: result.answer,
          results: result.sources,
        );
      }
    } on Exception catch (error) {
      _showIntegrationError(error.toString());
    }
  }

  Future<void> _showIntegrationResults({
    required String title,
    required List<WebSearchResult> results,
    String? answer,
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (answer != null) ...[
                  SelectableText(answer),
                  const SizedBox(height: 16),
                  const Divider(),
                  Text(
                    'Sources',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                ],
                for (final result in results) ...[
                  Text(
                    result.title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SelectableText(result.snippet),
                  TextButton(
                    onPressed: () => launchUrl(Uri.parse(result.url)),
                    child: Text(
                      result.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Divider(),
                ],
                if (results.isEmpty && answer == null)
                  const Text('No web results were found.'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _openGmail() async {
    final dataSource = widget.integrationDataSource;
    if (dataSource == null) {
      _showUnavailable('Gmail');
      return;
    }
    try {
      final status = await dataSource.gmailStatus();
      if (!mounted) return;
      if (!status.configured) {
        _showUnavailable('Gmail');
        return;
      }
      if (!status.connected) {
        final connect = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Connect Gmail'),
            content: const Text(
              'Mana AI will have read-only access to search your email. It '
              'cannot send, edit, or delete messages.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Continue to Google'),
              ),
            ],
          ),
        );
        if (connect != true) return;
        final authorizationUrl = await dataSource.gmailAuthorizationUrl();
        final opened = await launchUrl(
          authorizationUrl,
          mode: LaunchMode.externalApplication,
        );
        if (!opened && mounted) {
          _showIntegrationError(
            'The Google authorization page could not be opened.',
          );
        }
        return;
      }
      final action = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Gmail connected'),
          content: Text(
            status.email == null
                ? 'Mana AI has read-only access to this Gmail account.'
                : 'Read-only access is enabled for ${status.email}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('disconnect'),
              child: const Text('Disconnect'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('search'),
              child: const Text('Search email'),
            ),
          ],
        ),
      );
      if (action == 'disconnect') {
        await dataSource.disconnectGmail();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Gmail has been disconnected.')),
          );
        }
        return;
      }
      if (action != 'search') return;
      final query = await _askIntegrationQuery(
        title:
            'Search Gmail${status.email == null ? '' : ' · ${status.email}'}',
        hint: 'Try: from:someone@example.com subject:invoice',
      );
      if (query == null) return;
      final messages = await dataSource.searchGmail(query);
      if (mounted) await _showGmailMessages(messages);
    } on Exception catch (error) {
      _showIntegrationError(error.toString());
    }
  }

  Future<void> _showGmailMessages(List<GmailMessage> messages) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Gmail search'),
        content: SizedBox(
          width: 620,
          child: messages.isEmpty
              ? const Text('No matching email was found.')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: messages.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        message.subject.isEmpty
                            ? '(No subject)'
                            : message.subject,
                      ),
                      subtitle: Text(
                        '${message.from}\n${message.snippet}',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(
                        message.date,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _showIntegrationError(String message) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Integration request failed'),
        content: SelectableText(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _openSection(String section) {
    if (section == 'New chat') {
      _startNewChat();
      return;
    }
    setState(() {
      _selectedSection = section;
      _showConversation = false;
    });
    _closeMobileDrawer();
  }

  void _closeMobileDrawer() {
    if (MediaQuery.sizeOf(context).width < _desktopBreakpoint) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  Future<void> _renameConversation(SidebarConversation conversation) async {
    final titleController = TextEditingController(text: conversation.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename conversation'),
        content: TextField(
          controller: titleController,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Conversation name'),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(titleController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    titleController.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    setState(() => conversation.title = title.trim());
  }

  Future<void> _deleteConversation(SidebarConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: Text('“${conversation.title}” will be removed from this app.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _conversations.remove(conversation);
      if (conversation.ownsController) conversation.controller.dispose();
      if (_conversations.isEmpty) {
        _activeConversation = _ConversationEntry(
          id: 'local-${DateTime.now().microsecondsSinceEpoch}',
          controller: ChatController(LocalChatRepository()),
          ownsController: true,
          sessionController: null,
        );
        _conversations.add(_activeConversation);
      } else if (identical(_activeConversation, conversation)) {
        _activeConversation = _conversations.first;
        _showConversation = _activeConversation.hasMessages;
        _selectedSection = 'Chat';
      }
    });
  }

  Future<void> _pickAttachments() async {
    try {
      final result = widget.chatFilePicker != null
          ? await widget.chatFilePicker!()
          : await FilePicker.platform.pickFiles(
              allowMultiple: true,
              type: FileType.custom,
              allowedExtensions: const [
                'jpg',
                'jpeg',
                'png',
                'webp',
                'mp3',
                'wav',
                'm4a',
                'ogg',
                'webm',
                'mp4',
                'mov',
                'pdf',
                'docx',
                'txt',
                'md',
                'csv',
                'json',
              ],
              withData: true,
            );
      if (!mounted || result == null) return;
      final additions = <ChatAttachment>[];
      var rejected = false;
      var totalBytes = _selectedFiles.fold<int>(
        0,
        (total, file) => total + file.bytes.length,
      );
      for (final file in result.files) {
        final mimeType = _attachmentMimeType(file.extension);
        final bytes = file.bytes;
        if (mimeType == null ||
            bytes == null ||
            bytes.isEmpty ||
            bytes.length > ChatAttachment.maximumFileBytes ||
            _selectedFiles.length + additions.length >=
                ChatAttachment.maximumFiles ||
            totalBytes + bytes.length > ChatAttachment.maximumTotalBytes) {
          rejected = true;
          continue;
        }
        additions.add(
          ChatAttachment(
            fileName: file.name,
            mimeType: mimeType,
            bytes: bytes,
          ),
        );
        totalBytes += bytes.length;
      }
      if (additions.isNotEmpty) {
        setState(() => _selectedFiles.addAll(additions));
      }
      if (rejected && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Some files were skipped. Attach up to 4 files and 6 MB total '
              '(4 MB each). Supported: images, audio, video, PDF, DOCX, TXT, MD, CSV, JSON.',
            ),
          ),
        );
      }
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The file picker could not be opened.')),
      );
    }
  }

  String? _attachmentMimeType(String? extension) {
    return switch (extension?.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'm4a' => 'audio/mp4',
      'ogg' => 'audio/ogg',
      'mp4' => 'video/mp4',
      'webm' => 'video/webm',
      'mov' => 'video/quicktime',
      'pdf' => 'application/pdf',
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'txt' => 'text/plain',
      'md' => 'text/markdown',
      'csv' => 'text/csv',
      'json' => 'application/json',
      _ => null,
    };
  }

  void _removeAttachment(String fileName) {
    setState(() {
      final index = _selectedFiles.indexWhere(
        (file) => file.fileName == fileName,
      );
      if (index >= 0) _selectedFiles.removeAt(index);
    });
  }

  void _showUnavailable(String feature) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.cloud_off_outlined),
        title: Text('$feature is not connected'),
        content: Text(
          'The required provider or backend integration is not configured in '
          'this app yet. Connect it before using $feature.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  void _showAccountManagement() {
    final dataSource = widget.accountManagementDataSource;
    if (dataSource == null) {
      _showUnavailable('Account management');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AccountManagementDialog(dataSource: dataSource),
    );
  }

  Future<void> _deleteSampleMemory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this sample memory?'),
        content: const Text(
          'This removes the example from the current local preview.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _hasSampleMemory = false);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < _compactBreakpoint) {
          return _buildCompactWorkspace(context);
        }
        return _buildDesktopWorkspace(context);
      },
    );
  }

  Widget _buildDesktopWorkspace(BuildContext context) {
    final sidebarWidth = _sidebarCollapsed ? 68.0 : 260.0;
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: sidebarWidth,
              child: _buildSidebar(collapsed: _sidebarCollapsed),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            Expanded(
              child: _buildMainColumn(context, compact: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactWorkspace(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      drawer: Drawer(
        width: MediaQuery.sizeOf(context).width < 360 ? 272 : 280,
        child: SafeArea(child: _buildSidebar(collapsed: false)),
      ),
      body: SafeArea(child: _buildMainColumn(context, compact: true)),
    );
  }

  Widget _buildSidebar({required bool collapsed}) => WorkspaceSidebar(
        selectedSection: _selectedSection,
        conversations: _conversations,
        activeConversationId: _activeConversation.id,
        collapsed: collapsed,
        onToggleCollapsed: () =>
            setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        onNewChat: _startNewChat,
        onSelectSection: _openSection,
        onSelectConversation: _openConversation,
        onRenameConversation: _renameConversation,
        onDeleteConversation: _deleteConversation,
        onUpgrade: () => _showUnavailable('Premium plans'),
        onOpenProfile: _showAccountManagement,
        showAdminTools: widget.adminFeatureFlagsController != null,
      );

  Widget _buildMainColumn(BuildContext context, {required bool compact}) {
    if (_selectedSection == 'Library' && widget.libraryDataSource != null) {
      return Column(
        children: [
          _MainHeader(
            compact: compact,
            title: 'Library',
            onMenu:
                compact ? () => _scaffoldKey.currentState?.openDrawer() : null,
            model: widget.models.isEmpty ? null : _selectedModel,
            models: widget.models,
            onModelChanged: (model) => setState(() => _selectedModel = model),
            onUpgrade: () => _showUnavailable('Premium plans'),
            onProfile: _showAccountManagement,
          ),
          Expanded(
            child: LibraryPage(
              dataSource: widget.libraryDataSource!,
              onAttach: (file) => unawaited(_attachLibraryFile(file)),
            ),
          ),
        ],
      );
    }
    if (_selectedSection == 'Search History' &&
        widget.searchHistoryDataSource != null) {
      return Column(
        children: [
          _MainHeader(
            compact: compact,
            title: 'Search History',
            onMenu:
                compact ? () => _scaffoldKey.currentState?.openDrawer() : null,
            model: widget.models.isEmpty ? null : _selectedModel,
            models: widget.models,
            onModelChanged: (model) => setState(() => _selectedModel = model),
            onUpgrade: () => _showUnavailable('Premium plans'),
            onProfile: _showAccountManagement,
          ),
          Expanded(
            child: SearchHistoryPage(
              dataSource: widget.searchHistoryDataSource!,
              onRepeat: (query) {
                setState(() {
                  _selectedSection = 'Chat';
                  _showConversation = false;
                });
                if (_activeConversation.sessionController != null) {
                  unawaited(_sendRemoteMessage(query));
                } else {
                  _sendMessage(query);
                }
              },
            ),
          ),
        ],
      );
    }
    if (_selectedSection == 'Images' &&
        widget.imageGenerationDataSource != null) {
      return ImageGenerationWorkspace(
        dataSource: widget.imageGenerationDataSource!,
      );
    }
    if (_selectedSection == 'Feature flags' &&
        widget.adminFeatureFlagsController != null) {
      return AdminFeaturePage(
        controller: widget.adminFeatureFlagsController,
      );
    }

    final localizations = AppLocalizations.of(context);
    return Column(
      children: [
        _MainHeader(
          compact: compact,
          title: _selectedSection == 'Chat'
              ? (_showConversation ? _activeConversation.title : 'New chat')
              : _selectedSection,
          onMenu:
              compact ? () => _scaffoldKey.currentState?.openDrawer() : null,
          model: widget.models.isEmpty ? null : _selectedModel,
          models: widget.models,
          onModelChanged: (model) => setState(() => _selectedModel = model),
          onUpgrade: () => _showUnavailable('Premium plans'),
          onProfile: _showAccountManagement,
        ),
        if (_showStartupMessage && widget.startupMessage != null)
          MaterialBanner(
            content: Text(widget.startupMessage!),
            actions: [
              TextButton(
                onPressed: () => setState(() => _showStartupMessage = false),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        if (_selectedSection == 'Chat')
          Expanded(child: _buildChatBody(context, localizations))
        else if (_selectedSection == 'Memory' && _hasSampleMemory)
          Expanded(
            child: MemoryDetailPanel(onDelete: _deleteSampleMemory),
          )
        else
          Expanded(
            child: _selectedSection == 'Memory'
                ? const Center(child: Text('No saved memories'))
                : _WorkspaceFeatureView(section: _selectedSection),
          ),
      ],
    );
  }

  Widget _buildChatBody(
    BuildContext context,
    AppLocalizations localizations,
  ) {
    final session = _activeConversation.sessionController;
    return Column(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: session ?? _activeConversation.controller,
            builder: (context, _) {
              final messages =
                  session?.messages ?? _activeConversation.controller.messages;
              final failure =
                  session?.failure ?? _activeConversation.controller.failure;
              if (messages.isEmpty && failure == null) {
                return _WelcomeView(
                  onSuggestion: (prompt) {
                    if (session == null) {
                      _sendMessage(prompt);
                    } else {
                      unawaited(_sendRemoteMessage(prompt));
                    }
                  },
                );
              }
              return Column(
                children: [
                  if (failure != null)
                    MaterialBanner(
                      content: Text(failure.message),
                      actions: [
                        TextButton(
                          onPressed: () {
                            if (session != null) {
                              session.clearFailure();
                            } else {
                              _activeConversation.controller.clearFailure();
                            }
                          },
                          child: Text(localizations.dismiss),
                        ),
                        if (session?.canRetry == true)
                          TextButton.icon(
                            onPressed: () =>
                                unawaited(session!.retryLastMessage()),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try again'),
                          ),
                      ],
                    ),
                  Expanded(
                    child: AutoScrollMessageList(
                      key: ValueKey(_activeConversation.id),
                      messages: messages,
                      isGenerating: session?.isGenerating ?? false,
                      onAskAboutSelection: session?.isGenerating == true
                          ? null
                          : _askAboutSelection,
                      onEditMessage: session == null || session.isGenerating
                          ? null
                          : _editMessage,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        MessageComposer(
          onSend: session == null ? _sendMessage : null,
          onSendAsync: session == null ? null : _sendRemoteMessage,
          isGenerating: session?.isGenerating ?? false,
          onStop: session?.stopGeneration,
          onAttach: _pickAttachments,
          onThink: () => _showUnavailable('Thinking mode'),
          onVoice: () => _showUnavailable('Voice input'),
          onToolSelected: _handleComposerTool,
          attachments: _selectedFiles.map((file) => file.fileName).toList(),
          onRemoveAttachment: _removeAttachment,
        ),
      ],
    );
  }
}

class _ConversationEntry implements SidebarConversation {
  _ConversationEntry({
    required this.id,
    required this.controller,
    required this.ownsController,
    required this.sessionController,
    String title = 'New chat',
  }) : _title = title;

  @override
  final String id;

  @override
  final ChatController controller;

  @override
  final bool ownsController;

  @override
  final ChatSessionController? sessionController;

  String _title;

  bool _hasCustomTitle = false;
  bool _hasGeneratedTitle = false;

  @override
  String get title => _title;

  @override
  set title(String value) {
    _title = value;
    _hasCustomTitle = true;
  }

  @override
  bool get hasMessages =>
      controller.messages.isNotEmpty ||
      sessionController?.messages.isNotEmpty == true;

  @override
  void recordMessage(String content) {
    if (_hasCustomTitle || _hasGeneratedTitle) return;
    final firstLine = content.trim().split('\n').first;
    _title = firstLine.length > 36
        ? '${firstLine.substring(0, 36).trimRight()}…'
        : firstLine;
    _hasGeneratedTitle = true;
  }
}

class _MainHeader extends StatelessWidget {
  const _MainHeader({
    required this.compact,
    required this.title,
    required this.onUpgrade,
    required this.onProfile,
    required this.models,
    required this.onModelChanged,
    this.model,
    this.onMenu,
  });

  final bool compact;
  final String title;
  final String? model;
  final List<String> models;
  final ValueChanged<String> onModelChanged;
  final VoidCallback? onMenu;
  final VoidCallback onUpgrade;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 20),
        child: Row(
          children: [
            if (compact)
              IconButton(
                tooltip: 'Open navigation',
                onPressed: onMenu,
                icon: const Icon(Icons.menu),
              )
            else
              const SizedBox(width: 8),
            if (compact)
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              )
            else
              const Spacer(),
            if (model != null)
              SizedBox(
                width: compact ? 96 : 156,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: model,
                    isExpanded: true,
                    items: [
                      for (final item in models)
                        DropdownMenuItem(
                          value: item,
                          child: Text(
                            item,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: models.length < 2
                        ? null
                        : (value) {
                            if (value != null) onModelChanged(value);
                          },
                  ),
                ),
              ),
            if (!compact)
              TextButton.icon(
                onPressed: onUpgrade,
                icon: Icon(Icons.auto_awesome, color: colorScheme.primary),
                label: const Text('Upgrade'),
              ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Account',
              child: InkWell(
                onTap: onProfile,
                customBorder: const CircleBorder(),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: colorScheme.onPrimaryContainer,
                  child: const Text('M'),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

class _WelcomeView extends StatelessWidget {
  const _WelcomeView({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  static const _suggestions = [
    ('Explain a difficult topic', Icons.lightbulb_outline),
    ('Help me write or improve code', Icons.code),
    ('Summarize a document', Icons.description_outlined),
    ('Help me plan a project', Icons.account_tree_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.auto_awesome,
                  color: theme.colorScheme.primary,
                  size: 26,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Good to see you.',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'What would you like to explore today?',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final suggestion in _suggestions)
                    ActionChip(
                      avatar: Icon(suggestion.$2, size: 17),
                      label: Text(suggestion.$1),
                      onPressed: () => onSuggestion(suggestion.$1),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceFeatureView extends StatelessWidget {
  const _WorkspaceFeatureView({required this.section});

  final String section;

  static const _descriptions = <String, String>{
    'Images': 'Create and organize AI-generated images. Connect a secure image '
        'generation service to enable this workspace.',
    'Library': 'Your uploaded documents and saved files will appear here after '
        'secure file storage is connected.',
    'Scheduled tasks':
        'Create recurring AI tasks after a scheduler service is configured.',
    'Plugins': 'Connect approved tools and integrations to extend Mana AI.',
    'Projects': 'Organize conversations with project-specific context.',
    'Codex': 'Use a configured coding model for code review, explanation, and '
        'debugging assistance.',
    'Memory':
        'Manage the information you choose to save for future conversations.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = _descriptions[section] ??
        'Manage your $section preferences when an account service is '
            'connected.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _iconForSection(section),
                size: 42,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(section, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              const Chip(
                avatar: Icon(Icons.cloud_off_outlined, size: 18),
                label: Text('Backend setup required'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForSection(String section) => switch (section) {
        'Images' => Icons.image_outlined,
        'Library' => Icons.folder_open_outlined,
        'Scheduled tasks' => Icons.schedule_outlined,
        'Plugins' => Icons.extension_outlined,
        'Projects' => Icons.work_outline,
        'Codex' => Icons.code,
        'Memory' => Icons.psychology_outlined,
        _ => Icons.tune,
      };
}
