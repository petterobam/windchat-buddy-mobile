import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../state/engine_settings_state.dart';
import '../../../windchat/mobile_product_state.dart';
import '../../engine_settings/field_row.dart';
import '../../engine_settings/field_sheets.dart';
import '../../engine_settings/schema_form.dart';
import '../../features/feature_widgets.dart';
import '../../theme/app_icons.dart';
import '../settings_widgets.dart';
import 'media_shared.dart';

const desktopImageGenerationSettingsNamespace = 'desktop-image-generation-settings';
const desktopVideoGenerationSettingsNamespace = 'desktop-video-generation-settings';
const desktopImageGenerationToolNamespace = 'desktop-image-generation';
const desktopVideoGenerationToolNamespace = 'desktop-video-generation';
const desktopMediaGenerationNamespaces = [
  desktopImageGenerationSettingsNamespace,
  desktopVideoGenerationSettingsNamespace,
  desktopImageGenerationToolNamespace,
  desktopVideoGenerationToolNamespace,
];

bool hasDesktopMediaGeneration(Map<String, SettingsNamespaceView> namespaces) =>
    desktopMediaGenerationNamespaces.any(namespaces.containsKey);

String? desktopImageGenerationNamespaceIn(Map<String, SettingsNamespaceView> namespaces) =>
    namespaces.containsKey(desktopImageGenerationSettingsNamespace)
        ? desktopImageGenerationSettingsNamespace
        : namespaces.containsKey(desktopImageGenerationToolNamespace)
        ? desktopImageGenerationToolNamespace
        : null;

String? desktopVideoGenerationNamespaceIn(Map<String, SettingsNamespaceView> namespaces) =>
    namespaces.containsKey(desktopVideoGenerationSettingsNamespace)
        ? desktopVideoGenerationSettingsNamespace
        : namespaces.containsKey(desktopVideoGenerationToolNamespace)
        ? desktopVideoGenerationToolNamespace
        : null;

/// 图像与视频 for the Desktop Host's built-in generators. The Desktop already
/// owns the MaaS model discovery, queue protocol and shared credential. Mobile
/// only needs to turn each kind on and choose its default model.
class DesktopMediaSettingsPage extends ConsumerWidget {
  const DesktopMediaSettingsPage({super.key, required this.imageNamespace, required this.videoNamespace});

  final String? imageNamespace;
  final String? videoNamespace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final namespaces = [?imageNamespace, ?videoNamespace];
    return EngineFormScaffold(
      title: context.l10n.mediaSettingsTitle,
      namespaces: namespaces,
      builder: (context, settings) => [
        _DesktopMediaBody(settings: settings, imageNamespace: imageNamespace, videoNamespace: videoNamespace),
      ],
    );
  }
}

class _DesktopMediaBody extends ConsumerWidget {
  const _DesktopMediaBody({required this.settings, required this.imageNamespace, required this.videoNamespace});

