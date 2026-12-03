import 'package:dsh_app/ui/onboarding/connect_page.dart';
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:dsh_app/windchat/windchat_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _FixedWindChatAuth extends WindChatAuthController {
  _FixedWindChatAuth(this.auth);

  final WindChatAuthState auth;

  @override
  Future<WindChatAuthState> build() async => auth;
}

class _FixedMobileModels extends MobileModelAccessController {
  _FixedMobileModels(this.access);

  final MobileModelAccessState access;

  @override
  Future<MobileModelAccessState> build() async => access;
}

const _signedIn = WindChatAuthState(
  user: WindChatUser(id: 'windchat-42', nickname: '测试用户'),
);

void main() {
  testWidgets('mobile onboarding logs in to WindChat instead of asking for an API key', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: ConnectPage(mobileModels: true, onDone: () {}),
        brightness: Brightness.light,
        overrides: [
          windChatAuthProvider.overrideWith(() => _FixedWindChatAuth(const WindChatAuthState())),
          mobileModelAccessProvider.overrideWith(() => _FixedMobileModels(const MobileModelAccessState())),
        ],
      ),
    );
    await tester.pump();

    expect(find.text('华策模型'), findsOneWidget);
    expect(find.text('登录有风账号'), findsOneWidget);
    expect(find.text('稍后设置'), findsOneWidget);
    expect(find.text('使用 API Key'), findsNothing);
    expect(find.text('连接 DeepSeek'), findsNothing);
  });

  testWidgets('a signed-in account with managed models continues without provider setup', (tester) async {
    var done = 0;
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: ConnectPage(mobileModels: true, onDone: () => done++),
        brightness: Brightness.light,
        overrides: [
          windChatAuthProvider.overrideWith(() => _FixedWindChatAuth(_signedIn)),
          mobileModelAccessProvider.overrideWith(() => _FixedMobileModels(access)),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(done, 1);
  });
}
