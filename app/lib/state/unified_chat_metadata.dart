import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart' show SessionSummary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hosts_state.dart';
import 'read_list_cache.dart';
import 'read_list_identity.dart';
import 'sessions_state.dart';
import 'workspaces_state.dart';

/// DSH uses null; external agents use the engine ID, not the model or label.
class UnifiedChatKey {
  const UnifiedChatKey(this.host, this.agentEngine, this.sessionId);

  final HostRef host;
  final String? agentEngine;
  final String sessionId;

  @override
  bool operator ==(Object other) =>
      other is UnifiedChatKey && host == other.host && agentEngine == other.agentEngine && sessionId == other.sessionId;

  @override
  int get hashCode => Object.hash(host, agentEngine, sessionId);

  Map<String, Object?> toJson() => {
    'hostKind': host.kind.name,
    'hostId': host.id,
    'engine': agentEngine,
    'sessionId': sessionId,
  };

  static UnifiedChatKey fromJson(Map<Object?, Object?> raw) {
    final id = raw['hostId'];
    final engine = raw['engine'];
    final session = raw['sessionId'];
    if (id is! String ||
        id.isEmpty ||
        (engine != null && (engine is! String || engine.isEmpty)) ||
        session is! String ||
        session.isEmpty) {
      throw const UnifiedChatMetadataFailure();
    }
    final host = switch (raw['hostKind']) {
      'local' when id == HostRef.local.id => HostRef.local,
      'ssh' => HostRef.ssh(id),
      'relay' => HostRef.relay(id),
      'computer' => HostRef.computer(id),
      _ => throw const UnifiedChatMetadataFailure(),
    };
    return UnifiedChatKey(host, engine as String?, session);
  }
}

class UnifiedChatMetadata {
  const UnifiedChatMetadata({
    this.customTitle,
    this.isPinnedOverride,
    this.pinnedAt,
    String? legacyTitle,
    bool legacyPin = false,
  }) : _legacyTitle = legacyTitle,
       _legacyPin = legacyPin;

  final String? customTitle;
  final String? _legacyTitle;
  final bool _legacyPin;

  /// Null means no locally recorded pin; false is an explicit removal, not
  /// absence. Otherwise a later legacy baseline would pin the row again.
  final bool? isPinnedOverride;
  bool get isPinned => isPinnedOverride == true;
  final DateTime? pinnedAt;

  /// DSH did not expose which host titles were user-set. Save them as a
  /// fallback, but don't freeze automatic titles on a live, unchanged chat.
  String? titleFor(String? original) {
    final title = original?.trim();
    return customTitle ?? (title == null || title.isEmpty ? _legacyTitle : title);
  }

  Map<String, Object?> _encode() => {
    if (customTitle != null) 'customTitle': customTitle,
    if (_legacyTitle != null) 'legacyTitle': _legacyTitle,
    if (isPinnedOverride != null) 'isPinned': isPinnedOverride,
    if (pinnedAt != null) 'pinnedAt': pinnedAt!.millisecondsSinceEpoch,
    if (_legacyPin) 'legacyPin': true,
  };

  static UnifiedChatMetadata _decode(Map<Object?, Object?> raw) {
    final title = raw['customTitle'];
    final legacyTitle = raw['legacyTitle'];
    final pin = raw['isPinned'];
    final millis = raw['pinnedAt'];
    if ((title != null && title is! String) ||
        (legacyTitle != null && legacyTitle is! String) ||
        (pin != null && pin is! bool) ||
        (pin == true ? millis is! int : millis != null)) {
      throw const UnifiedChatMetadataFailure();
    }
    return UnifiedChatMetadata(
      customTitle: title as String?,
      legacyTitle: legacyTitle as String?,
      isPinnedOverride: pin as bool?,
      pinnedAt: millis is int ? DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true) : null,
      legacyPin: raw['legacyPin'] == true,
    );
  }
}

/// Keep exceptions suitable for UI/provider diagnostics; never include
/// preference payloads, chat names, host IDs or platform exception details.
class UnifiedChatMetadataFailure implements Exception {
  const UnifiedChatMetadataFailure();

  @override
  String toString() => 'unified-chat-metadata/storage';
}

typedef _Rows = Map<UnifiedChatKey, UnifiedChatMetadata>;

// SharedPreferencesAsync is uncached and backed by DataStore on Android.
// Serialize read/merge/commit, including across re-created providers, so
// concurrent actions on one row (or on different engines) cannot lose data.
class UnifiedChatMetadataWriteQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final next = _tail.then((_) => operation());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
}

