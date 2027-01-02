// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:gpt_markdown/gpt_markdown.dart' show TappableTextSpan;

import '../../../l10n/l10n.dart';

import '../../../l10n/l10n.dart';
import '../../../state/chat_state.dart';
import '../../../state/composer_quote.dart' show splitQuote;
import '../../common/expand_reveal.dart';
import '../../plugins/native/message_plugin_menu.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../media/generate_header.dart';
import '../media/media_format.dart' show mediaParamsLine;
import '../render/open_web_link.dart';
import '../render/reading_paragraph.dart';
import '../render/web_links.dart';
import '../mention/mention_chip.dart';
import '../mention/mention_syntax.dart';
import '../secret_mask.dart';
import 'foldable_message.dart';
import 'message_actions.dart';
import 'message_selection.dart';
import 'quote_chip.dart';
import 'theme_role_tag.dart';

/// 用户消息:**右对齐的软气泡**,比页面深一档,像"按进去"的。
///
/// 禁配:气泡底上只用主文字 / 次级文字;三级文字(4.32)与主色(4.22)
/// 不过 AA。
///
/// 长按气泡里的字就地选字([MessageSelection])，可直接「编辑后重发」([onEdit])；
/// 选区上的「更多」打开完整菜单。
///
/// 以引用块开头的消息(引用追问),引文画在气泡顶部([BubbleQuote]),
/// 下面是正文;复制、选择文字、编辑拿到的仍是发出去的原文。
///
/// 可识别的凭据(API Key、令牌、私钥、地址里的密码)只在屏幕上遮挡
/// ([SecretText]);复制、选择文字、编辑拿到的都是原文。已发送的消息每段
/// 带眼睛可以显示,乐观气泡只遮挡。
class UserBubble extends StatelessWidget {
  const UserBubble({
    super.key,
    required this.text,
    this.item,
    this.attachments,
    this.pendingLabel,
    this.upload,
    this.foldAfterLines = 0,
    this.pendingIcon = AppIcons.queued,
    this.pendingActions = const [],
    this.onEdit,
    this.onBranchBefore,
    this.onQuote,
    this.onTap,
    this.stamp,
  });

  final String text;

  /// Durable transcript item; null for optimistic pending bubbles or standalone previews.
  final UserChatItem? item;

  /// Images and file cards, shown right-aligned above the bubble (附件不塞进
  /// 气泡里)。
  final Widget? attachments;

  /// 非空 = 乐观气泡(还没被 DSH 回显),显示在气泡下方("发送中" / "排队中")。
  final String? pendingLabel;
  final ValueListenable<PromptUpload?>? upload;
  final int foldAfterLines;
  final IconData pendingIcon;

  /// Small text actions after the pending label ("改为插话", "撤回").
  final List<(String, VoidCallback)> pendingActions;

  /// "编辑后重发" in the selection toolbar and the full menu. Optimistic
  /// bubbles leave it out; they have "撤回" instead.
  final VoidCallback? onEdit;
  final VoidCallback? onBranchBefore;

  /// "引用" in the long-press menu (and in 选择文字); null leaves it out.
  final ValueChanged<String>? onQuote;

  /// A tap on the bubble (its text or its padding); the list opens [stamp].
  final VoidCallback? onTap;

  /// The line under the bubble that a tap opens (when it was sent).
  final Widget? stamp;

  /// What the bubble shows: a generation request without its header.
  String get _shown => GenerateHeader.parse(text)?.description ?? text;

