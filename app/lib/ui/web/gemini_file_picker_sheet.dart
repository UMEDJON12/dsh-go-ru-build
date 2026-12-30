import 'dart:async';
import 'dart:io' show Directory, File, FileSystemException, Platform, Process;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/file_size_ru.dart';
import '../../l10n/l10n.dart';
import '../common/app_sheet.dart';
import '../common/sheet_title_bar.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

const String _makeReviewZipBin = '/usr/local/bin/make-review-zip';
const String _workspaceRoot = '/root/workspace';

/// Result returned by [showGeminiFilePickerSheet].
sealed class GeminiFilePickerResult {
  const GeminiFilePickerResult();
}

final class GeminiFilesSelected extends GeminiFilePickerResult {
  const GeminiFilesSelected(this.uris);
  final List<String> uris;
}

final class GeminiUseSystemPicker extends GeminiFilePickerResult {
  const GeminiUseSystemPicker();
}

final class GeminiUseExternalFileManager extends GeminiFilePickerResult {
  const GeminiUseExternalFileManager();
}

/// A local file entry returned by `"searchLocalFiles"` on `dsh/web-files`.
class LocalFileEntry {
  const LocalFileEntry({
    required this.name,
    required this.path,
    required this.uri,
    required this.parentName,
    required this.sizeBytes,
    required this.modifiedMs,
  });

  final String name;
  final String path;
  final String uri;
  final String parentName;
  final int sizeBytes;
  final int modifiedMs;

  static LocalFileEntry? fromMap(Map<Object?, Object?> raw) {
    final name = raw['name'];
    final path = raw['path'];
    final uri = raw['uri'];
    if (name is! String || path is! String || uri is! String || uri.isEmpty) return null;
    final parentName = raw['parentName'];
    final size = raw['sizeBytes'];
    final modified = raw['modifiedMs'];
    return LocalFileEntry(
      name: name,
      path: path,
      uri: uri,
      parentName: parentName is String ? parentName : '',
      sizeBytes: size is int ? size : (size is num ? size.toInt() : 0),
      modifiedMs: modified is int ? modified : (modified is num ? modified.toInt() : 0),
    );
  }
}

enum GeminiFileCategory { recent, voice, archives }

Future<GeminiFilePickerResult?> showGeminiFilePickerSheet({
  required BuildContext context,
  required MethodChannel channel,
  required bool multiple,
  List<String> acceptTypes = const [],
}) {
  return showAppSheet<GeminiFilePickerResult>(
    context,
    isScrollControlled: true,
    dismissal: SheetDismissal.button,
    builder: (_) => GeminiFilePickerSheet(
      channel: channel,
      multiple: multiple,
      acceptTypes: acceptTypes,
    ),
  );
}

class GeminiFilePickerSheet extends StatefulWidget {
  const GeminiFilePickerSheet({
    super.key,
    required this.channel,
    required this.multiple,
    this.acceptTypes = const [],
    this.reviewZipAvailableOverride,
  });

  final MethodChannel channel;
  final bool multiple;
  final List<String> acceptTypes;

  @visibleForTesting
  final bool? reviewZipAvailableOverride;

  @override
  State<GeminiFilePickerSheet> createState() => _GeminiFilePickerSheetState();
}

