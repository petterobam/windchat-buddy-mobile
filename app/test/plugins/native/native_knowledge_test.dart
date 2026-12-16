import 'package:dsh_app/plugins/native/native_knowledge.dart';
import 'package:dsh_app/plugins/native/native_model.dart';
import 'package:dsh_app/plugins/native/native_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Map<String, Object?> _knowledgePlugin({String id = 'knowledge', String effect = '/mobile-editorial-field-guide '}) =>
    plugin(
      '@windchat/dsh-plugin-mobile-knowledge-starter',
      title: '移动知识库',
      composerTools: [
        {
          'id': id,
          'label': '知识库',
          'icon': 'skill',
          'effect': [
            {'type': 'insert', 'text': effect},
          ],
        },
        {'id': 'about', 'label': '说明', 'icon': 'info'},
      ],
    );

void main() {
  test('a native knowledge tool becomes one selectable Skill', () {
    final shaped = nativeContributionsFrom(contributions([_knowledgePlugin()]));
    final container = ProviderContainer(overrides: [nativeContributionsProvider.overrideWithValue(shaped)]);
    addTearDown(container.dispose);
    final bases = container.read(nativeKnowledgeBasesProvider);
    expect(bases, hasLength(1));
    expect(bases.single.package, '@windchat/dsh-plugin-mobile-knowledge-starter');
    expect(bases.single.label, '移动知识库');
    expect(bases.single.skill, 'mobile-editorial-field-guide');
    expect(bases.single.token, '/mobile-editorial-field-guide');
    expect(bases.single.icon, isNotNull);
  });

  test('only the stable knowledge id with a slash insert effect is accepted', () {
    final shaped = nativeContributionsFrom(
      contributions([_knowledgePlugin(id: 'use'), _knowledgePlugin(effect: 'please use the database')]),
    );
    final container = ProviderContainer(overrides: [nativeContributionsProvider.overrideWithValue(shaped)]);
    addTearDown(container.dispose);
    expect(container.read(nativeKnowledgeBasesProvider), isEmpty);
  });

  test('selection replaces another knowledge token and clear preserves the question', () {
    const first = NativeKnowledgeBase(package: 'a', toolId: 'knowledge', label: '库 A', skill: 'library-a');
    const second = NativeKnowledgeBase(package: 'b', toolId: 'knowledge', label: '库 B', skill: 'library-b');
    const bases = [first, second];
    const initial = TextEditingValue(text: '/library-a 帮我写一段\n保留第二行', selection: TextSelection.collapsed(offset: 27));
    final selected = withKnowledgeBase(initial, selected: second, bases: bases);
    expect(selected.text, '/library-b 帮我写一段\n保留第二行');
    expect(selected.selection.extentOffset, selected.text.length);
    expect(knowledgeBaseInText(selected.text, bases), second);
    final cleared = withKnowledgeBase(selected, selected: null, bases: bases);
    expect(cleared.text, '帮我写一段\n保留第二行');
    expect(knowledgeBaseInText(cleared.text, bases), isNull);
  });

  test('an empty draft becomes only the Skill token', () {
    const base = NativeKnowledgeBase(package: 'a', toolId: 'knowledge', label: '库 A', skill: 'library-a');
    final value = withKnowledgeBase(
      const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0)),
      selected: base,
      bases: const [base],
    );
    expect(value.text, '/library-a ');
    expect(knowledgeBaseInText(value.text, const [base]), base);
  });
}