  Future<void> _menu(BuildContext context) async {
    final onEdit = this.onEdit;
    final onQuote = this.onQuote;
    final action = await showMessageMenu(
      context,
      // 菜单顶部的预览也是显示,同样遮挡;预览会把 `**` 当粗体删掉,
      // 所以这里用 •。
      text: maskSecrets(_shown, mark: '•'),
      extra: item == null ? const [] : nativeUserMessageMenuGroups(context, item!, text: _shown),
      actions: [
        MessageAction.copy,
        MessageAction.selectText,
        if (onQuote != null) MessageAction.quote,
        if (onEdit != null) MessageAction.edit,
        if (onBranchBefore != null) MessageAction.branchBefore,
      ],
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case MessageAction.copy:
        await copyMessage(context, _shown);
      case MessageAction.selectText:
        await showSelectTextSheet(context, _shown, onQuote: onQuote);
      case MessageAction.edit:
        onEdit?.call();
      case MessageAction.branchBefore:
        onBranchBefore?.call();
      case MessageAction.quote:
        // The message's own words: an earlier quote it opened with stays out.
        onQuote?.call(splitQuote(_shown).body);
      case MessageAction.share ||
          MessageAction.readAloud ||
          MessageAction.secondLook ||
          MessageAction.regenerate ||
          MessageAction.branch:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final surfaces = DshSurfaces.of(context);
    final themeStyle = DshThemeStyle.of(context);
    final scheme = Theme.of(context).colorScheme;
    final bubbleVariant = themeStyle.components.userBubbleStyle;
    final textColor = switch (bubbleVariant) {
      ThemeUserBubbleStyle.accent => scheme.onPrimaryContainer,
      ThemeUserBubbleStyle.minimal => scheme.onSurface,
      ThemeUserBubbleStyle.gradient => scheme.onPrimary,
      _ => surfaces.onUserBubble,
    };
    final style = AppType.chatBody(context, color: textColor);
    // A generation request (generation mode's parameter header on the first
    // line): the description is the bubble, the parameters a small line under
    // the bubble; the header itself is for the host's plugin.
    final generate = GenerateHeader.parse(text);
    final shown = generate?.description ?? text;
    final (:quote, :body) = splitQuote(shown);
    final interactive = pendingLabel == null;
    // Long-press selects in place. `@` references draw as chips; text with a
    // credential stays a plain SecretText.
    final ownText = quote == null ? shown : body;
    void openMenu() => _menu(context);
    final accessible = ChatReadingScope.of(context);
    final chunks = accessible || chatWebLinks(ownText).isNotEmpty ? _userReadingChunks(ownText) : const <_UserChunk>[];
    Widget textPart(String text) => ReferenceText(text, style: style, interactive: interactive);
    final splitForReading =
        chunks.length > 1 ||
        (chunks.length == 1 && (chunks.single.code != null || chatWebLinks(chunks.single.text).isNotEmpty));
    Widget paragraph(_UserChunk chunk, int index) {
      final code = chunk.code;
      final masked = code == null ? null : maskSecrets(code, mark: '•');
      final l10n = context.l10n;
      final copyLabel = code == masked ? l10n.chatCopyCode : '${l10n.chatCopyCode} (${l10n.viewShareRedacted})';
      if (chunk.tableRule) {
        // Dashes and alignment marks are presentation, not an extra table row.
        return ExcludeSemantics(key: ValueKey(index), child: textPart(chunk.text));
      }
      if ((code == null ? _userLinkSpan(context, chunk.text, style) : null) case final span?) {
        return ReadingParagraph(
          key: ValueKey(index),
          span: span,
          direction: Directionality.of(context),
          header: chunk.heading || index == 0,
          onLongPress: openMenu,
          onTap: index == 0 ? onTap : null,
        );
      }
      return Semantics(
        key: ValueKey(index),
        container: true,
        header: chunk.heading || index == 0,
        onLongPress: openMenu,
        onTap: index == 0 ? onTap : null,
        hint: index == 0 && onTap != null ? l10n.commonDetails : null,
        customSemanticsActions: masked == null
            ? null
            : {CustomSemanticsAction(label: copyLabel): () => copyMessage(context, masked)},
        child: textPart(chunk.text),
      );
    }

    Widget content = splitForReading
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < chunks.length; index++) ...[
                paragraph(chunks[index], index),
                if (chunks[index].emptyLines > 0)
                  ExcludeSemantics(
                    child: SelectionContainer.disabled(
                      child: Text('${'\n' * (chunks[index].emptyLines - 1)} ', style: style),
                    ),
                  ),
              ],
            ],
          )
        : textPart(ownText);
    if (quote != null) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The quote is display too: credentials in it stay masked.
          BubbleQuote(
            maskSecrets(quote, mark: '•'),
            color: bubbleVariant == ThemeUserBubbleStyle.gradient ? textColor : null,
          ),
          if (body.isNotEmpty) ...[const SizedBox(height: 6), content],
        ],
      );
    }

    // Its own semantics node, carrying the text; a screen reader's long-press
    // opens the menu.
    final Decoration bubbleDecoration = themeStyle.pack == null
        ? ShapeDecoration(color: surfaces.userBubble, shape: AppShape.bubble)
        : switch (bubbleVariant) {
            ThemeUserBubbleStyle.soft => ShapeDecoration(color: surfaces.userBubble, shape: themeStyle.bubbleShape()),
            ThemeUserBubbleStyle.outlined => ShapeDecoration(
              color: surfaces.userBubble.withValues(alpha: 0.72),
              shape: themeStyle.bubbleShape(
                themeStyle.userBubbleBorder ?? scheme.outlineVariant,
                themeStyle.borderWidth.clamp(0.8, 2.0),
              ),
            ),
            ThemeUserBubbleStyle.accent => ShapeDecoration(
              color: scheme.primaryContainer,
              shape: themeStyle.bubbleShape(),
            ),
            ThemeUserBubbleStyle.minimal => BoxDecoration(
              border: Border(right: BorderSide(color: themeStyle.rule ?? scheme.primary, width: 2.5)),
            ),
            ThemeUserBubbleStyle.gradient => ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary,
                  Oklch.fromColor(scheme.primary).copyWith(h: (Oklch.fromColor(scheme.primary).h + 24) % 360).toColor(),
                ],
              ),
              shape: themeStyle.bubbleShape(),
            ),
          };
    final bubble = Semantics(
      container: !splitForReading,
      explicitChildNodes: splitForReading,
      header: splitForReading ? null : true,
      onLongPress: splitForReading ? null : openMenu,
      // The padding's taps; the text's come through MessageSelection.
      child: GestureDetector(
        excludeFromSemantics: splitForReading,
        onTap: onTap,
        child: DecoratedBox(
          decoration: bubbleDecoration,
          child: Padding(
            padding: themeStyle.pack == null
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
                : EdgeInsets.symmetric(
                    horizontal: themeStyle.shapes.bubblePadH,
                    vertical: themeStyle.shapes.bubblePadV,
                  ),
            child: MessageSelection(
              text: _shown,
              onQuote: onQuote,
              onEdit: onEdit,
              onMore: openMenu,
              onTap: onTap,
              extraActions: item == null
                  ? null
                  : (selected, clearSelection) => nativeSelectionToolbarItems(
                      context,
                      resolveMessageId: (ref, sessionId) =>
                          ref.read(chatProvider(sessionId).notifier).userMessageId(item!),
                      selected: selected,
                      clearSelection: clearSelection,
                    ),
              includeTapSemantics: !splitForReading,
              child: foldAfterLines == 0
                  ? content
                  : FoldableMessage(key: ValueKey(item?.seq), lines: foldAfterLines, color: textColor, child: content),
            ),
          ),
        ),
      ),
    );

    final roleTag = themeStyle.pack == null ? null : themeRoleTag(context, themeStyle, user: true);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth * (themeStyle.pack == null ? 0.82 : themeStyle.shapes.bubbleMaxWidth);
        // Explicit nodes: the bubble's long-press node must not pull the
        // attachments' labels into one merged node.
        return Semantics(
          explicitChildNodes: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ?roleTag,
              if (attachments case final a?)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: pendingLabel == null ? a : Opacity(opacity: 0.72, child: a),
                ),
              if (attachments != null && shown.trim().isNotEmpty) const SizedBox(height: 8),
              if (shown.trim().isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: AnimatedOpacity(
                    opacity: pendingLabel == null ? 1 : 0.72,
                    duration: AppMotion.of(context, AppMotion.quick),
                    child: bubble,
                  ),
                ),
              if (generate case (:final header, description: _))
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: shown.trim().isEmpty && attachments == null ? 0 : GenerateParamsLine.gap,
                      right: GenerateParamsLine.inset,
                    ),
                    child: GenerateParamsLine(header: header),
                  ),
                ),
              ?stamp,
              _PendingSlot(label: pendingLabel, icon: pendingIcon, actions: pendingActions, upload: upload),
            ],
          ),
        );
      },
    );
  }
}

