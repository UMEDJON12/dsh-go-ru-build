import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hosts_state.dart';

/// A list preference, independent of the engine used by the open chat.
class UnifiedDrawerFilter extends AsyncNotifier<bool> {
  static String _key(HostRef host) => 'unified_drawer_all.${host.kind.name}.${host.id}';

  final _confirmed = <HostRef, bool>{};
  final _pending = <HostRef, (Object, bool)>{};
  final _writes = <HostRef, Future<void>>{};

  @override
  Future<bool> build() async {
    final host = ref.watch(activeHostProvider);
    final prefs = await SharedPreferences.getInstance();
    final saved = _confirmed.putIfAbsent(host, () => prefs.getBool(_key(host)) ?? false);
    return _pending[host]?.$2 ?? saved;
  }

  Future<void> select(bool all) {
    final host = ref.read(activeHostProvider);
    final token = Object();
    _pending[host] = (token, all);
    state = AsyncData(all);
    final previous = _writes[host] ?? Future<void>.value();
    final operation = previous
        .catchError((_) {})
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          _confirmed.putIfAbsent(host, () => prefs.getBool(_key(host)) ?? false);
          if (!await prefs.setBool(_key(host), all)) throw StateError('Could not save chat drawer filter');
          _confirmed[host] = all;
        })
        .whenComplete(() {
          if (!identical(_pending[host]?.$1, token)) return;
          _writes.remove(host);
          _pending.remove(host);
          if (ref.mounted && ref.read(activeHostProvider) == host) {
            state = AsyncData(_confirmed[host] ?? false);
          }
        });
    return _writes[host] = operation;
  }
}

final unifiedDrawerFilterProvider = AsyncNotifierProvider<UnifiedDrawerFilter, bool>(UnifiedDrawerFilter.new);

// Browsing categories must not select or wake an agent's current chat. The
// existing host-scoped All preference remains backward-compatible.
typedef DrawerEngineCategory = ({String? backend});

class DrawerEngineCategoryController extends Notifier<Map<HostRef, DrawerEngineCategory>> {
  @override
  Map<HostRef, DrawerEngineCategory> build() => const {};

  void select(String? backend) {
    final host = ref.read(activeHostProvider);
    state = {...state, host: (backend: backend)};
  }

  void clear() {
    final host = ref.read(activeHostProvider);
    if (state.containsKey(host)) state = {...state}..remove(host);
  }
}

final drawerEngineCategoryProvider =
    NotifierProvider<DrawerEngineCategoryController, Map<HostRef, DrawerEngineCategory>>(
      DrawerEngineCategoryController.new,
    );

/// Native DSH's existing folders, sorting and status filters are a separate
/// organizer, not a restriction of the shared recents list.
class DrawerNativeOrganizerController extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(activeHostProvider);
    return false;
  }

  void show(bool visible) => state = visible;
}

final drawerNativeOrganizerProvider = NotifierProvider<DrawerNativeOrganizerController, bool>(
  DrawerNativeOrganizerController.new,
);
