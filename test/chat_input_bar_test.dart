import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memora/features/chat/chat_input_bar.dart';
import 'package:memora/data/models/chat_attachment.dart';
import 'package:memora/data/services/chat_attachment_service.dart';
import 'package:memora/shared/utils/locale_strings.dart';

void main() {
  testWidgets('tools and send buttons use matching circular diameters', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var toolsOpened = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatInputBar(
              controller: controller,
              loading: false,
              s: LocaleStrings.of(0),
              onSend: () {},
              onOpenTools: () => toolsOpened++,
            ),
          ),
        ),
      ),
    );

    final tools = find.byKey(const ValueKey('chat-tools-button'));
    final send = find.byKey(const ValueKey('chat-send-button'));
    expect(tester.getSize(tools), tester.getSize(send));
    expect(tester.getSize(tools), const Size.square(48));
    final plus = find.byKey(const ValueKey('chat-tools-plus-icon'));
    expect(tester.getCenter(plus), tester.getCenter(tools));
    expect(tester.widget<Icon>(plus).size, 32);
    expect(tester.widget<Icon>(plus).color, const Color(0xFF101821));
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(toolsOpened, 1);
  });

  testWidgets('renders selected image and file drafts with remove actions', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final drafts = [
      ChatAttachmentDraft(
        attachment: const ChatAttachment(
          id: 'image-1',
          kind: ChatAttachmentKind.image,
          localPath: 'image',
          mimeType: 'image/png',
          originalFileName: 'chart.png',
          byteLength: 4,
          sha256:
              'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        ),
        previewBytes: Uint8List.fromList([137, 80, 78, 71]),
      ),
      ChatAttachmentDraft(
        attachment: const ChatAttachment(
          id: 'file-1',
          kind: ChatAttachmentKind.file,
          localPath: 'file',
          mimeType: 'text/plain',
          originalFileName: 'notes.txt',
          byteLength: 4,
          sha256:
              'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        ),
        previewBytes: Uint8List.fromList([1, 2, 3, 4]),
      ),
    ];
    ChatAttachmentDraft? removed;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatInputBar(
              controller: controller,
              loading: false,
              s: LocaleStrings.of(2),
              attachments: drafts,
              onRemoveAttachment: (draft) => removed = draft,
              onSend: () {},
              onOpenTools: () {},
            ),
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('chat-attachment-drafts')),
      findsOneWidget,
    );
    expect(find.text('notes.txt'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('chat-attachment-remove-file-1')),
    );
    expect(removed, drafts.last);
  });

  testWidgets('loading generation exposes a Stop action', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var stops = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatInputBar(
            controller: controller,
            loading: true,
            s: LocaleStrings.of(2),
            onSend: () {},
            onStop: () => stops++,
            onOpenTools: () {},
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('chat-stop-icon')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    expect(stops, 1);
  });

  testWidgets(
    'composer uses a single border and clamps above bottom navigation when keyboard dismisses',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      Widget buildWithInsets(double keyboardInset) {
        return MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              padding: const EdgeInsets.only(bottom: 86),
              viewInsets: EdgeInsets.only(bottom: keyboardInset),
            ),
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              body: Column(
                children: [
                  const Expanded(child: SizedBox.shrink()),
                  ChatInputBar(
                    controller: controller,
                    loading: false,
                    s: LocaleStrings.of(2),
                    onSend: () {},
                    onOpenTools: () {},
                  ),
                ],
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildWithInsets(0));
      final input = tester.widget<TextField>(
        find.byKey(const ValueKey('chat-input-field')),
      );
      expect(input.decoration?.border, InputBorder.none);
      expect(input.decoration?.filled, isFalse);

      final restingBottomY = tester
          .getBottomLeft(find.byKey(const ValueKey('chat-send-button')))
          .dy;

      // Keyboard rises above nav bar -> composer lifts.
      await tester.pumpWidget(buildWithInsets(260));
      final raisedBottomY = tester
          .getBottomLeft(find.byKey(const ValueKey('chat-send-button')))
          .dy;
      expect(raisedBottomY, lessThan(restingBottomY));

      // Keyboard partially dismissed below nav bar height -> composer clamps
      // cleanly at restingBottomY and never dips past the dock.
      await tester.pumpWidget(buildWithInsets(40));
      final clampedBottomY = tester
          .getBottomLeft(find.byKey(const ValueKey('chat-send-button')))
          .dy;
      expect(clampedBottomY, restingBottomY);
    },
  );
}