/// Expose a URL written as part of a plain user message, while leaving its
/// original punctuation visible. SecretText and mention chips still take
/// precedence over URL linking.
InlineSpan? _userLinkSpan(BuildContext context, String text, TextStyle style) {
  if (!text.contains('://') ||
      parseMessageMentions(text, labels: MentionLabels.all).isNotEmpty ||
      findSecrets(text).isNotEmpty) {
    return null;
  }
  final spans = <InlineSpan>[];
  var from = 0;
  for (final link in chatWebLinks(text)) {
    if (link.start > from) spans.add(TextSpan(text: text.substring(from, link.start)));
    spans.add(
      TappableTextSpan(
        text: link.text,
        style: const TextStyle(decoration: TextDecoration.underline),
        onTap: () => openChatWebLink(context, link.text, confirm: true),
      ),
    );
    from = link.end;
  }
  if (spans.isEmpty) return null;
  if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
  return TextSpan(children: spans, style: style);
}

typedef _UserChunk = ({String text, bool heading, String? code, bool tableRule, int emptyLines});

final _userLines = RegExp(r'[^\n]*(?:\n|$)');
final _userHeading = RegExp(r'^ {0,3}#{1,6}(?:[ \t]|$)');
final _userListItem = RegExp(r'^[ \t]*(?:[-+*]|\d{1,9}[.)])[ \t]+');
final _userFence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _userQuote = RegExp(r'^ {0,3}(?:>[ \t]?)+');
final _userPipes = RegExp(r'(?<!\\)\|');
final _userTableCellRule = RegExp(r'^\s*:?-{1,}:?\s*$');
final _userBreak = RegExp(r'\r?\n(?:[ \t]*\r?\n)*$');

