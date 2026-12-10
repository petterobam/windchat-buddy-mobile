import 'package:dsh_app/state/chat_plugin_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('humanizePluginId', () {
    test('removes package scope and DSH prefixes', () {
      expect(humanizePluginId('dsh-approval-gate'), 'Approval Gate');
      expect(humanizePluginId('@deepseek-ai/dsh-experimental-session-search'), 'Experimental Session Search');
      expect(humanizePluginId('@xmanrui/dsh-im'), 'Im');
    });

    test('keeps an already-readable id when nothing matches', () {
      expect(humanizePluginId('weather'), 'Weather');
      expect(humanizePluginId('weather_card'), 'Weather Card');
    });
  });
}
