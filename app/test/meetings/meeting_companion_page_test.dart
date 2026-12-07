import 'package:dsh_app/meetings/meeting_api.dart';
import 'package:dsh_app/ui/meetings/meeting_companion_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('meeting home lists meetings and offers join by code', (tester) async {
    final meeting = MeetingInfo(
      id: 'm1',
      code: '123456',
      title: 'Product review',
      status: 'live',
      audioOnly: true,
      captionsEnabled: true,
      createdAt: DateTime.utc(2026, 12, 7),
      durationMinutes: 30,
      selfParticipantId: 7,
      participants: const [
        MeetingParticipant(id: 7, userId: 2, name: 'Alice', status: 'joined', connected: true, audioMuted: false),
      ],
    );
    var joinedByCode = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MeetingHomePage(
          onMenu: () {},
          onClose: () {},
          meetings: Future.value([meeting]),
          openingTitle: null,
          signedIn: true,
          onLogin: () {},
          onRefresh: () {},
          onJoinByCode: () => joinedByCode = true,
          onOpen: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My meetings'), findsOneWidget);
    expect(find.text('Product review'), findsOneWidget);
    expect(find.textContaining('Live'), findsOneWidget);
    expect(find.textContaining('1 online'), findsOneWidget);

    await tester.tap(find.text('Join a meeting'));
    expect(joinedByCode, isTrue);
  });

  testWidgets('meeting home shows the empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MeetingHomePage(
          onMenu: () {},
          onClose: () {},
          meetings: Future.value(const []),
          openingTitle: null,
          signedIn: true,
          onLogin: () {},
          onRefresh: () {},
          onJoinByCode: () {},
          onOpen: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No meetings yet'), findsOneWidget);
  });
}