List<String> _userTableCells(String line) {
  var row = line.replaceFirst(_userQuote, '').trim();
  if (!_userPipes.hasMatch(row)) return const [];
  if (row.startsWith('|')) row = row.substring(1);
  if (row.endsWith('|') && !row.endsWith(r'\|')) row = row.substring(0, row.length - 1);
  return row.split(_userPipes);
}

/// Split the existing plaintext presentation at structural reading boundaries.
/// Do not re-render submitted Markdown: backticks, bullet markers, and text are
/// still visible exactly as sent. Breaking inside a detected credential would
/// defeat the masking of its fragments, so skip such boundaries.
List<_UserChunk> _userReadingChunks(String text) {
  final starts = <int>[0];
  final headings = <int>{};
  final tableRules = <int>{};
  final blocks = <int, ({int end, String code})>{};
  final secrets = findSecrets(text);
  var nextIsSeparate = false;
  var blank = false;
  var fenceStart = 0;
  var codeStart = 0;
  String? fence;
  var previousQuote = false;
  var tableWidth = 0;
  var delimiterIndex = -1;

  void cut(int at) {
    if (at != starts.last && !secrets.any((secret) => secret.start < at && at < secret.end)) starts.add(at);
  }

  final rows = _userLines.allMatches(text).where((row) => row.start != row.end).toList(growable: false);
  String lineText(Match row) => row.group(0)!.replaceFirst(RegExp(r'\r?\n$'), '');
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    final line = lineText(row);
    final marker = _userFence.firstMatch(line);
    if (fence != null) {
      final closing = marker?.group(1);
      if (closing != null &&
          closing[0] == fence[0] &&
          closing.length >= fence.length &&
          marker!.group(2)!.trim().isEmpty) {
        final end = row.start + line.length;
        var code = text.substring(codeStart, row.start);
        if (code.endsWith('\n')) code = code.substring(0, code.length - (code.endsWith('\r\n') ? 2 : 1));
        blocks[fenceStart] = (end: end, code: code);
        fence = null;
        nextIsSeparate = true;
      }
      continue;
    }
    if (line.trim().isEmpty) {
      blank = true;
      previousQuote = false;
      tableWidth = 0;
      continue;
    }

    final heading = _userHeading.hasMatch(line);
    final listItem = _userListItem.hasMatch(line);
    final quoted = _userQuote.hasMatch(line);
    final cells = _userTableCells(line);
    final insideTable = tableWidth > 0;
    final isRule = insideTable && i == delimiterIndex;
    var tableHeader = false;
    if (marker != null || quoted != previousQuote || heading || listItem || cells.length != tableWidth) {
      tableWidth = 0;
    }
    if (tableWidth == 0 && marker == null && cells.length > 1 && i + 1 < rows.length) {
      final next = lineText(rows[i + 1]);
      final rule = _userTableCells(next);
      if (_userQuote.hasMatch(next) == quoted &&
          rule.length == cells.length &&
          rule.every(_userTableCellRule.hasMatch)) {
        tableWidth = cells.length;
        delimiterIndex = i + 1;
        tableHeader = true;
      }
    }
    if (heading ||
        listItem ||
        marker != null ||
        blank ||
        nextIsSeparate ||
        quoted != previousQuote ||
        insideTable ||
        tableHeader) {
      cut(row.start);
    }
    if (heading || tableHeader) headings.add(row.start);
    if (isRule && starts.last == row.start) tableRules.add(row.start);
    previousQuote = quoted;
    if (marker != null) {
      fence = marker.group(1);
      fenceStart = row.start;
      codeStart = row.end;
    }
    blank = false;
    nextIsSeparate = heading;
  }

  // An unfinished fence consumes the remainder as one readable block. Copy
  // still leaves out the opening delimiter, as for a normal fenced block.
  if (fence != null) blocks[fenceStart] = (end: text.length, code: text.substring(codeStart));

  final result = <_UserChunk>[];
  for (var i = 0; i < starts.length; i++) {
    final start = starts[i];
    final end = i + 1 < starts.length ? starts[i + 1] : text.length;
    final raw = text.substring(start, end);
    final gap = i + 1 < starts.length ? _userBreak.firstMatch(raw) : null;
    final contentEnd = gap == null ? raw.length : gap.start;
    final code = blocks[start];
    result.add((
      text: raw.substring(0, contentEnd),
      heading: headings.contains(start),
      code: code != null && code.end <= end && text.substring(code.end, end).trim().isEmpty ? code.code : null,
      tableRule: tableRules.contains(start),
      emptyLines: gap == null ? 0 : '\n'.allMatches(gap.group(0)!).length - 1,
    ));
  }
  return result;
}

