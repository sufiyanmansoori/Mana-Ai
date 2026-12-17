import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:highlight/highlight.dart' show Highlight, Node;
import 'package:highlight/languages/all.dart' show allLanguages;

import '../../../../core/constants/app_constants.dart';
import '../../../../shared/widgets/code/code_block.dart';
import '../../domain/entities/chat_message.dart';

final _codeHighlighter = Highlight()..registerLanguages(allLanguages);

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    required this.message,
    this.onAskAboutSelection,
    this.onEditMessage,
    super.key,
  });

  final ChatMessage message;
  final ValueChanged<String>? onAskAboutSelection;
  final Future<bool> Function(String messageId, String content)? onEditMessage;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  String? _selectedText;

  ChatMessage get message => widget.message;

  ValueChanged<String>? get onAskAboutSelection => widget.onAskAboutSelection;

  Future<bool> Function(String messageId, String content)? get onEditMessage =>
      widget.onEditMessage;

  @override
  void didUpdateWidget(covariant MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.id != widget.message.id ||
        oldWidget.message.content != widget.message.content) {
      _selectedText = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == ChatMessageRole.user;
    final theme = Theme.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final foregroundColor =
        isUser ? colorScheme.onPrimaryContainer : colorScheme.onSurface;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: compact ? 560 : 760),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (!isUser)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 4,
                    bottom: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.auto_awesome,
                          size: 16,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'Mana AI',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              SelectionArea(
                onSelectionChanged: (content) {
                  final selectedText = content?.plainText;
                  if (_selectedText == selectedText) return;
                  setState(() => _selectedText = selectedText);
                },
                contextMenuBuilder: (menuContext, selectableRegionState) {
                  final selectedText = _selectedText?.trim();
                  final buttonItems = [
                    if (onAskAboutSelection != null &&
                        selectedText != null &&
                        selectedText.isNotEmpty)
                      ContextMenuButtonItem(
                        label: 'Ask Mana AI',
                        onPressed: () {
                          selectableRegionState.hideToolbar();
                          unawaited(
                            _showAskDialog(context, selectedText),
                          );
                        },
                      ),
                    ...selectableRegionState.contextMenuButtonItems,
                  ];
                  return AdaptiveTextSelectionToolbar.buttonItems(
                    anchors: selectableRegionState.contextMenuAnchors,
                    buttonItems: buttonItems,
                  );
                },
                child: isUser
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          message.content,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: foregroundColor,
                          ),
                        ),
                      )
                    : Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: colorScheme.outlineVariant.withAlpha(90),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _buildAssistantBlocks(
                            theme: theme,
                            colorScheme: colorScheme,
                            foregroundColor: foregroundColor,
                          ),
                        ),
                      ),
              ),
              if (onAskAboutSelection != null &&
                  _selectedText?.trim().isNotEmpty == true)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 4,
                    top: 4,
                  ),
                  child: Align(
                    alignment: isUser
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child: Tooltip(
                      message: 'Ask Mana AI about selected text',
                      child: TextButton.icon(
                        onPressed: () {
                          final selectedText = _selectedText?.trim();
                          if (selectedText == null || selectedText.isEmpty) {
                            return;
                          }
                          unawaited(_showAskDialog(context, selectedText));
                        },
                        icon: const Icon(Icons.auto_awesome, size: 17),
                        label: const Text('Ask Mana AI'),
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.primary,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ),
                ),
              if (isUser && onEditMessage != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4, top: 2),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Tooltip(
                      message: 'Edit message',
                      child: TextButton.icon(
                        onPressed: () => _showEditDialog(context),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        label: const Text('Edit'),
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.onSurfaceVariant,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ),
                ),
              if (!isUser && message.content.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tooltip(
                      message: 'Copy response',
                      child: TextButton.icon(
                        onPressed: () => _copyResponse(context),
                        icon: const Icon(Icons.content_copy_outlined, size: 17),
                        label: const Text('Copy'),
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.onSurfaceVariant,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildAssistantBlocks({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required Color foregroundColor,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final codeTheme = isDark ? atomOneDarkTheme : githubTheme;
    final syntaxHighlighter = _ManaSyntaxHighlighter(codeTheme);
    final markdownStyle = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyLarge?.copyWith(
        color: foregroundColor,
        height: 1.65,
      ),
      h1: theme.textTheme.headlineSmall?.copyWith(
        color: foregroundColor,
        fontWeight: FontWeight.w700,
      ),
      h2: theme.textTheme.titleLarge?.copyWith(
        color: foregroundColor,
        fontWeight: FontWeight.w700,
      ),
      h3: theme.textTheme.titleMedium?.copyWith(
        color: foregroundColor,
        fontWeight: FontWeight.w700,
      ),
    );
    final sections = _splitResponseBlocks(message.content);
    return [
      for (final section in sections)
        if (section.isCode)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: CodeBlock(
              code: section.content,
              language: syntaxHighlighter.languageFor(
                section.content,
                languageHint: section.language,
              ),
              highlightedCode: syntaxHighlighter.formatCode(
                section.content,
                languageHint: section.language,
              ),
            ),
          )
        else
          MarkdownBody(
            data: section.content,
            softLineBreak: true,
            styleSheet: markdownStyle,
          ),
    ];
  }

  List<_ResponseBlock> _splitResponseBlocks(String content) {
    final lines = content.split('\n');
    final blocks = <_ResponseBlock>[];
    final markdownLines = <String>[];
    var lineIndex = 0;

    while (lineIndex < lines.length) {
      final opening =
          RegExp(r'^\s*(`{3,}|~{3,})(.*)$').firstMatch(lines[lineIndex]);
      if (opening == null) {
        markdownLines.add(lines[lineIndex]);
        lineIndex++;
        continue;
      }

      if (markdownLines.isNotEmpty) {
        blocks.add(_ResponseBlock.markdown(markdownLines.join('\n')));
        markdownLines.clear();
      }

      final fence = opening.group(1)!;
      final info = opening.group(2)!.trim();
      final language = info.isEmpty ? null : info.split(RegExp(r'\s')).first;
      final closingFence = RegExp(
        '^${RegExp.escape(fence[0])}{${fence.length},}[ \\t]*\$',
      );
      final codeLines = <String>[];
      lineIndex++;
      while (lineIndex < lines.length &&
          !closingFence.hasMatch(lines[lineIndex].trim())) {
        codeLines.add(lines[lineIndex]);
        lineIndex++;
      }
      if (lineIndex < lines.length) lineIndex++;
      blocks.add(
        _ResponseBlock.code(
          codeLines.join('\n').trimRight(),
          language,
        ),
      );
    }

    if (markdownLines.isNotEmpty || blocks.isEmpty) {
      blocks.add(_ResponseBlock.markdown(markdownLines.join('\n')));
    }
    return blocks;
  }

  Future<void> _copyResponse(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: message.content));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied to clipboard')),
    );
  }

  Future<void> _showAskDialog(
    BuildContext context,
    String selectedText,
  ) async {
    final question = await showDialog<String>(
      context: context,
      builder: (context) => _AskAboutSelectionDialog(
        selectedText: selectedText,
      ),
    );
    if (!context.mounted || question == null || onAskAboutSelection == null) {
      return;
    }

    const selectionLabel = '\n\nSelected chat text:\n';
    const questionLimit =
        AppConstants.maximumChatMessageLength - selectionLabel.length - 1;
    final boundedQuestion = String.fromCharCodes(
      question.trim().runes.take(questionLimit),
    );
    final promptPrefix = '$boundedQuestion$selectionLabel';
    final remainingSelectionLength =
        AppConstants.maximumChatMessageLength - promptPrefix.length;
    final boundedSelection = String.fromCharCodes(
      selectedText.runes.take(remainingSelectionLength),
    );
    onAskAboutSelection!('$promptPrefix$boundedSelection');
  }

  Future<void> _showEditDialog(BuildContext context) async {
    final editedContent = await showDialog<String>(
      context: context,
      builder: (context) => _EditMessageDialog(
        initialContent: message.content,
      ),
    );
    if (!context.mounted || editedContent == null || onEditMessage == null) {
      return;
    }

    final saved = await onEditMessage!(message.id, editedContent);
    if (saved || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not update this message. Try again.'),
      ),
    );
  }
}

