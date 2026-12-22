import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme/app_icons.dart';

/// One independent participant setting. Keys never pass through localization;
/// labels come from the agent catalog.
class HiveModelField extends StatefulWidget {
  const HiveModelField({
    super.key,
    required this.agent,
    required this.caption,
    required this.current,
    required this.options,
    this.currentLabel,
    this.fallbackLabel,
    this.onSelected,
    this.prepare,
  });

  final String agent;
  final String caption;
  final String? current;
  final String? currentLabel;
  final String? fallbackLabel;
  final Map<String, String> options;
  final ValueChanged<String?>? onSelected;
  final Future<Map<String, String>?> Function()? prepare;

  @override
  State<HiveModelField> createState() => _HiveModelFieldState();
}

class _HiveModelFieldState extends State<HiveModelField> {
  bool _selecting = false;

  @override
  Widget build(BuildContext context) {
    final HiveModelField(:agent, :caption, :current, :currentLabel, :options, :onSelected) = widget;
    final l10n = context.l10n;
    final defaultLabel = l10n.hiveSeatModelDefault;
    final value = current == null
        ? (widget.fallbackLabel ?? defaultLabel)
        : (currentLabel ?? options[current] ?? current!);
    final label = l10n.hiveSeatModelValue(agent, caption, value);
    Future<void> select() async {
      if (_selecting) return;
      _selecting = true;
      try {
        final prepare = widget.prepare;
        final menu = options.isEmpty && prepare != null ? await prepare() : options;
        if (!mounted ||
            !context.mounted ||
            menu == null ||
            (menu.isEmpty && current == null) ||
            ModalRoute.of(context)?.isCurrent == false ||
            current != widget.current ||
            widget.onSelected == null)
          return;
        // A record distinguishes selecting the default from dismissal.
        final pick = await showDialog<({String? id})>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.hiveSeatModelDisplay(agent, caption)),
            scrollable: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in <String?, String>{null: defaultLabel, ...menu}.entries)
                  Semantics(
                    selected: entry.key == current,
                    button: true,
                    child: ListTile(
                      title: Text(entry.value),
                      selected: entry.key == current,
                      onTap: () => Navigator.of(dialogContext).pop((id: entry.key)),
                      trailing: entry.key == current ? const ExcludeSemantics(child: Icon(AppIcons.selected)) : null,
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(MaterialLocalizations.of(dialogContext).cancelButtonLabel),
              ),
            ],
          ),
        );
        if (!mounted || pick == null || current != widget.current || pick.id == widget.current) return;
        widget.onSelected?.call(pick.id);
      } finally {
        _selecting = false;
      }
    }

    final editable = onSelected != null && (options.isNotEmpty || current != null || widget.prepare != null);
    final content = Semantics(
      container: !editable,
      label: label,
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(child: Text(l10n.hiveSeatModelDisplay(caption, value))),
          if (editable) const Icon(AppIcons.expand, size: 18),
        ],
      ),
    );
    return editable
        ? TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: select,
            child: content,
          )
        : Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: content);
  }
}
