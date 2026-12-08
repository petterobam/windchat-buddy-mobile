import 'package:dsh_app/state/web_workspace_state.dart';
import 'package:dsh_app/ui/web_workspaces/workspace_bottom_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

void main() {
  testWidgets(
    'conversation is the leftmost default tab and web surfaces follow',
    (tester) async {
      await tester.pumpWidget(
        goldenApp(
          brightness: Brightness.light,
          home: const Scaffold(body: WorkspaceBottomBar()),
        ),
      );

      final conversation = find.byKey(
        const ValueKey('workspace-tab-conversation'),
      );
      final messages = find.byKey(const ValueKey('workspace-tab-messages'));
      final meetings = find.byKey(const ValueKey('workspace-tab-meetings'));
      final documents = find.byKey(const ValueKey('workspace-tab-documents'));

      expect(conversation, findsOneWidget);
      expect(messages, findsOneWidget);
      expect(meetings, findsOneWidget);
      expect(documents, findsOneWidget);
      expect(
        tester.getCenter(conversation).dx,
        lessThan(tester.getCenter(messages).dx),
      );
      expect(
        tester.getCenter(messages).dx,
        lessThan(tester.getCenter(meetings).dx),
      );
      expect(
        tester.getCenter(meetings).dx,
        lessThan(tester.getCenter(documents).dx),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(WorkspaceBottomBar)),
      );
      expect(container.read(webWorkspaceProvider), isNull);

      await tester.tap(messages);
      await tester.pump();
      expect(
        container.read(webWorkspaceProvider),
        WebWorkspaceSurface.messages,
      );

      await tester.tap(meetings);
      await tester.pump();
      expect(
        container.read(webWorkspaceProvider),
        WebWorkspaceSurface.meetings,
      );

      await tester.tap(documents);
      await tester.pump();
      expect(
        container.read(webWorkspaceProvider),
        WebWorkspaceSurface.documents,
      );

      await tester.tap(conversation);
      await tester.pump();
      expect(container.read(webWorkspaceProvider), isNull);
    },
  );
}
