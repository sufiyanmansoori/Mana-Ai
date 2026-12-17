import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../domain/entities/chat_message.dart';
import 'message_bubble.dart';

class AutoScrollMessageList extends StatefulWidget {
  const AutoScrollMessageList({
    required this.messages,
    this.isGenerating = false,
    this.onAskAboutSelection,
    this.onEditMessage,
    super.key,
  });

  final List<ChatMessage> messages;
  final bool isGenerating;
  final ValueChanged<String>? onAskAboutSelection;
  final Future<bool> Function(String messageId, String content)? onEditMessage;

  @override
  State<AutoScrollMessageList> createState() => _AutoScrollMessageListState();
}

class _AutoScrollMessageListState extends State<AutoScrollMessageList> {
  static const _resumeThreshold = 48.0;

  final _scrollController = ScrollController();
  bool _autoFollowPaused = false;
  bool _scrollScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToBottom();
  }

  @override
  void didUpdateWidget(covariant AutoScrollMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);

    final generationStarted = widget.isGenerating && !oldWidget.isGenerating;
    if (generationStarted) _autoFollowPaused = false;

    if (generationStarted ||
        (widget.isGenerating && !_autoFollowPaused) ||
        _messagesChanged(oldWidget.messages, widget.messages)) {
      if (!_autoFollowPaused) _scheduleScrollToBottom();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _messagesChanged(
    List<ChatMessage> previous,
    List<ChatMessage> current,
  ) {
    if (previous.length != current.length) return true;
    if (current.isEmpty) return false;
    final previousLast = previous.last;
    final currentLast = current.last;
    return previousLast.id != currentLast.id ||
        previousLast.content != currentLast.content;
  }

  void _scheduleScrollToBottom() {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || !_scrollController.hasClients || _autoFollowPaused) {
        return;
      }
      final position = _scrollController.position;
      _scrollController.jumpTo(position.maxScrollExtent);
    });
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.forward) {
        _autoFollowPaused = true;
      } else if (notification.direction == ScrollDirection.reverse &&
          notification.metrics.extentAfter <= _resumeThreshold) {
        _autoFollowPaused = false;
      }
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        notification.metrics.extentAfter <= _resumeThreshold) {
      _autoFollowPaused = false;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScroll,
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              itemCount: widget.messages.length,
              itemBuilder: (context, index) => MessageBubble(
                message: widget.messages[index],
                onAskAboutSelection: widget.onAskAboutSelection,
                onEditMessage: widget.onEditMessage,
              ),
            ),
          ),
        ),
      );
}