  final EngineSettings settings;
  final String? imageNamespace;
  final String? videoNamespace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final access = ref.watch(mobileModelAccessProvider).value ?? const MobileModelAccessState();
    final editor = ref.read(engineSettingsProvider.notifier).edit(settings);
    final imageNs = imageNamespace;
    final videoNs = videoNamespace;
    if (imageNs == null && videoNs == null) {
      return FeatureNote(l10n.mediaDesktopMissing);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (access.hasImageModels || access.hasVideoModels)
          SettingsSection(
            title: l10n.mediaAccountModels,
            footer: Text(l10n.mediaAccountModelsFooter),
            children: [
              if (access.hasImageModels)
                SettingsTile(
                  icon: AppIcons.image,
                  tint: 2,
                  title: l10n.mediaAccountImageModels(access.imageModels.length),
                  subtitle: access.imageModels.take(4).map((model) => model.name).join(' · '),
                ),
              if (access.hasVideoModels)
                SettingsTile(
                  icon: AppIcons.video,
                  tint: 5,
                  title: l10n.mediaAccountVideoModels(access.videoModels.length),
                  subtitle: access.videoModels.take(4).map((model) => model.name).join(' · '),
                ),
            ],
          )
        else
          Padding(padding: const EdgeInsets.only(bottom: 8), child: FeatureNote(l10n.mediaDesktopWaitingForModels)),
        if (imageNs != null)
          _kindSection(
            context,
            settings: settings,
            editor: editor,
            ns: imageNs,
            title: l10n.mediaKindImage,
            hint: l10n.mediaDesktopImageHint,
            models: access.imageModels,
          ),
        if (videoNs != null)
          _kindSection(
            context,
            settings: settings,
            editor: editor,
            ns: videoNs,
            title: l10n.mediaKindVideo,
            hint: l10n.mediaDesktopVideoHint,
            models: access.videoModels,
          ),
        ...schemaFormGroups([
          if (imageNs != null)
            SchemaFormSection(
              title: l10n.mediaDesktopAdvanced,
              fields: [
                SchemaFieldSpec(imageNs, const [
                  'requestTimeoutMs',
                ], copy: FieldCopy(label: l10n.mediaDesktopRequestTimeout, hint: l10n.mediaDesktopTimeoutHint)),
                SchemaFieldSpec(imageNs, const [
                  'pollTimeoutMs',
                ], copy: FieldCopy(label: l10n.mediaDesktopPollTimeout, hint: l10n.mediaDesktopTimeoutHint)),
              ],
            ),
          if (videoNs != null)
            SchemaFormSection(
              title: l10n.mediaDesktopAdvanced,
              fields: [
                SchemaFieldSpec(videoNs, const [
                  'requestTimeoutMs',
                ], copy: FieldCopy(label: l10n.mediaDesktopRequestTimeout, hint: l10n.mediaDesktopTimeoutHint)),
                SchemaFieldSpec(videoNs, const [
                  'pollTimeoutMs',
                ], copy: FieldCopy(label: l10n.mediaDesktopPollTimeout, hint: l10n.mediaDesktopTimeoutHint)),
              ],
            ),
        ], settings: settings),
      ],
    );
  }

  Widget _kindSection(
    BuildContext context, {
    required EngineSettings settings,
    required SettingsEditSession editor,
    required String ns,
    required String title,
    required String hint,
    required List<MobileModelInfo> models,
  }) {
    final l10n = context.l10n;
    final enabledField = FieldRef(ns, const ['enabled']);
    final defaultField = FieldRef(ns, const ['defaultModel']);
    final enabled = settings.valueOf(enabledField) == true;
    final selected = settings.valueOf(defaultField)?.toString() ?? '';
    final writable = settings.canWrite(ns);
    final saving = settings.isSaving(enabledField) || settings.isSaving(defaultField);
    final modelName = models.where((model) => model.id == selected).map((model) => model.name).firstOrNull;
    final defaultLabel = selected.isEmpty ? l10n.engineFieldAuto : modelName ?? selected;
    final canChoose = writable && !saving && models.isNotEmpty;
    return SettingsSection(
      title: title,
      children: [
        EngineFieldRow(
          title: l10n.mediaDesktopEnable,
          subtitle: hint,
          enabled: writable && !saving,
          trailing: Switch.adaptive(
            value: enabled,
            onChanged: feelToggle(
              writable && !saving
                  ? (on) {
                      editor.clearError(enabledField);
                      unawaited(editor.set(enabledField, on));
                    }
                  : null,
            ),
          ),
        ),
        EngineFieldRow(
          title: l10n.mediaSettingsDefaultModel,
          subtitle: models.isEmpty ? l10n.mediaDesktopNoModels : null,
          value: defaultLabel,
          enabled: canChoose,
          onTap: canChoose
              ? () => unawaited(
                  showChoiceSheet(
                    context,
                    title: l10n.mediaSettingsDefaultModel,
                    options: [
                      (null, l10n.engineFieldAuto),
                      for (final model in models) (model.id, '${model.name} · ${model.id}'),
                    ],
                    selected: selected.isEmpty ? null : selected,
                    onSelect: (value) {
                      final next = value is String ? value : '';
                      unawaited(editor.set(defaultField, next));
                    },
                  ),
                )
              : null,
        ),
        if (settings.errorOf(defaultField) case final error?) MediaInlineError(error),
      ],
    );
  }
}
