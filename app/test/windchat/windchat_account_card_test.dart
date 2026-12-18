import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/windchat/windchat_account_card.dart';
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:dsh_app/windchat/windchat_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart' show goldenApp, usePhoneSurface;

class _SignedInAuth extends WindChatAuthController {
  @override
  Future<WindChatAuthState> build() async => const WindChatAuthState(
    user: WindChatUser(id: '42', nickname: '欧阳洁', email: 'buddy@example.com'),
  );
}

class _RecordingModelAccess extends MobileModelAccessController {
  int repairs = 0;

  @override
  Future<MobileModelAccessState> build() async => const MobileModelAccessState(
    phase: MobileModelPhase.ready,
    models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
    selectedModel: 'deepseek-v4-flash',
    credential: 'proxy-token',
    proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
  );

  @override
  Future<void> repairLocal() async => repairs++;
}

class _ExpiredAuth extends WindChatAuthController {
  @override
  Future<WindChatAuthState> build() async => const WindChatAuthState(
    user: WindChatUser(id: '42', nickname: '欧阳洁', email: 'buddy@example.com'),
    sessionExpired: true,
    error: '登录状态已过期',
  );
}

void main() {
  testWidgets('a signed-in account always exposes the managed model repair entry', (tester) async {
    usePhoneSurface(tester);
    final access = _RecordingModelAccess();
    await tester.pumpWidget(
      goldenApp(
        home: const Scaffold(body: WindChatAccountCard()),
        brightness: Brightness.light,
        overrides: [
          windChatAuthProvider.overrideWith(_SignedInAuth.new),
          mobileModelAccessProvider.overrideWith(() => access),
        ],
      ),
    );
    await tester.pump();

    expect(find.text(appL10n.windChatModelsRepair), findsOneWidget);
    expect(find.text(appL10n.windChatModelsRepairHint), findsOneWidget);
    await tester.tap(find.text(appL10n.windChatModelsRepair));
    await tester.pump();
    expect(access.repairs, 1);
  });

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