/// [_PendingMeta] 的位置:回显时(同一行,标签变成 null)这一行和输入条上
/// 的胶囊同一节奏收起,气泡平稳落位,不会"啪"地矮一截。收起途中还画着
/// 最后一次的状态。
class _PendingSlot extends StatefulWidget {
  const _PendingSlot({required this.label, required this.icon, required this.actions, required this.upload});

  final ValueListenable<PromptUpload?>? upload;

  final String? label;
  final IconData icon;
  final List<(String, VoidCallback)> actions;

  @override
  State<_PendingSlot> createState() => _PendingSlotState();
}

class _PendingSlotState extends State<_PendingSlot> {
  late _PendingMeta? _last = _meta();

  _PendingMeta? _meta() => switch (widget.label) {
    final label? => _PendingMeta(label: label, icon: widget.icon, actions: widget.actions),
    null => null,
  };

  @override
  void didUpdateWidget(_PendingSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Echoed: keep the last line (without its buttons) while it folds away.
    _last =
        _meta() ??
        switch (_last) {
          final last? => _PendingMeta(label: last.label, icon: last.icon, actions: const []),
          null => null,
        };
  }

  @override
  Widget build(BuildContext context) => ExpandReveal(
    open: widget.label != null,
    duration: AppMotion.standard,
    curve: AppMotion.std,
    child: Align(
      alignment: Alignment.centerRight,
      child: switch (widget.upload) {
        null => _last ?? const SizedBox.shrink(),
        final upload => ValueListenableBuilder(
          valueListenable: upload,
          child: _last,
          builder: (context, progress, child) {
            if (progress == null) return child ?? const SizedBox.shrink();
            final l = context.l10n;
            final file = l.fileUploadPercent(progress.percent, progress.name);
            return _PendingMeta(
              label: l.fileUploadProgress(progress.index, progress.count, file),
              icon: AppIcons.uploadToHost,
              actions: const [],
              singleLine: true,
            );
          },
        ),
      },
    ),
  );
}

/// 乐观气泡下方的状态与文字操作;放不下时按可用宽度换行。
///
/// 右端与气泡的直边对齐(缩进 8):只有状态时状态文字留 8;有操作时最后
/// 一个操作自带左右 8 的点按区,文字同样停在 8 处。
class _PendingMeta extends StatelessWidget {
  const _PendingMeta({required this.label, required this.icon, required this.actions, this.singleLine = false});

  final bool singleLine;

  final String label;
  final IconData icon;
  final List<(String, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = DshColors.of(context).textTertiary;
    final style = theme.textTheme.labelSmall?.copyWith(color: muted);
    return Padding(
      padding: EdgeInsets.only(top: actions.isEmpty ? 4 : 0, right: actions.isEmpty ? 8 : 0),
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: muted),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  style: style,
                  maxLines: singleLine ? 1 : null,
                  overflow: singleLine ? TextOverflow.ellipsis : null,
                ),
              ),
            ],
          ),
          for (final (text, onTap) in actions)
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.compact,
                textStyle: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              child: Text(text),
            ),
        ],
      ),
    );
  }
}

/// 「图像 · 3:4 · 2 张」 under a generation request: the pending line's look
/// (12 icon, small tertiary text), its right end 8 in from the bubble's
/// straight edge.
class GenerateParamsLine extends StatelessWidget {
  const GenerateParamsLine({super.key, required this.header});

  final GenerateHeader header;

  /// Bubble → line.
  static const gap = 4.0;

  /// The bubble's right edge → the line's end.
  static const inset = 8.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = DshColors.of(context).textTertiary;
    final video = header.kind == GenerateKind.video;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(video ? AppIcons.generateVideo : AppIcons.generateImage, size: 12, color: muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            mediaParamsLine(
              video: video,
              aspect: header.aspect,
              count: header.count,
              seconds: header.seconds,
              resolution: header.resolution,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.tabular(theme.textTheme.labelSmall!.copyWith(color: muted)),
          ),
        ),
      ],
    );
  }
}
