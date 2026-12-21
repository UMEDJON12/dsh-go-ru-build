// SPDX-License-Identifier: AGPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'antigravity_controller.dart';

bool isAgyOrchestrator(String? id) => id?.toLowerCase().contains('orchestrator') ?? false;

const _levels = {'low': 'Низкий', 'medium': 'Средний', 'high': 'Высокий', 'xhigh': 'Сверхвысокий'};
const _title = 'Настройки оркестратора';
const _acpNote =
    'Сохранённая пара уже применяется в agy CLI. В чатах ACP (agy acp v1.6.1) пока работает '
    'встроенный пресет Google (Neon или Carbon + быстрый исполнитель) до обновления agy.';

class _Option {
  _Option(Map row) : slug = row['slug'] as String, name = row['name'] as String;
  final String slug;
  final String name;
  String get base => slug.substring(0, slug.lastIndexOf('-'));
  String get level => slug.split('-').last;
  String get depth => _levels[level]!;
  String get description => '$name ($depth)';
}

class _Catalog {
  _Catalog(Map data)
      : unavailable = data['unavailable'] == true,
        options = {
          for (final role in ['planner', 'executor'])
            role: [for (final row in data['rows'] as List) if (row[role] == true) _Option(row as Map)],
        } {
    for (final role in options.keys) {
      current[role] = options[role]!.firstWhere((item) => item.slug == data[role]);
    }
  }

  final bool unavailable;
  final Map<String, List<_Option>> options;
  final current = <String, _Option>{};
  String get summary => 'Планировщик: ${current['planner']!.description} · Исполнитель: ${current['executor']!.description}';
}

final _catalog = AsyncNotifierProvider.autoDispose<_Controller, _Catalog>(
  _Controller.new,
  retry: (_, _) => null,
);

class _Controller extends AsyncNotifier<_Catalog> {
  @override
  Future<_Catalog> build() => _request(null);

  Future<_Catalog> _request(Map<String, _Option>? pair) async {
    if (!ref.read(antigravityVisibleProvider)) throw StateError('engine');
    final data = await ref.read(antigravityChannelProvider).invokeMapMethod<String, dynamic>('run', {
      'id': -DateTime.now().microsecondsSinceEpoch,
      'action': pair == null ? 'orchestratorGet' : 'orchestratorPost',
      if (pair != null) for (final item in pair.entries) item.key: item.value.slug,
    });
    if (data == null || data['error'] != null) throw StateError(data?['error'] as String? ?? 'failed');
    return _Catalog(data);
  }

  Future<_Catalog> save(Map<String, _Option> pair) async {
    final saved = await _request(pair);
    if (ref.mounted) state = AsyncData(saved);
    return saved;
  }
}

String _message(Object error) => switch (error is StateError ? error.message : '') {
  'settings' => 'Не удалось прочитать или сохранить settings.json. Проверьте файл.',
  'auth' => 'Войдите в Antigravity и повторите попытку.',
  'busy' => 'Antigravity занят. Повторите попытку через несколько секунд.',
  'engine' => 'Запустите локальный движок и повторите попытку.',
  'input' => 'Выбранная модель больше недоступна. Обновите список.',
  _ => 'Не удалось получить настройки оркестратора. Проверьте подключение.',
};

void openAgyOrchestrator(BuildContext context) {
  Navigator.of(context).push<void>(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Оркестратор')),
      body: const SafeArea(child: SingleChildScrollView(child: AgyOrchestrator())),
    ),
  ));
}

