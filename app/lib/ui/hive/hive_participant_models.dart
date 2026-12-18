import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/hive_state.dart';
import '../chat/model_sheet.dart' show effortLabel;
import 'hive_bits.dart' show hiveTry;
import 'hive_model_fields.dart';

/// Catalog discovery is per participant and lazy. Merely opening the New Group
/// form or a room's settings does not launch discovery.
class HiveParticipantModels extends ConsumerStatefulWidget {
  const HiveParticipantModels({
    super.key,
    required this.agent,
    required this.target,
    required this.choice,
    this.effective,
    this.effectiveModelLabel,
    this.busy = false,
    required this.onChange,
  });

  final String agent;
  final HiveAgentModelTarget? target;
  final HiveModelChoice choice;
  final HiveModelChoice? effective;
  final String? effectiveModelLabel;
  final bool busy;
  final FutureOr<void> Function(HiveModelChoice next) onChange;

  @override
  ConsumerState<HiveParticipantModels> createState() => _HiveParticipantModelsState();
}

class _HiveParticipantModelsState extends ConsumerState<HiveParticipantModels> {
  bool _activated = false, _applying = false;
  String? _requestedEffortModel;
  ProviderSubscription<AsyncValue<HiveAgentModelCatalog>>? _catalogHold, _effortHold;

