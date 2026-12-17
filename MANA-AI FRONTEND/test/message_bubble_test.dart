import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mana_ai_app/shared/widgets/code/code_block.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_message.dart';
import 'package:mana_ai_app/features/chat/presentation/widgets/message_bubble.dart';

void main() {
  testWidgets('renders assistant Markdown and offers response copy',
      (tester) async {
    final clipboardCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        clipboardCalls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final message = ChatMessage(
      id: 'assistant-1',
      role: ChatMessageRole.assistant,
      content: 'A **formatted** answer.\n\n```dart\nprint("hello");\n```',
      createdAt: DateTime.utc(2026, 1, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(message: message),
        ),
      ),
    );

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('A formatted answer.'), findsOneWidget);
    expect(find.byType(CodeBlock), findsOneWidget);
    final codeBlock = tester.widget<CodeBlock>(find.byType(CodeBlock));
    expect(codeBlock.code, 'print("hello");');
    expect(codeBlock.language, 'dart');
    final highlightedCode = codeBlock.highlightedCode;
    expect(highlightedCode.toPlainText(), contains('print("hello");'));
    expect(
      highlightedCode.children!.any(
        (span) => span is TextSpan && span.style?.color != null,
      ),
      isTrue,
    );
    expect(find.byTooltip('Copy response'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Copy response'));
    await tester.pumpAndSettle();

    expect(
      clipboardCalls.where((call) => call.method == 'Clipboard.setData'),
      hasLength(1),
    );
    final clipboardCall = clipboardCalls
        .singleWhere((call) => call.method == 'Clipboard.setData');
    expect(
      (clipboardCall.arguments as Map)['text'],
      message.content,
    );
    expect(find.text('Copied to clipboard'), findsOneWidget);

    await tester.tap(find.byTooltip('Copy code'));
    await tester.pumpAndSettle();
    final codeCopyCall =
        clipboardCalls.where((call) => call.method == 'Clipboard.setData').last;
    expect(
      (codeCopyCall.arguments as Map)['text'],
      'print("hello");',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps multiple fenced scripts separate from explanations',
      (tester) async {
    final message = ChatMessage(
      id: 'assistant-multiple-code',
      role: ChatMessageRole.assistant,
      content: 'First explanation.\n\n'
          '```dart\nvoid main() {}\n```\n\n'
          'Second explanation.\n\n'
          '```python\nprint("hello")\n```\n\n'
          'Third explanation.',
      createdAt: DateTime.utc(2026, 1, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(message: message),
        ),
      ),
    );

    final codeBlocks = tester.widgetList<CodeBlock>(find.byType(CodeBlock));
    expect(codeBlocks.map((block) => block.code), [
      'void main() {}',
      'print("hello")',
    ]);
    expect(codeBlocks.map((block) => block.language), ['dart', 'python']);
    expect(find.text('First explanation.'), findsOneWidget);
    expect(find.text('Second explanation.'), findsOneWidget);
    expect(find.text('Third explanation.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps user messages as selectable plain text', (tester) async {
    final message = ChatMessage(
      id: 'user-1',
      role: ChatMessageRole.user,
      content: '**literal user text**',
      createdAt: DateTime.utc(2026, 1, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(message: message),
        ),
      ),
    );

    expect(find.text('**literal user text**'), findsOneWidget);
    expect(find.byTooltip('Copy response'), findsNothing);
  });

  testWidgets('selected answer shows an Ask Mana AI action', (tester) async {
    String? submittedPrompt;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: ChatMessage(
              id: 'assistant-2',
              role: ChatMessageRole.assistant,
              content: 'This is a useful answer.',
              createdAt: DateTime.utc(2026, 1, 1),
            ),
            onAskAboutSelection: (prompt) => submittedPrompt = prompt,
          ),
        ),
      ),
    );

    await tester.longPress(find.text('This is a useful answer.'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Mana AI'), findsNWidgets(2));
    expect(
      find.byTooltip('Ask Mana AI about selected text'),
      findsOneWidget,
    );

    await tester.tap(find.text('Ask Mana AI').last);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'Can you clarify this?',
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Can you clarify this?',
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Ask'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Ask').last);
    await tester.pumpAndSettle();

    expect(submittedPrompt, contains('Can you clarify this?'));
    expect(submittedPrompt, contains('Selected chat text:'));
    expect(submittedPrompt, contains('useful'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mouse selection reveals a clickable Ask Mana AI action',
      (tester) async {
    String? submittedPrompt;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: ChatMessage(
              id: 'assistant-mouse-selection',
              role: ChatMessageRole.assistant,
              content: 'Select this answer with the mouse.',
              createdAt: DateTime.utc(2026, 1, 1),
            ),
            onAskAboutSelection: (prompt) => submittedPrompt = prompt,
          ),
        ),
      ),
    );

    final textRect = tester.getRect(
      find.text('Select this answer with the mouse.'),
    );
    final selectionStart = Offset(textRect.left + 2, textRect.center.dy);
    final selectionEnd = Offset(
      textRect.left + textRect.width * 0.55,
      textRect.center.dy,
    );
    final gesture = await tester.startGesture(
      selectionStart,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(selectionEnd);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.byTooltip('Ask Mana AI about selected text'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Ask Mana AI about selected text'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Explain that selection');
    await tester.pump();
    await tester.tap(find.text('Ask').last);
    await tester.pumpAndSettle();

    expect(submittedPrompt, contains('Explain that selection'));
    expect(submittedPrompt, contains('Selected chat text:'));
    expect(submittedPrompt, contains('Select this answer'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('user messages can be edited and resubmitted', (tester) async {
    String? editedId;
    String? editedContent;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: ChatMessage(
              id: 'user-edit',
              role: ChatMessageRole.user,
              content: 'Old prompt',
              createdAt: DateTime.utc(2026, 1, 1),
            ),
            onEditMessage: (id, content) async {
              editedId = id;
              editedContent = content;
              return true;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Edit message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Updated prompt');
    await tester.pump();
    await tester.tap(find.text('Save & regenerate'));
    await tester.pumpAndSettle();

    expect(editedId, 'user-edit');
    expect(editedContent, 'Updated prompt');
    expect(find.text('Old prompt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
