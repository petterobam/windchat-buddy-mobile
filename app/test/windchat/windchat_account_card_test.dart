import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/windchat/windchat_account_card.dart';
import 'package:dsh_app/windchat/windchat_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart' show goldenApp, usePhoneSurface;

class _ExpiredAuth extends WindChatAuthController {
  @override
  Future<WindChatAuthState> build() async => const WindChatAuthState(
    user: WindChatUser(id: '42', nickname: '欧阳洁', email: 'buddy@example.com'),
    sessionExpired: true,
    error: '登录状态已过期',
  );
}

void main() {
  testWidgets('an expired account card names the account and offers quick sign-in', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const Scaffold(body: WindChatAccountCard()),
        brightness: Brightness.light,
        overrides: [windChatAuthProvider.overrideWith(_ExpiredAuth.new)],
      ),
    );
    await tester.pump();

    expect(find.text('欧阳洁'), findsOneWidget);
    expect(find.text(appL10n.stateSignInExpired), findsNWidgets(2));
    expect(find.widgetWithText(TextButton, appL10n.chatSignInAgain), findsOneWidget);
    expect(find.text(appL10n.windChatAccountLoggedIn), findsNothing);
    expect(find.text('API Key 无效或已过期'), findsNothing);
  });
}
