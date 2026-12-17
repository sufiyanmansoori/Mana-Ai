import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mana_ai_app/features/chat/domain/entities/chat_message.dart';
import 'package:mana_ai_app/features/chat/presentation/widgets/auto_scroll_message_list.dart';

void main() {
  testWidgets('follows streamed content and pauses when the user scrolls up',
      (tester) async {
    tester.view.physicalSize = const Size(400, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final messages = [
      for (var index = 0; index < 8; index++)
        _message(
          id: 'message-$index',
          role: ChatMessageRole.assistant,
          content: List.filled(8, 'Earlier response line').join('\n'),
        ),
    ];
    var isGenerating = false;
    late StateSetter updateList;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          updateList = setState;
          return MaterialApp(
            home: Scaffold(
              body: AutoScrollMessageList(
                messages: messages,
                isGenerating: isGenerating,
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    final position = _listPosition(tester);
    expect(position.extentAfter, lessThanOrEqualTo(1));

    updateList(() {
      isGenerating = true;
      messages.add(
        _message(
          id: 'streamed-response',
          role: ChatMessageRole.assistant,
          content: List.filled(12, 'First streamed line').join('\n'),
        ),
      );
    });
    await tester.pumpAndSettle();
    expect(_listPosition(tester).extentAfter, lessThanOrEqualTo(1));

    await tester.drag(
      find.descendant(
        of: find.byType(AutoScrollMessageList),
        matching: find.byType(ListView),
      ),
      const Offset(0, 180),
    );
    await tester.pumpAndSettle();
    final manuallySelectedOffset = _listPosition(tester).pixels;
    expect(
      manuallySelectedOffset,
      lessThan(_listPosition(tester).maxScrollExtent),
    );

    updateList(() {
      messages[messages.length - 1] = _message(
        id: 'streamed-response',
        role: ChatMessageRole.assistant,
        content: List.filled(24, 'More streamed response text').join('\n'),
      );
    });
    await tester.pumpAndSettle();
    expect(_listPosition(tester).pixels, closeTo(manuallySelectedOffset, 1));

    for (var attempt = 0;
        attempt < 10 && _listPosition(tester).extentAfter > 1;
        attempt++) {
      await tester.drag(
        find.descendant(
          of: find.byType(AutoScrollMessageList),
          matching: find.byType(ListView),
        ),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
    }
    expect(_listPosition(tester).extentAfter, lessThanOrEqualTo(1));

    updateList(() {
      messages[messages.length - 1] = _message(
        id: 'streamed-response',
        role: ChatMessageRole.assistant,
        content: List.filled(32, 'Final streamed response text').join('\n'),
      );
    });
    await tester.pumpAndSettle();
    expect(_listPosition(tester).extentAfter, lessThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });
}

ScrollPosition _listPosition(WidgetTester tester) {
  final scrollable = find.descendant(
    of: find.byType(AutoScrollMessageList),
    matching: find.byType(Scrollable),
  );
  return tester.state<ScrollableState>(scrollable.first).position;
}

ChatMessage _message({
  required String id,
  required ChatMessageRole role,
  required String content,
}) =>
    ChatMessage(
      id: id,
      role: role,
      content: content,
      createdAt: DateTime.utc(2026, 12, 15),
    );
