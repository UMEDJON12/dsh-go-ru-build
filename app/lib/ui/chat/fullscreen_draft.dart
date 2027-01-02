import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// The dock has unbounded height and its Scaffold has consumed the IME inset.
/// Use the window metrics once, at the root overlay, instead of sizing the dock.
class FullscreenDraft extends StatefulWidget {
  const FullscreenDraft({
    super.key,
    required this.groupId,
    required this.undo,
    required this.onDone,
    required this.child,
  });

  final Object groupId;
  final UndoHistoryController undo;
  final VoidCallback onDone;
  final Widget child;

  @override
  State<FullscreenDraft> createState() => _FullscreenDraftState();
}

class _FullscreenDraftState extends State<FullscreenDraft> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => BlockSemantics(
    // A portal's semantics are attached to its in-route anchor. Blocking
    // siblings at the overlay (above that anchor) would prune the editor too.
    child: OverlayPortal(
      controller: _portal,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: _editor,
      child: const SizedBox(width: double.infinity, height: 48),
    ),
  );

  Widget _editor(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      // Keep keyboard traversal inside the overlay while the chat stays mounted.
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        scopesRoute: true,
        child: FocusScope(
          child: MediaQuery.fromView(
            view: View.of(context),
            child: Scaffold(
              backgroundColor: Theme.of(context).colorScheme.surface,
              body: SafeArea(
                child: TextFieldTapRegion(
                  groupId: widget.groupId,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: AppSpace.floatingWidth),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    container: true,
                                    header: true,
                                    child: Text(
                                      l10n.commonEdit,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.titleMedium,
                                    ),
                                  ),
                                ),
                                ValueListenableBuilder(
                                  valueListenable: widget.undo,
                                  builder: (context, value, _) => Row(
                                    children: [
                                      IconButton(
                                        tooltip: l10n.macMenuUndo,
                                        icon: const Icon(AppIcons.skipBack),
                                        onPressed: value.canUndo ? widget.undo.undo : null,
                                      ),
                                      IconButton(
                                        tooltip: l10n.macMenuRedo,
                                        icon: const Icon(AppIcons.skipForward),
                                        onPressed: value.canRedo ? widget.undo.redo : null,
                                      ),
                                    ],
                                  ),
                                ),
                                Semantics(
                                  button: true,
                                  container: true,
                                  label: l10n.commonDone,
                                  onTap: widget.onDone,
                                  excludeSemantics: true,
                                  child: TextButton(
                                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                                    onPressed: widget.onDone,
                                    child: Text(l10n.commonDone),
                                  ),
                                ),
                              ],
                            ),
                            Expanded(child: widget.child),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