class _GeminiFilePickerSheetState extends State<GeminiFilePickerSheet> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  int _requestId = 0;

  GeminiFileCategory _category = GeminiFileCategory.recent;
  bool _loading = true;
  bool _hasPermission = true;
  bool _buildingZip = false;
  bool _reviewZipAvailable = false;
  String? _statusMessage;
  List<LocalFileEntry> _files = const [];
  final Set<String> _selectedUris = {};

  @override
  void initState() {
    super.initState();
    unawaited(_checkReviewZipAvailable());
    unawaited(_loadFiles());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _checkReviewZipAvailable() async {
    final override = widget.reviewZipAvailableOverride;
    if (override != null) {
      if (mounted) setState(() => _reviewZipAvailable = override);
      return;
    }
    if (kIsWeb || Platform.isIOS) return;
    var ok = false;
    try {
      ok = await File(_makeReviewZipBin).exists() && await Directory(_workspaceRoot).exists();
    } on FileSystemException {
      ok = false;
    }
    if (mounted && ok != _reviewZipAvailable) {
      setState(() => _reviewZipAvailable = ok);
    }
  }

  Future<void> _loadFiles() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    try {
      final raw = await widget.channel.invokeMapMethod<Object?, Object?>(
        'searchLocalFiles',
        {
          'query': _searchController.text.trim(),
          'category': _category.name,
          'limit': 30,
        },
      );
      if (!mounted || id != _requestId) return;
      final hasPermission = raw?['hasPermission'] is bool ? raw!['hasPermission']! as bool : true;
      final rawFiles = raw?['files'];
      final parsed = <LocalFileEntry>[];
      if (rawFiles is List) {
        for (final item in rawFiles) {
          if (item is Map<Object?, Object?>) {
            final entry = LocalFileEntry.fromMap(item);
            if (entry != null) parsed.add(entry);
          }
        }
      }
      setState(() {
        _hasPermission = hasPermission;
        _files = parsed;
        _loading = false;
      });
    } on Object {
      if (!mounted || id != _requestId) return;
      setState(() {
        _files = const [];
        _loading = false;
      });
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) unawaited(_loadFiles());
    });
    setState(() {});
  }

  void _selectCategory(GeminiFileCategory category) {
    if (_category == category && _searchController.text.isEmpty) {
      unawaited(_loadFiles());
      return;
    }
    setState(() => _category = category);
    unawaited(_loadFiles());
  }

  void _onFileTap(LocalFileEntry entry) {
    if (!widget.multiple) {
      Navigator.of(context).pop(GeminiFilesSelected([entry.uri]));
      return;
    }
    setState(() {
      if (!_selectedUris.add(entry.uri)) {
        _selectedUris.remove(entry.uri);
      }
    });
  }

  Future<void> _buildReviewZip() async {
    if (_buildingZip) return;
    final l10n = context.l10n;
    List<Directory> projects;
    try {
      projects = Directory(_workspaceRoot)
          .listSync(followLinks: false)
          .whereType<Directory>()
          .where((d) {
            final name = _baseName(d.path);
            return name.isNotEmpty && !name.startsWith('.');
          })
          .toList()
        ..sort((a, b) => _baseName(a.path).toLowerCase().compareTo(_baseName(b.path).toLowerCase()));
    } on FileSystemException {
      if (mounted) setState(() => _statusMessage = l10n.geminiFileZipFailed);
      return;
    }
    if (!mounted || projects.isEmpty) {
      if (mounted) setState(() => _statusMessage = l10n.geminiFileZipFailed);
      return;
    }
    final chosen = await showDialog<Directory>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.geminiFilePickProject),
        children: [
          for (final dir in projects)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(dir),
              child: Text(_baseName(dir.path), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      _buildingZip = true;
      _statusMessage = l10n.geminiFileZipBuilding;
    });
    try {
      final result = await Process.run(_makeReviewZipBin, [chosen.path]);
      if (!mounted) return;
      if (result.exitCode != 0) {
        setState(() {
          _buildingZip = false;
          _statusMessage = l10n.geminiFileZipFailed;
        });
        return;
      }
      final zipPath = _parseReviewZipPath(result.stdout.toString());
      if (zipPath == null) {
        setState(() {
          _buildingZip = false;
          _statusMessage = l10n.geminiFileZipFailed;
        });
        return;
      }
      String? uri;
      try {
        uri = await widget.channel.invokeMethod<String>('getUriForPath', {'path': zipPath});
      } on Object {
        uri = null;
      }
      if (!mounted) return;
      final resolved = (uri != null && uri.isNotEmpty) ? uri : Uri.file(zipPath).toString();
      Navigator.of(context).pop(GeminiFilesSelected([resolved]));
    } on Object {
      if (!mounted) return;
      setState(() {
        _buildingZip = false;
        _statusMessage = l10n.geminiFileZipFailed;
      });
    }
  }

  static String? _parseReviewZipPath(String stdoutText) {
    for (final line in stdoutText.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.startsWith('Готовый ZIP:')) {
        final path = trimmed.substring('Готовый ZIP:'.length).trim();
        if (path.isNotEmpty) return path;
      }
    }
    return null;
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  String _formatSize(BuildContext context, int bytes) {
    if (Localizations.localeOf(context).languageCode == 'ru') {
      return formatRussianFileSize(bytes);
    }
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(int modifiedMs) {
    if (modifiedMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(modifiedMs);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.day)}.${two(dt.month)}.${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  IconData _iconFor(LocalFileEntry entry) {
    final lower = entry.name.toLowerCase();
    if (lower.endsWith('.opus') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.amr') ||
        lower.endsWith('.flac')) {
      return AppIcons.companionVoice;
    }
    if (lower.endsWith('.zip') || lower.endsWith('.apk')) {
      return AppIcons.archive;
    }
    return AppIcons.document;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final scheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitleBar(
              l10n.geminiFilePickerTitle,
              onClose: () => Navigator.of(context).pop(),
              actions: [
                SheetIconButton(
                  icon: AppIcons.refresh,
                  tooltip: l10n.geminiFileRefreshList,
                  onPressed: _loading || _buildingZip ? null : () => unawaited(_loadFiles()),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kSheetGutter, 4, kSheetGutter, 8),
              child: TextField(
                key: const ValueKey('gemini-file-search'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: _onQueryChanged,
                onSubmitted: (_) {
                  _debounce?.cancel();
                  unawaited(_loadFiles());
                },
                decoration: InputDecoration(
                  hintText: l10n.geminiFileSearchHint,
                  labelText: l10n.geminiFileSearchHint,
                  prefixIcon: const Icon(AppIcons.search, size: 20),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(AppIcons.close, size: 18),
                          tooltip: l10n.geminiFileClearSearch,
                          onPressed: () {
                            _debounce?.cancel();
                            _searchController.clear();
                            unawaited(_loadFiles());
                          },
                        ),
                  isDense: true,
                  border: const OutlineInputBorder(borderRadius: AppShape.radiusMd),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: kSheetGutter),
              child: Row(
                children: [
                  _FilterChip(
                    key: const ValueKey('gemini-filter-recent'),
                    label: l10n.geminiFileFilterRecent,
                    selected: _category == GeminiFileCategory.recent,
                    onTap: () => _selectCategory(GeminiFileCategory.recent),
                  ),
                  const SizedBox(width: 8),
                  _FilterChip(
                    key: const ValueKey('gemini-filter-voice'),
                    label: l10n.geminiFileFilterVoice,
                    selected: _category == GeminiFileCategory.voice,
                    onTap: () => _selectCategory(GeminiFileCategory.voice),
                  ),
                  const SizedBox(width: 8),
                  _FilterChip(
                    key: const ValueKey('gemini-filter-archives'),
                    label: l10n.geminiFileFilterArchives,
                    selected: _category == GeminiFileCategory.archives,
                    onTap: () => _selectCategory(GeminiFileCategory.archives),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    key: const ValueKey('gemini-system-picker'),
                    avatar: const Icon(AppIcons.files, size: 18),
                    label: Text(l10n.geminiFileSystemPicker),
                    onPressed: _buildingZip ? null : () => Navigator.of(context).pop(const GeminiUseSystemPicker()),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    key: const ValueKey('gemini-external-manager'),
                    avatar: const Icon(AppIcons.folderOpen, size: 18),
                    label: Text(l10n.geminiFileExternalManager),
                    onPressed: _buildingZip
                        ? null
                        : () => Navigator.of(context).pop(const GeminiUseExternalFileManager()),
                  ),
                ],
              ),
            ),
            if (_reviewZipAvailable)
              Padding(
                padding: const EdgeInsets.fromLTRB(kSheetGutter, 8, kSheetGutter, 0),
                child: OutlinedButton.icon(
                  key: const ValueKey('gemini-make-review-zip'),
                  icon: _buildingZip
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(AppIcons.archive, size: 18),
                  label: Text(_buildingZip ? l10n.geminiFileZipBuilding : l10n.geminiFileMakeReviewZip),
                  onPressed: _buildingZip ? null : () => unawaited(_buildReviewZip()),
                ),
              ),
            if (_statusMessage case final status?)
              Padding(
                padding: const EdgeInsets.fromLTRB(kSheetGutter, 8, kSheetGutter, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(status, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? Center(
                      child: Semantics(
                        liveRegion: true,
                        label: l10n.geminiFileLoading,
                        child: const CircularProgressIndicator(),
                      ),
                    )
                  : _files.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          !_hasPermission ? l10n.geminiFilePermissionNeeded : l10n.geminiFileNoMatches,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(kSheetGutter, 0, kSheetGutter, 12),
                      itemCount: _files.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 2),
                      itemBuilder: (context, index) {
                        final entry = _files[index];
                        final sizeText = _formatSize(context, entry.sizeBytes);
                        final dateText = _formatDate(entry.modifiedMs);
                        final selected = _selectedUris.contains(entry.uri);
                        final detailParts = [
                          if (entry.parentName.isNotEmpty) entry.parentName,
                          sizeText,
                          if (dateText.isNotEmpty) dateText,
                        ];
                        final subtitle = detailParts.join(' · ');
                        final spoken = [
                          entry.name,
                          if (entry.parentName.isNotEmpty) entry.parentName,
                          sizeText,
                          if (dateText.isNotEmpty) dateText,
                        ].join(', ');
                        return Semantics(
                          button: true,
                          selected: widget.multiple ? selected : null,
                          label: spoken,
                          excludeSemantics: true,
                          onTap: () => _onFileTap(entry),
                          child: InkWell(
                            key: ValueKey('gemini-file-item-$index'),
                            borderRadius: AppShape.radiusMd,
                            onTap: () => _onFileTap(entry),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                child: Row(
                                  children: [
                                    Icon(
                                      widget.multiple
                                          ? (selected ? AppIcons.checkboxOn : AppIcons.checkboxOff)
                                          : _iconFor(entry),
                                      size: 22,
                                      color: selected ? scheme.primary : scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            entry.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (widget.multiple)
              Padding(
                padding: const EdgeInsets.fromLTRB(kSheetGutter, 4, kSheetGutter, 12),
                child: FilledButton(
                  key: const ValueKey('gemini-attach-selected'),
                  onPressed: _selectedUris.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(GeminiFilesSelected(_selectedUris.toList())),
                  child: Text(l10n.geminiFileAttachSelected(_selectedUris.length)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