final _deviceWriteQueue = UnifiedChatMetadataWriteQueue();

/// The real device uses one queue, also across recreated drawer providers.
/// Independent in-memory stores can have separate queues.
final unifiedChatMetadataWriteQueueProvider = Provider<UnifiedChatMetadataWriteQueue>((_) => _deviceWriteQueue);

final unifiedChatMetadataClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final unifiedChatMetadataProvider = AsyncNotifierProvider<UnifiedChatMetadataController, _Rows>(
  UnifiedChatMetadataController.new,
  retry: (_, _) => null,
);

final unifiedChatMetadataRowProvider = Provider.autoDispose.family<UnifiedChatMetadata?, UnifiedChatKey>(
  (ref, key) => ref.watch(unifiedChatMetadataProvider.select((value) => value.value?[key])),
);

class UnifiedChatMetadataController extends AsyncNotifier<_Rows> {
  static const preferenceKey = 'unified_chat_metadata.v1';

  @override
  Future<_Rows> build() => ref.watch(unifiedChatMetadataWriteQueueProvider).run(_read);

  Future<_Rows> _read() async {
    try {
      final stored = await SharedPreferencesAsync().getString(preferenceKey);
      if (stored == null) return const {};
      final rows = jsonDecode(stored);
      if (rows is! List) throw const UnifiedChatMetadataFailure();
      return Map.unmodifiable({
        for (final raw in rows) UnifiedChatKey.fromJson(raw as Map<Object?, Object?>): UnifiedChatMetadata._decode(raw),
      });
    } catch (_) {
      // Do not overwrite damaged or unsupported metadata with a blank file.
      throw const UnifiedChatMetadataFailure();
    }
  }

  Future<void> _update(bool Function(_Rows) mutate) => ref.read(unifiedChatMetadataWriteQueueProvider).run(() async {
    final next = {...await _read()};
    if (!mutate(next)) return;
    try {
      final prefs = SharedPreferencesAsync();
      final encoded = jsonEncode([
        for (final entry in next.entries) {...entry.key.toJson(), ...entry.value._encode()},
      ]);
      await prefs.setString(preferenceKey, encoded);
      // The cross-platform wrapper discards a native false result.
      if (await prefs.getString(preferenceKey) != encoded) throw const UnifiedChatMetadataFailure();
    } catch (_) {
      throw const UnifiedChatMetadataFailure();
    }
    if (ref.mounted) state = AsyncData(Map.unmodifiable(next));
  });