  @override
  void didUpdateWidget(HiveParticipantModels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _activated = false;
      _catalogHold?.close();
      _catalogHold = null;
    }
    if (oldWidget.target != widget.target || oldWidget.choice.model != widget.choice.model) {
      _requestedEffortModel = null;
      _effortHold?.close();
      _effortHold = null;
    }
  }

  bool _needsEffortDiscovery(HiveAgentModelCatalog catalog, String? model) =>
      model != null && catalog.models.containsKey(model) && !catalog.reasoningByModel.containsKey(model);

  Map<String, String> _confirmedLevels(HiveAgentModelTarget target, HiveAgentModelCatalog catalog, String? model) =>
      _needsEffortDiscovery(catalog, model) && model == _requestedEffortModel
      ? ref.read(hiveAgentModelEffortProvider((target: target, model: model!))).asData?.value.reasoningFor(model) ??
            const {}
      : catalog.reasoningFor(model);

  Map<String, String> _labels(Map<String, String> raw) => {
    for (final entry in raw.entries) entry.key: effortLabel(entry.key, entry.value),
  };

  Future<Map<String, String>?> _load({required bool reasoning}) async {
    final target = widget.target, model = widget.choice.model;
    if (!mounted || target == null || widget.busy || _applying) return null;
    if (!_activated) setState(() => _activated = true);
    try {
      final provider = hiveAgentModelCatalogProvider(target);
      _catalogHold ??= ref.listenManual(provider, (_, _) {});
      final catalog = ref.read(provider).asData?.value ?? await ref.read(provider.future);
      if (!mounted || target != widget.target || widget.busy || catalog == null || !catalog.canEdit) return null;
      if (!reasoning) return catalog.models;
      if (model != widget.choice.model) return null;
      if (!_needsEffortDiscovery(catalog, model)) return _labels(catalog.reasoningFor(model));
      setState(() => _requestedEffortModel = model);
      final effortProvider = hiveAgentModelEffortProvider((target: target, model: model!));
      // The query starts from a tap, before the scheduled build watches it.
      _effortHold ??= ref.listenManual(effortProvider, (_, _) {});
      final HiveAgentModelCatalog details = await ref.read(effortProvider.future);
      if (!mounted || target != widget.target || model != widget.choice.model || widget.busy || !details.canEdit) {
        return null;
      }
      return _labels(details.reasoningFor(model));
    } catch (_) {
      // The provider states expose failure via a localized live region below.
      return null;
    }
  }

  @override
  void dispose() {
    _catalogHold?.close();
    _effortHold?.close();
    super.dispose();
  }

  Future<void> _change(HiveModelChoice next) async {
    final target = widget.target;
    if (_applying || widget.busy || target == null) return;
    final catalog = ref.read(hiveAgentModelCatalogProvider(target)).asData?.value;
    if (catalog == null || !catalog.canEdit) return;
    if (next.model != null && !catalog.models.containsKey(next.model)) return;
    if (next.reasoningEffort != null &&
        !_confirmedLevels(target, catalog, next.model).containsKey(next.reasoningEffort)) {
      return;
    }
    setState(() => _applying = true);
    try {
      await hiveTry(context, () async => widget.onChange(next));
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n, target = widget.target;
    final discovery = _activated && target != null ? ref.watch(hiveAgentModelCatalogProvider(target)) : null;
    final catalog = discovery?.asData?.value;
    final choice = widget.choice;
    final model = choice.model;
    final effortQuery =
        target != null &&
            model != null &&
            _requestedEffortModel == model &&
            catalog != null &&
            _needsEffortDiscovery(catalog, model)
        ? (target: target, model: model)
        : null;
    final effortDiscovery = effortQuery == null ? null : ref.watch(hiveAgentModelEffortProvider(effortQuery));
    final models = catalog?.models ?? const <String, String>{};
    final levels = _labels(
      (effortQuery == null ? catalog : effortDiscovery?.asData?.value)?.reasoningFor(model) ?? const {},
    );
    final effectiveModel = widget.effective?.model ?? model ?? catalog?.currentModel;
    final modelLabel = effectiveModel == null
        ? null
        : (widget.effectiveModelLabel ?? models[effectiveModel] ?? effectiveModel);
    final effectiveEffort = widget.effective?.reasoningEffort ?? choice.reasoningEffort ?? catalog?.currentEffort;
    final effortLabelNow = effectiveEffort == null ? null : effortLabel(effectiveEffort, levels[effectiveEffort]);
    final canEdit = target != null && !_applying && !widget.busy && (catalog?.canEdit ?? true);
    final roomChoice = widget.effective != null;
    final knowsLevels = catalog != null && (!_needsEffortDiscovery(catalog, model) || effortDiscovery?.asData != null);
    final unavailable =
        target == null ||
        catalog?.canEdit == false ||
        (catalog != null && models.isEmpty && knowsLevels && levels.isEmpty);
    String? withNext(String? label, String? next) =>
        label != null && next != null && next != label ? l10n.hiveSeatModelNextValue(label, next) : label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HiveModelField(
          key: ValueKey((target, 'model')),
          agent: widget.agent,
          caption: l10n.hiveSeatModelCaption,
          current: model,
          currentLabel: withNext(
            modelLabel,
            model != null && model != effectiveModel ? (models[model] ?? model) : null,
          ),
          fallbackLabel: roomChoice ? modelLabel : null,
          options: models,
          prepare: catalog == null ? () => _load(reasoning: false) : null,
          onSelected: canEdit
              ? (nextModel) {
                  final effort = choice.reasoningEffort;
                  final currentCatalog = ref.read(hiveAgentModelCatalogProvider(target)).asData?.value;
                  unawaited(
                    _change((
                      model: nextModel,
                      reasoningEffort:
                          effort != null &&
                              currentCatalog != null &&
                              _confirmedLevels(target, currentCatalog, nextModel).containsKey(effort)
                          ? effort
                          : null,
                    )),
                  );
                }
              : null,
        ),
        HiveModelField(
          key: ValueKey((target, 'reasoning')),
          agent: widget.agent,
          caption: l10n.hiveSeatModelReasoning,
          current: choice.reasoningEffort,
          currentLabel: withNext(
            effortLabelNow,
            choice.reasoningEffort != null && choice.reasoningEffort != effectiveEffort
                ? effortLabel(choice.reasoningEffort!, levels[choice.reasoningEffort])
                : null,
          ),
          fallbackLabel: roomChoice ? effortLabelNow : null,
          options: levels,
          prepare: !knowsLevels ? () => _load(reasoning: true) : null,
          onSelected: canEdit ? (effort) => unawaited(_change((model: choice.model, reasoningEffort: effort))) : null,
        ),
        if (widget.busy ||
            _applying ||
            unavailable ||
            discovery?.isLoading == true ||
            effortDiscovery?.isLoading == true ||
            (knowsLevels && levels.isEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.busy
                    ? l10n.hiveSeatModelBusy
                    : _applying
                    ? l10n.hiveSeatModelSaving
                    : discovery?.isLoading == true || effortDiscovery?.isLoading == true
                    ? l10n.hiveSeatModelLoading
                    : unavailable
                    ? l10n.hiveSeatModelUnsupported
                    : l10n.hiveSeatModelNoReasoning,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        if (target != null && (discovery?.hasError == true || effortDiscovery?.hasError == true))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(liveRegion: true, child: Text(l10n.hiveSeatModelError)),
                TextButton(
                  onPressed: () {
                    if (effortQuery == null || discovery?.hasError == true) {
                      ref.invalidate(hiveAgentModelCatalogProvider(target));
                    } else {
                      ref.invalidate(hiveAgentModelEffortProvider(effortQuery));
                    }
                  },
                  child: Text(l10n.hiveSeatModelRetry),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
