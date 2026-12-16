// Mobile knowledge-base selection over the dsh-go native protocol.
//
// A knowledge plugin declares one `composer.tools` item with id `knowledge`
// and a static insert effect for its Skill (`/skill-name `). The app keeps the
// DSH gesture as the source of truth: selecting a knowledge base only writes
// that token into the composer, exactly like the official `/` skill picker.

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter/services.dart' show TextEditingValue, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'native_model.dart';
import 'native_state.dart';

/// The stable `composer.tools` id a knowledge plugin uses to expose a Skill.
const nativeKnowledgeToolId = 'knowledge';

/// One installed knowledge base exposed by a native plugin.
@immutable
class NativeKnowledgeBase {
  const NativeKnowledgeBase({
    required this.package,
    required this.toolId,
    required this.label,
    required this.skill,
    this.pluginTitle,
    this.icon,
  });

  final String package;
  final String toolId;

  /// The plugin title when it has one, otherwise the tool's own label.
  final String label;
  final String? pluginTitle;

  /// The DSH Skill name without its leading slash.
  final String skill;
  final IconData? icon;

  String get token => '/$skill';

  @override
  bool operator ==(Object other) =>
      other is NativeKnowledgeBase &&
      other.package == package &&
      other.toolId == toolId &&
      other.label == label &&
      other.pluginTitle == pluginTitle &&
      other.skill == skill &&
      other.icon == icon;

  @override
  int get hashCode => Object.hash(package, toolId, label, pluginTitle, skill, icon);

  @override
  String toString() => 'NativeKnowledgeBase($package/$toolId → $token)';
}

/// The knowledge Skill named by an insert effect, or null when the effect is
/// not a single slash token.
String? skillFromKnowledgeEffect(NativeAction action) {
  for (final effect in action.effects) {
    if (effect['type'] != 'insert' || effect['text'] is! String) continue;
    final text = (effect['text']! as String).trim();
    final token = text.split(RegExp(r'\s+')).firstOrNull;
    if (token == null) continue;
    final match = RegExp(r'^/([a-z0-9][a-z0-9-]*)$').firstMatch(token);
    if (match != null) return match.group(1);
  }
  return null;
}

/// Knowledge bases contributed by enabled native plugins on the active host.
final nativeKnowledgeBasesProvider = Provider<List<NativeKnowledgeBase>>((ref) {
  final plugins = ref.watch(nativeContributionsProvider).plugins;
  final seen = <String>{};
  final result = <NativeKnowledgeBase>[];
  for (final plugin in plugins) {
    if (!ref.watch(nativeSurfaceOnProvider((plugin.package, NativeSurface.composerTools)))) continue;
    for (final action in plugin.composerTools) {
      if (action.id != nativeKnowledgeToolId) continue;
      final skill = skillFromKnowledgeEffect(action);
      if (skill == null) continue;
      final key = '${plugin.package}/$skill';
      if (!seen.add(key)) continue;
      result.add(
        NativeKnowledgeBase(
          package: plugin.package,
          toolId: action.id,
          label: plugin.title ?? action.label,
          pluginTitle: plugin.title,
          skill: skill,
          icon: action.icon,
        ),
      );
    }
  }
  result.sort((a, b) => a.label.compareTo(b.label));
  return result;
});

bool _hasToken(String text, String token) {
  if (text.isEmpty || token.isEmpty) return false;
  final escaped = RegExp.escape(token);
  return RegExp('(?:^|\\s)$escaped(?=\\s|\$)').hasMatch(text);
}

/// The selected knowledge base named in [text], if any.
NativeKnowledgeBase? knowledgeBaseInText(String text, List<NativeKnowledgeBase> bases) {
  for (final base in bases) {
    if (_hasToken(text, base.token)) return base;
  }
  return null;
}

String _withoutKnowledgeTokens(String text, List<NativeKnowledgeBase> bases) {
  var result = text;
  for (final base in bases) {
    final escaped = RegExp.escape(base.token);
    result = result.replaceAllMapped(RegExp('(^|[\\s])$escaped(?=\\s|\$)'), (match) {
      final before = match.group(1) ?? '';
      return before == '\n' ? '\n' : '';
    });
  }
  result = result.replaceFirst(RegExp(r'^[ \t]+'), '');
  result = result.replaceFirst(RegExp(r'[ \t]+$'), '');
  return result;
}

/// The composer value after selecting [selected], or clearing when it is null.
///
/// Every knowledge Skill token currently in the draft is removed first, so a
/// selection replaces the previous one instead of stacking two databases. The
/// selected token goes at the front, ready for the user's question after it.
TextEditingValue withKnowledgeBase(
  TextEditingValue value, {
  required NativeKnowledgeBase? selected,
  required List<NativeKnowledgeBase> bases,
}) {
  final rest = _withoutKnowledgeTokens(value.text, bases).trimLeft();
  final text = selected == null
      ? rest
      : rest.isEmpty
      ? '${selected.token} '
      : '${selected.token} $rest';
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}
