import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/plugins/native/native_model.dart';
import 'package:dsh_app/plugins/native/native_state.dart';
import 'package:dsh_app/ui/chat/widgets/plus_panel.dart';
import 'package:flutter/material.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

final _zh = lookupL10n(AppLocale.zhCN);

NativeContributions _knowledgeContributions() => nativeContributionsFrom(
  DshGoContributions.fromJson({
    'v': 1,
    'bridge': '0.3.0',
    'rev': 'knowledge-r1',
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
            {'id': 'about', 'label': '说明', 'icon': 'info', 'ready': true},
          ],
        },
        'issues': <Object?>[],
      },
    ],
  })!,
);

Future<Future<PlusChoice?>> _open(WidgetTester tester, List<Override> overrides) async {
  late Future<PlusChoice?> choice;
  final harness = ChatHarness(newChatCatalogs: true, session: 's1');
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => choice = showPlusPanel(context, sessionId: 's1'),
            child: const Text('打开'),
          ),
        ),
      ),
      overrides: [...harness.overrides, ...overrides],
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  return choice;
}

void main() {
  testWidgets('the plus panel lists a knowledge Skill and returns it', (tester) async {
    final shaped = _knowledgeContributions();
    final result = await _open(tester, [nativeContributionsProvider.overrideWithValue(shaped)]);
    expect(find.byKey(const ValueKey('plus-knowledge-tools')), findsOneWidget);
    expect(find.text(_zh.chatKnowledgeSection), findsOneWidget);
    expect(find.text('移动知识库'), findsOneWidget);
    expect(find.text('说明'), findsOneWidget, reason: 'non-knowledge plugin tools stay in the plugin grid');
    await tester.tap(
      find.byKey(
        const ValueKey('plus-knowledge|@windchat/dsh-plugin-mobile-knowledge-starter|mobile-editorial-field-guide'),
      ),
    );
    await tester.pumpAndSettle();
    final picked = await result;
    expect(picked, isA<KnowledgeBaseChoice>());
    expect((picked! as KnowledgeBaseChoice).base.skill, 'mobile-editorial-field-guide');
    expect(find.byType(PlusTile), findsNothing);
  });

  testWidgets('no knowledge section without a knowledge tool', (tester) async {
    await _open(tester, [nativeContributionsProvider.overrideWithValue(NativeContributions.empty)]);
    expect(find.byKey(const ValueKey('plus-knowledge-tools')), findsNothing);
    expect(find.text(_zh.chatKnowledgeSection), findsNothing);
  });
}
