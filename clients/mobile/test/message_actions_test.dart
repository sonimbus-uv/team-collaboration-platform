import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/text/textChannelViewModel.dart';
import 'package:mobile/ui/text/reaction_artwork.dart';
import 'package:mobile/ui/text/text-channel.dart';
import 'package:mobile/ui/theme/app-theme.dart';

void main() {
  testWidgets('la pulsación larga abre acciones y conserva el emoji de Core', (
    tester,
  ) async {
    String? reaction;
    var edits = 0;
    var replies = 0;

    Future<void> showMessage({bool mine = false, bool deleted = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 'message',
                author: 'Ana',
                time: null,
                text: 'Un mensaje',
                isSelf: mine,
                deleted: deleted,
                reactions: {'👍': 1, '❤️': 2},
              ),
              onReply: () => replies++,
              onEdit: () => edits++,
              onDelete: () {},
              onReact: (emoji) => reaction = emoji,
              busy: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> holdMessage() async {
      await tester.longPress(find.text('Un mensaje'));
      await tester.pumpAndSettle();
    }

    await showMessage();
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byType(ReactionGraphic), findsNWidgets(2));
    expect(find.text('❤️'), findsOneWidget);
    await holdMessage();
    expect(find.text('Responder'), findsOneWidget);
    expect(find.text('Editar'), findsNothing);
    expect(find.byTooltip('Buen trabajo'), findsOneWidget);
    await tester.tap(find.byTooltip('Buen trabajo'));
    await tester.pumpAndSettle();
    expect(reaction, '🎉');

    await holdMessage();
    await tester.tap(find.text('Responder'));
    await tester.pumpAndSettle();
    expect(replies, 1);

    await showMessage(mine: true);
    await holdMessage();
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(edits, 1);

    await showMessage(mine: true, deleted: true);
    await holdMessage();
    expect(find.text('Reaccionar'), findsNothing);
  });
}
