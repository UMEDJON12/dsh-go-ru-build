import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/settings_state.dart';
import '../common/unfocused_editing_actions.dart';
import '../engine_settings/field_sheets.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'settings_widgets.dart';

String _sizeText(double scale) => (scale * ChatTextSize.base).toString().replaceFirst(RegExp(r'\.0$'), '');

class ChatTextSizeTile extends ConsumerWidget {
  const ChatTextSizeTile({super.key, required this.tint});

  final int tint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(settingsProvider.select((s) => s.chatTextScale));
    final l10n = context.l10n;
    final ru = l10n.localeName == 'ru';
    final exact = SettingsTile(
      title: ru ? 'Точный размер текста' : null,
      icon: AppIcons.textSize,
      tint: tint,
      spot: Spots.chatTextSize,
      value: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.3),
        child: Text(
          ru ? _sizeText(scale).replaceFirst('.', ',') : _sizeText(scale),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      onTap: () async {
        // The keyboard can evict this row from the lazy list.
        final settings = ref.read(settingsProvider.notifier);
        final next = await showFieldSheet<double>(context, (_) => _ChatTextSizeSheet(scale));
        if (next != null) await settings.setChatTextScale(next);
      },
    );
    if (!ru) return exact;
    // RU.5 quick choices and 1.9.0's precise size use the very same stored
    // ratio. Custom numbers deliberately select none of the presets.
    final presets = [
      (0.9, l10n.stateSizeSmall),
      (1.0, l10n.stateSizeStandard),
      (1.15, l10n.stateSizeLarge),
      (1.3, l10n.stateSizeExtraLarge),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
            child: Semantics(
              container: true,
              header: true,
              child: Text(l10n.hubSettingsChatTextSize, style: settingsTitleStyle(context)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in presets)
                  _SizeChoice(label, value == scale, () => ref.read(settingsProvider.notifier).setChatTextScale(value)),
              ],
            ),
          ),
          // Search still jumps to the editable size control.
          // SettingsTile owns the label, role, current value and tap action.
          // Another button container here would be an empty focus stop.
          exact,
        ],
      ),
    );
  }
}

class _SizeChoice extends StatelessWidget {
  const _SizeChoice(this.label, this.selected, this.activate);
  final String label;
  final bool selected;
  final VoidCallback activate;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    inMutuallyExclusiveGroup: true,
    label: label,
    excludeSemantics: true,
    onTap: activate,
    child: ChoiceChip(
      materialTapTargetSize: MaterialTapTargetSize.padded,
      label: Text(label),
      selected: selected,
      onSelected: (_) => activate(),
    ),
  );
}

class _ChatTextSizeSheet extends StatefulWidget {
  const _ChatTextSizeSheet(this.scale);

  final double scale;

  @override
  State<_ChatTextSizeSheet> createState() => _ChatTextSizeSheetState();
}

class _ChatTextSizeSheetState extends State<_ChatTextSizeSheet> {
  late final _controller = TextEditingController.fromValue(_selectedSize(widget.scale));

  TextEditingValue _selectedSize(double scale) {
    final text = _sizeText(scale);
    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _draftScale {
    final input = _controller.text.trim().replaceFirst(',', '.');
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(input)) return null;
    final size = double.tryParse(input);
    if (size == null) return null;
    final scale = size / ChatTextSize.base;
    return ChatTextSize.isValidScale(scale) ? scale : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final draft = _draftScale;
    final range = l10n.tavernNumberRange('${ChatTextSize.min}', '${ChatTextSize.max}');
    // Match chat: system scaling can be nonlinear, so apply it to the base size first.
    final systemSize = MediaQuery.textScalerOf(context).scale(ChatTextSize.base);
    return FieldSheetFrame(
      title: l10n.hubSettingsChatTextSize,
      actions: SheetActions(
        secondary: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(l10n.commonCancel)),
        primary: FilledButton(
          onPressed: draft == null ? null : () => Navigator.pop(context, draft),
          child: Text(l10n.commonSave),
        ),
      ),
      children: [
        Semantics(
          container: true,
          child: UnfocusedEditingActions(
            controller: _controller,
            singleLine: true,
            onChanged: (_) => setState(() {}),
            builder: (context, focus) => TextField(
              focusNode: focus,
              autofocus: UnfocusedEditingActions.autofocus(context, true),
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: l10n.localeName == 'ru' ? 'Размер текста' : null,
                helperText: range,
                helperMaxLines: 3,
                errorText: draft == null ? range : null,
                errorMaxLines: 3,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.chatPreview, style: Theme.of(context).textTheme.labelLarge),
            TextButton(
              onPressed: () => setState(() => _controller.value = _selectedSize(1)),
              child: Text(l10n.remoteRestoreDefault),
            ),
          ],
        ),
        SheetCard(
          child: Text(
            l10n.viewEmptySubtitle,
            style: AppType.chatBody(context).copyWith(fontSize: systemSize * (draft ?? widget.scale)),
            textScaler: TextScaler.noScaling,
          ),
        ),
      ],
    );
  }
}