final class _ManaSyntaxHighlighter extends SyntaxHighlighter {
  _ManaSyntaxHighlighter(this.theme);

  final Map<String, TextStyle> theme;

  @override
  TextSpan format(String source) => formatCode(source);

  TextSpan formatCode(String source, {String? languageHint}) {
    final language = languageFor(source, languageHint: languageHint);
    if (language == null) {
      return TextSpan(
        text: source,
        style: TextStyle(
          color: theme['root']?.color,
          fontFamily: 'monospace',
          fontSize: 13,
          height: 1.55,
        ),
      );
    }

    final result = _codeHighlighter.parse(source, language: language);
    return TextSpan(
      style: TextStyle(
        color: theme['root']?.color,
        backgroundColor: theme['root']?.backgroundColor,
        fontFamily: 'monospace',
        fontSize: 13,
        height: 1.55,
      ),
      children: result.nodes?.map(_toTextSpan).toList(),
    );
  }

  String? languageFor(String source, {String? languageHint}) {
    final hintedLanguage = switch (languageHint?.trim().toLowerCase()) {
      'js' => 'javascript',
      'ts' => 'typescript',
      'py' => 'python',
      'csharp' || 'c#' => 'cs',
      'sh' || 'shell' => 'bash',
      'html' => 'xml',
      final language => language,
    };
    if (hintedLanguage != null && allLanguages.containsKey(hintedLanguage)) {
      return hintedLanguage;
    }

    final code = source.trimLeft();
    if ((code.startsWith('{') || code.startsWith('[')) &&
        RegExp(r'"\w+"\s*:').hasMatch(source)) {
      return 'json';
    }
    if (RegExp(r'\b(public\s+(static\s+)?(class|interface|enum)|System\.out\.)')
        .hasMatch(source)) {
      return 'java';
    }
    if (RegExp(r'\b(using\s+System|Console\.WriteLine|namespace\s+\w+)')
        .hasMatch(source)) {
      return 'cs';
    }
    if (RegExp(r'\b(fun\s+main|val\s+\w+|println\()').hasMatch(source)) {
      return 'kotlin';
    }
    if (RegExp(r'\b(package\s+main|func\s+main|fmt\.Print)\b')
        .hasMatch(source)) {
      return 'go';
    }
    if (RegExp(r'\b(fn\s+main|println!|let\s+mut)\b').hasMatch(source)) {
      return 'rust';
    }
    if (RegExp(r'\b(void\s+main|Widget\s+build|@override|final|late)\b')
        .hasMatch(source)) {
      return 'dart';
    }
    if (RegExp(
      r'^\s*(def|class)\s+\w+|^\s*(from\s+\w+\s+import|import\s+\w+)',
      multiLine: true,
    ).hasMatch(source)) {
      return 'python';
    }
    if (RegExp(
      r'\b(interface|type)\s+\w+|\b(const|let|function|export)\b|console\.log|=>',
    ).hasMatch(source)) {
      return RegExp(r'\b(interface|type)\s+\w+').hasMatch(source)
          ? 'typescript'
          : 'javascript';
    }
    if (RegExp(
      r'\b(SELECT|INSERT|UPDATE|DELETE|CREATE\s+TABLE)\b',
      caseSensitive: false,
    ).hasMatch(source)) {
      return 'sql';
    }
    if (RegExp(r'<\/?[a-z][^>]*>', caseSensitive: false).hasMatch(source)) {
      return 'xml';
    }
    if (RegExp(
      r'^\s*#!.*(sh|bash)|^\s*(npm|flutter|git)\s',
      multiLine: true,
    ).hasMatch(source)) {
      return 'bash';
    }
    if (code.contains('{') && RegExp(r'\w+\s*:\s*[^;]+;').hasMatch(code)) {
      return 'css';
    }
    return null;
  }

