import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/collaboration_interactions_state.dart';
import 'package:dsh_app/ui/chat/widgets/shared_interaction_banner.dart';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('shows only the bounded guest interaction summary', (tester) async {
    AppLocale.use(AppLocale.zhCN);
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: SharedInteractionBanner(sessionId: 'session-1')),
        overrides: [
          collaborationInteractionsProvider('session-1').overrideWith(
            (ref) => Stream.value([
              RemoteCollaborationInteraction(
                sessionId: 'session-1',
                kind: 'approval',
                updatedAt: DateTime.fromMillisecondsSinceEpoch(100),
              ),
            ]),
          ),
        ],
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('shared-interaction-banner')), findsOneWidget);
    expect(find.text('这条审批需要电脑确认'), findsOneWidget);
    expect(find.text('请在电脑或主机所有者处处理这条审批。'), findsOneWidget);
    expect(find.textContaining('session-1'), findsNothing);
    expect(find.text('允许本次'), findsNothing);
  });

  testWidgets('hides the banner when the guest has no waiting interaction', (tester) async {
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: SharedInteractionBanner(sessionId: 'session-1')),
        overrides: [
          collaborationInteractionsProvider('session-1')
              .overrideWith((ref) => Stream.value(const <RemoteCollaborationInteraction>[])),
        ],
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('shared-interaction-banner')), findsNothing);
  });
}
