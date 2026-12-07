import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dsh_app/meetings/meeting_api.dart';
import 'package:dsh_app/ui/meetings/meeting_companion_page.dart';

void main() {
  group('MeetingApi', () {
    test('parses meetings and participants', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/messenger/meetings');
        expect(request.headers['Authorization'], 'Bearer access');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'meetings': [
                {
                  'id': 'm1',
                  'code': '123456',
                  'title': '产品评审',
                  'status': 'live',
                  'audio_only': true,
                  'captions_enabled': true,
                  'duration_minutes': 30,
                  'self_participant_id': 7,
                  'created_at': '2026-12-07T10:00:00Z',
                  'participants': [
                    {
                      'id': 7,
                      'user': {'id': 2, 'display_name': 'Alice'},
                      'status': 'joined',
                      'connected': true,
                      'audio_muted': false,
                    },
                  ],
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = MeetingApi(
        accessToken: ({bool forceRefresh = false}) async => 'access',
        client: client,
        baseUri: Uri.parse('https://example.com/api/messenger'),
      );

      final meetings = await api.listMeetings();

      expect(meetings, hasLength(1));
      expect(meetings.single.title, '产品评审');
      expect(meetings.single.connectedCount, 1);
      expect(meetings.single.participants.single.name, 'Alice');
    });

    test('loads every meeting page', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        final offset = request.url.queryParameters['offset'];
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'meetings': [
                {
                  'id': 'm$offset',
                  'code': '10000$offset',
                  'title': '会议 $offset',
                  'status': 'ended',
                  'audio_only': true,
                  'captions_enabled': true,
                  'duration_minutes': 30,
                  'created_at': '2026-12-07T10:00:00Z',
                  'participants': <Object?>[],
                },
              ],
              'has_more': calls == 1,
              'next_offset': calls == 1 ? 1 : 2,
              'total': 2,
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = MeetingApi(
        accessToken: ({bool forceRefresh = false}) async => 'access',
        client: client,
        baseUri: Uri.parse('https://example.com/api/messenger'),
      );

      final meetings = await api.listMeetings();
      expect(meetings.map((meeting) => meeting.id), ['m0', 'm1']);
      expect(calls, 2);
    });

    test('sends stable mobile identity when joining', () async {
      late Map<String, Object?> body;
      final client = MockClient((request) async {
        body = (jsonDecode(request.body) as Map).cast<String, Object?>();
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'meeting': {
                'id': 'm1',
                'code': '123456',
                'title': '产品评审',
                'status': 'live',
                'audio_only': true,
                'captions_enabled': true,
                'duration_minutes': 30,
                'self_participant_id': 7,
                'created_at': '2026-12-07T10:00:00Z',
                'participants': <Object?>[],
              },
              'participant_id': 7,
              'client_id': 11,
              'client_session_generation': 'generation-1',
              'ice_servers': [
                {'urls': 'stun:example.com'},
              ],
              'poll_interval_ms': 1500,
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = MeetingApi(
        accessToken: ({bool forceRefresh = false}) async => 'access',
        client: client,
        baseUri: Uri.parse('https://example.com/api/messenger'),
      );

      final joined = await api.joinMeeting('m1', deviceId: 'device-1', installationId: 'install-1');

      expect(joined.participantId, 7);
      expect(joined.clientId, 11);
      expect(joined.sessionGeneration, 'generation-1');
      expect(body['device_id'], 'device-1');
      expect(body['installation_id'], 'install-1');
      expect(body['surface'], 'mobile');
      expect(body['product_app_id'], 'com.huace.windchatbuddy.mobile');
    });

    test('refreshes once after a 401 and retries with the new token', () async {
      var calls = 0;
      var refreshed = false;
      final client = MockClient((request) async {
        calls += 1;
        if (calls == 1) {
          expect(request.headers['Authorization'], 'Bearer old');
          return http.Response('{"code":401,"message":"expired"}', 401);
        }
        expect(request.headers['Authorization'], 'Bearer new');
        return http.Response('{"todos":[]}', 200);
      });
      final api = MeetingApi(
        accessToken: ({bool forceRefresh = false}) async {
          refreshed = forceRefresh;
          return forceRefresh ? 'new' : 'old';
        },
        client: client,
        baseUri: Uri.parse('https://example.com/api/messenger'),
      );

      await api.listTodos('m1');

      expect(calls, 2);
      expect(refreshed, isTrue);
    });
  });

  test('formats transcript timestamps', () {
    expect(formatMeetingClock(0), '00:00');
    expect(formatMeetingClock(65_000), '01:05');
    expect(formatMeetingClock(3_665_000), '61:05');
  });
}