  TextSpan _toTextSpan(Node node) => TextSpan(
        text: node.value,
        style: theme[node.className],
        children: node.children?.map(_toTextSpan).toList(),
      );
}

final class _ResponseBlock {
  const _ResponseBlock.markdown(this.content)
      : isCode = false,
        language = null;

  const _ResponseBlock.code(this.content, this.language) : isCode = true;

  final String content;
  final String? language;
  final bool isCode;
}

final class _AskAboutSelectionDialog extends StatefulWidget {
  const _AskAboutSelectionDialog({required this.selectedText});

  final String selectedText;

  @override
  State<_AskAboutSelectionDialog> createState() =>
      _AskAboutSelectionDialogState();
}

final class _AskAboutSelectionDialogState
    extends State<_AskAboutSelectionDialog> {
  final _questionController = TextEditingController();

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ask Mana AI'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Selected chat text',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 112),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    widget.selectedText,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _questionController,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                maxLength: AppConstants.maximumChatMessageLength,
                decoration: const InputDecoration(
                  hintText: 'Explain, summarize, or ask a question...',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (question) {
                  if (question.trim().isNotEmpty) {
                    Navigator.of(context).pop(question);
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: _questionController.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(_questionController.text),
            icon: const Icon(Icons.send, size: 18),
            label: const Text('Ask'),
          ),
        ],
      );
}

final class _EditMessageDialog extends StatefulWidget {
  const _EditMessageDialog({required this.initialContent});

  final String initialContent;

  @override
  State<_EditMessageDialog> createState() => _EditMessageDialogState();
}

final class _EditMessageDialogState extends State<_EditMessageDialog> {
  late final _contentController =
      TextEditingController(text: widget.initialContent);

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit message'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: _contentController,
            autofocus: true,
            minLines: 2,
            maxLines: 8,
            maxLength: AppConstants.maximumChatMessageLength,
            decoration: const InputDecoration(
              hintText: 'Update your message...',
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: _contentController.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(_contentController.text),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Save & regenerate'),
          ),
        ],
      );
}
