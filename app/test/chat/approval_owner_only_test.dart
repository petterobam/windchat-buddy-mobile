// Cross-account share viewers may see that a Host interaction is waiting, but
// never the command payload or answer controls.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/collaboration_interactions_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/widgets/approval_card.dart';
import 'package:dsh_app/ui/chat/widgets/question_card.dart';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

const _approval = ApprovalRequest(
  eventId: 'owner-only-approval',
  sessionId: 's1',
  toolName: 'bash',
  callId: 'owner-only-call',
  reason: 'danger-full-access: flutter test test/auth',
);

const _question = UserQuestionRequest(
  eventId: 'owner-only-question',
  sessionId: 's1',
  questions: [
    UserQuestion(
      id: 'q1',
      question: 'Which private workspace should be changed?',
      options: [QuestionOption('secret-workspace', 'Secret workspace')],
    ),
  ],
);

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('owner-only approval and question cards redact payload and controls', (tester) async {
    AppLocale.use(AppLocale.zhCN);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: ListView(
            children: [
              ApprovalCard(request: _approval, ownerOnly: true, onRespond: (_, _) async {}),
              QuestionCard(request: _question, ownerOnly: true, onAnswer: (_, _) async {}),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('approval-owner-only')), findsOneWidget);
    expect(find.byKey(const ValueKey('question-owner-only')), findsOneWidget);
    expect(find.text('请在电脑或主机所有者处处理这条审批。'), findsOneWidget);
    expect(find.text('请在电脑或主机所有者处回答这个问题。'), findsOneWidget);
    expect(find.text('允许本次'), findsNothing);
    expect(find.text('拒绝'), findsNothing);
    expect(find.text('提交'), findsNothing);
    expect(find.textContaining('flutter test test/auth'), findsNothing);
    expect(find.textContaining('Secret workspace'), findsNothing);
  });

  testWidgets('a shared relay Host renders the redacted card in chat', (tester) async {
    AppLocale.use(AppLocale.zhCN);
    final harness = ChatHarness(
      session: 's1',
      states: {'s1': conversationState()},
      extra: [
        activeRelayHostProvider.overrideWithValue(
          const RelayHost(
            id: 'workstation',
            name: 'Workstation',
            online: true,
            sharedWithMe: true,
            membershipId: 'shared-membership',
            shareId: 'share-1',
            accessVersion: 1,
            access: {'observe': true, 'prompt': true},
          ),
        ),
      ],
    );
    usePhoneView(tester);
    mockClipboard(tester);
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester);

    expect(find.byKey(const ValueKey('approval-owner-only')), findsOneWidget);
    expect(find.text(appL10n.chatAllowOnce), findsNothing);
    expect(find.text(appL10n.chatDecline), findsNothing);
    expect(find.textContaining('flutter test test/auth'), findsNothing);
  });
  testWidgets('a shared relay Host shows the guest owner-wait banner', (tester) async {
    AppLocale.use(AppLocale.zhCN);
    final harness = ChatHarness(
      session: 's1',
      states: {'s1': const ChatState(items: [], running: false, loading: false)},
      extra: [
        activeRelayHostProvider.overrideWithValue(
          const RelayHost(
            id: 'workstation',
            name: 'Workstation',
            online: true,
            sharedWithMe: true,
            membershipId: 'shared-membership',
            shareId: 'share-1',
            accessVersion: 1,
            access: {'observe': true, 'prompt': true},
          ),
        ),
        collaborationInteractionsProvider('s1').overrideWith(
          (ref) => Stream.value([
            RemoteCollaborationInteraction(
              sessionId: 's1',
              kind: 'approval',
              updatedAt: DateTime.fromMillisecondsSinceEpoch(100),
            ),
          ]),
        ),
      ],
    );
    usePhoneView(tester);
    mockClipboard(tester);
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester);

    expect(find.byKey(const ValueKey('shared-interaction-banner')), findsOneWidget);
    expect(find.text('这条审批需要电脑确认'), findsOneWidget);
    expect(find.text('请在电脑或主机所有者处处理这条审批。'), findsOneWidget);
    expect(find.textContaining('s1'), findsNothing);
  });
}
