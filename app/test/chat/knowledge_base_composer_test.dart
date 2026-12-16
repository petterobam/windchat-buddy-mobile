import 'package:dsh_app/plugins/native/native_model.dart';
import 'package:dsh_app/plugins/native/native_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/knowledge_base_picker.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

NativeContributions _knowledgeContributions() => nativeContributionsFrom(
  DshGoContributions.fromJson({
    'v': 1,
    'bridge': '0.3.0',
    'rev': 'knowledge-chat-r1',
    'limits': <String, Object?>{},
    'plugins': [
      {
        'pkg': '@windchat/dsh-plugin-mobile-knowledge-starter',
        'version': '0.1.0',
        'title': '移动知识库',
        'icon': 'skill',
        'wants': ['draft'],
        'state': 'ok',
        'native': true,
        'contributes': {
          'composer.actions': <Object?>[],
          'message.actions': <Object?>[],
          'composer.strip': <Object?>[],
          'panels': <Object?>[],
          'composer.tools': [
            {
              'id': 'knowledge',
              'label': '知识库',
              'icon': 'skill',
              'ready': true,
              'effect': [
                {'type': 'insert', 'text': '/mobile-editorial-field-guide '},
              ],
            },
          ],
        },
        'issues': <Object?>[],
      },
    ],
  })!,
);

TextField _composer(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).last);

void main() {
  testWidgets('knowledge selection inserts the Skill into the local composer and shows a removable chip', (
    tester,
  ) async {
    usePhoneView(tester);
    final harness = ChatHarness(newChatCatalogs: true, session: 's1');
    await tester.pumpWidget(
      testApp(
        const ChatScreen(),
        overrides: [...harness.overrides, nativeContributionsProvider.overrideWithValue(_knowledgeContributions())],
      ),
    );
    await pumpFrames(tester);
    await tester.tap(find.byType(AttachButton));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(
        const ValueKey('plus-knowledge|@windchat/dsh-plugin-mobile-knowledge-starter|mobile-editorial-field-guide'),
      ),
    );
    await pumpFrames(tester);
    expect(_composer(tester).controller!.text, '/mobile-editorial-field-guide ');
    expect(find.byType(KnowledgeBaseChip), findsOneWidget);
    expect(find.text('移动知识库'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('knowledge-base-remove')));
    await pumpFrames(tester);
    expect(_composer(tester).controller!.text, isEmpty);
    expect(find.byType(KnowledgeBaseChip), findsNothing);
  });
}
