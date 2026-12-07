import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../windchat/windchat_auth.dart';
import 'meeting_api.dart';

final meetingApiProvider = Provider<MeetingApi>((ref) {
  return MeetingApi(
    accessToken: ({bool forceRefresh = false}) =>
        ref.read(windChatAuthProvider.notifier).validAccessToken(forceRefresh: forceRefresh),
  );
});