  static String? _nonEmpty(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<void> rename(UnifiedChatKey key, String? title) => _update((rows) {
    final before = rows[key] ?? const UnifiedChatMetadata();
    final next = _nonEmpty(title);
    if (before.customTitle == next) return false;
    rows[key] = UnifiedChatMetadata(
      customTitle: next,
      legacyTitle: before._legacyTitle,
      isPinnedOverride: before.isPinnedOverride,
      pinnedAt: before.pinnedAt,
      legacyPin: before._legacyPin,
    );
    return true;
  });

  Future<void> setPinned(UnifiedChatKey key, bool pinned) => setPinnedBatch([key], pinned);

  Future<void> setPinnedBatch(Iterable<UnifiedChatKey> keys, bool pinned) {
    final now = ref.read(unifiedChatMetadataClockProvider)().toUtc();
    final selection = keys.toList();
    return _update((rows) {
      var changed = false;
      final clocks = <HostRef, DateTime>{};
      for (final key in selection) {
        final before = rows[key] ?? const UnifiedChatMetadata();
        if (before.isPinnedOverride == pinned && !(pinned && before._legacyPin)) continue;
        DateTime? at;
        if (pinned) {
          final latest = clocks.putIfAbsent(key.host, () => _nextPinTime(rows, key.host, now));
          at = latest;
          clocks[key.host] = latest.add(const Duration(milliseconds: 1));
        }
        rows[key] = UnifiedChatMetadata(
          customTitle: before.customTitle,
          legacyTitle: before._legacyTitle,
          isPinnedOverride: pinned,
          pinnedAt: at,
        );
        changed = true;
      }
      return changed;
    });
  }

  DateTime _nextPinTime(_Rows rows, HostRef host, DateTime now) {
    var millis = now.millisecondsSinceEpoch;
    for (final entry in rows.entries) {
      final pin = entry.value.pinnedAt;
      if (entry.key.host == host && pin != null && pin.millisecondsSinceEpoch >= millis) {
        millis = pin.millisecondsSinceEpoch + 1;
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  Future<void> copyForHandoff(
    UnifiedChatKey source,
    UnifiedChatKey target, {
    required String fallbackTitle,
    required bool includePin,
    bool fallbackPinned = false,
  }) {
    if (source.host != target.host || source == target) return Future.value();
    final now = ref.read(unifiedChatMetadataClockProvider)().toUtc();
    return _update((rows) {
      final input = rows[source];
      final old = rows[target] ?? const UnifiedChatMetadata();
      final title = old.customTitle ?? input?.titleFor(fallbackTitle) ?? _nonEmpty(fallbackTitle);
      final pin = old.isPinnedOverride ?? (includePin && (input?.isPinnedOverride ?? fallbackPinned) ? true : null);
      if (title == old.customTitle && pin == old.isPinnedOverride) return false;
      rows[target] = UnifiedChatMetadata(
        customTitle: title,
        legacyTitle: old._legacyTitle,
        isPinnedOverride: pin,
        pinnedAt: old.pinnedAt ?? (pin == true ? _nextPinTime(rows, target.host, now) : null),
        legacyPin: old._legacyPin,
      );
      return true;
    });
  }

  /// Populated from `session/list`/`session/projections` and `workspace/follow`
  /// in ru.1/ru.2. A workspace baseline orders pins but has no timestamp;
  /// synthetic epoch timestamps keep that order below any genuine new pins.
  /// Do not touch the host registry or replace one field based on the other.
  Future<void> importDsh(HostRef host, {required Map<String, String> titles, required List<String> pinnedSessionIds}) {
    final pins = {for (final (index, id) in pinnedSessionIds.toSet().toList().indexed) id: index};
    final names = Map.of(titles);
    if (pins.isEmpty && names.isEmpty) return Future.value();
    final current = state.value;
    if (current != null &&
        pins.keys.every((id) => current[UnifiedChatKey(host, null, id)]?.isPinnedOverride != null) &&
        names.entries.every(
          (entry) =>
              _nonEmpty(entry.value) == null || current[UnifiedChatKey(host, null, entry.key)]?._legacyTitle != null,
        )) {
      return Future.value();
    }
    return _update((rows) {
      var changed = false;
      for (final id in {...pins.keys, ...names.keys}) {
        if (id.isEmpty) continue;
        final index = pins[id];
        final key = UnifiedChatKey(host, null, id);
        final before = rows[key] ?? const UnifiedChatMetadata();
        final legacyTitle = before._legacyTitle ?? _nonEmpty(names[id]);
        final addPin = index != null && before.isPinnedOverride == null;
        if (legacyTitle == before._legacyTitle && !addPin) continue;
        rows[key] = UnifiedChatMetadata(
          customTitle: before.customTitle,
          legacyTitle: legacyTitle,
          isPinnedOverride: addPin ? true : before.isPinnedOverride,
          pinnedAt: addPin ? DateTime.fromMillisecondsSinceEpoch(pins.length - index, isUtc: true) : before.pinnedAt,
          legacyPin: addPin || before._legacyPin,
        );
        changed = true;
      }
      return changed;
    });
  }
}

/// Start this from the drawer, not app startup: only migrate a ready
/// workspace stream/current live connection, never the previous Host's
/// carried AsyncLoading or an offline display-cache projection.
final unifiedChatLegacyDshMigrationProvider = FutureProvider.autoDispose<void>((ref) async {
  final host = ref.watch(activeHostProvider);
  final connection = ref.watch(readListLiveConnectionProvider);
  if (connection == null) return;
  final sessions = ref.watch(sessionsProvider).asData?.value;
  final workspaces = ref.watch(workspacesProvider);
  final cache = ref.read(readListCacheProvider);
  bool belongsToHost(Object? value) {
    final origin = cache.origin(value);
    return origin?.confirmed == true && identical(origin?.client, connection.client);
  }

  final ownRows = sessions != null && belongsToHost(sessions)
      ? [...sessions, ...ref.read(sessionsProvider.notifier).archivedSessions]
      : const <SessionSummary>[];
  await ref
      .read(unifiedChatMetadataProvider.notifier)
      .importDsh(
        host,
        titles: {
          for (final row in ownRows)
            if (row.title case final String title when title.trim().isNotEmpty) row.sessionId: title,
        },
        pinnedSessionIds: workspaces.ready && belongsToHost(workspaces) ? workspaces.pinnedSessionIds : const [],
      );
}, retry: (_, _) => null);