class AgyOrchestrator extends ConsumerWidget {
  const AgyOrchestrator({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(antigravityVisibleProvider)) return const SizedBox.shrink();
    final catalog = ref.watch(_catalog);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Text(_title, style: Theme.of(context).textTheme.titleMedium)),
          const SizedBox(height: 8),
          catalog.when(
            skipLoadingOnRefresh: false,
            loading: () => const Text('Получаем модели Antigravity…'),
            error: (error, _) => Column(children: [
              Text(_message(error)),
              TextButton(onPressed: () => ref.invalidate(_catalog), child: const Text('Повторить')),
            ]),
            data: (data) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (data.unavailable)
                const Text('Сохранённая модель недоступна. Выберите новую пару и сохраните её.'),
              if (compact) ...[
                if (!data.unavailable) Text(data.summary),
                const SizedBox(height: 6),
                Semantics(
                  container: true,
                  child: Text(_acpNote, style: Theme.of(context).textTheme.bodySmall),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => openAgyOrchestrator(context),
                  child: const Text('Настроить Планировщика и Исполнителя', textAlign: TextAlign.center),
                ),
              ] else ...[
                Semantics(
                  container: true,
                  child: Text(_acpNote, style: Theme.of(context).textTheme.bodySmall),
                ),
                const SizedBox(height: 8),
                _Editor(key: ObjectKey(data), data: data),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.data});
  final _Catalog data;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final pair = Map.of(widget.data.current);
  bool saving = false;
  String? failure;

  Future<void> _save() async {
    setState(() {
      saving = true;
      failure = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await ref.read(_catalog.notifier).save(pair);
      if (mounted) messenger.showSnackBar(SnackBar(content: Text('Оркестратор сохранён: ${saved.summary}')));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        failure = _message(error);
        saving = false;
      });
    }
  }

  Widget _selector(String title, String value, String label, Map<String, String> items,
      String selected, ValueChanged<String> change) {
    Future<void> choose() async {
      final result = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(title),
          children: [
            for (final item in items.entries)
              Semantics(
                container: true,
                excludeSemantics: true,
                label: '$title: ${item.value}',
                button: true,
                selected: item.key == selected,
                onTap: () => Navigator.pop(dialog, item.key),
                child: ListTile(
                  title: Text(item.value),
                  trailing: item.key == selected ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(dialog, item.key),
                ),
              ),
          ],
        ),
      );
      if (result != null && mounted) setState(() => change(result));
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: !saving,
      label: label,
      onTap: saving ? null : choose,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(value),
        trailing: const Icon(Icons.expand_more),
        onTap: saving ? null : choose,
      ),
    );
  }

  List<Widget> _controls(String role, String title, String depthTitle) {
    final model = pair[role]!;
    final options = widget.data.options[role]!;
    final levels = {for (final item in options) if (item.base == model.base) item.level: item};
    return [
      _selector('$title — модель', model.name, '$title: ${model.name}, уровень размышления: ${model.depth}',
          {for (final item in options) item.base: item.name}, model.base, (base) {
        final variants = {for (final item in options) if (item.base == base) item.level: item};
        pair[role] = variants[model.level] ?? variants['medium'] ?? variants.values.first;
      }),
      _selector(depthTitle, model.depth, '$depthTitle: ${model.depth}, ${model.name}',
          {for (final level in _levels.keys) if (levels.containsKey(level)) level: _levels[level]!},
          model.level, (level) => pair[role] = levels[level]!),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final neon = widget.data.options['planner']!.where((o) => o.slug == 'gemini-4-neon-medium').firstOrNull;
    final helium = widget.data.options['executor']!.where((o) => o.slug == 'gemini-helium-high').firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ..._controls('planner', 'Главный (Планировщик)', 'Глубина размышления Планировщика'),
      const Divider(),
      ..._controls('executor', 'Исполнитель (Рабочий)', 'Глубина размышления Исполнителя'),
      if (failure != null) ...[
        Semantics(liveRegion: true, child: Text(failure!)),
        TextButton(onPressed: () => ref.invalidate(_catalog), child: const Text('Обновить список')),
      ],
      FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Сохраняем…' : 'Сохранить')),
      if (neon != null && helium != null)
        TextButton(
          onPressed: saving ? null : () {
            pair['planner'] = neon;
            pair['executor'] = helium;
            _save();
          },
          child: const Text('Сбросить по умолчанию'),
        ),
    ]);
  }
}
