import 'package:dsh_app/state/web_workspace_state.dart';
import 'package:dsh_app/ui/web_workspaces/workspace_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

void main() {
  testWidgets('drawer menu exposes and selects all three web workspaces', (tester) async {
    WebWorkspaceSurface? selected;
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        home: Scaffold(body: WebWorkspaceMenu(onSelected: (surface) => selected = surface)),
      ),
    );

    expect(find.byKey(const ValueKey('web-workspace-messages')), findsOneWidget);
    expect(find.byKey(const ValueKey('web-workspace-meetings')), findsOneWidget);
    expect(find.byKey(const ValueKey('web-workspace-documents')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('web-workspace-meetings')));
    expect(selected, WebWorkspaceSurface.meetings);
  });
}
