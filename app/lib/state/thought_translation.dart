// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'thought_segments.dart';

/// A separate native client for each requested source and a memory-only cache.
final thoughtTranslationProvider = Provider<ThoughtTranslator>((ref) {
  final translator = ThoughtTranslator();
  ref.onDispose(translator.dispose);
  unawaited(translator.restore());
  return translator;
});

enum ModelStatus { unchecked, checking, absent, downloading, ready, removing, failed }

class ThoughtTranslator extends ChangeNotifier with WidgetsBindingObserver {
  static const bridge = MethodChannel('com.umedjon.dshgo.ru/thought_translation');
  static const preference = 'offline_thought_en_ru_v1';
  bool enabled = false;
  bool saved = true;
  ModelStatus status = ModelStatus.unchecked;
  ModelStatus chineseStatus = ModelStatus.unchecked;
  int _chineseOperation = 0;
  int get revision => _epoch;
  bool get chineseBusy => switch (chineseStatus) {
    ModelStatus.checking || ModelStatus.downloading || ModelStatus.removing => true,
    _ => false,
  };
  bool get chineseReady => ready && chineseStatus == ModelStatus.ready;
  bool _disposed = false;
  int _preferenceVersion = 0;
  int _epoch = 0;
  int _operation = 0;
  final _cache = <String, String>{};
  // Future.timeout leaves its Timer live after a rapid route change if the
  // Android engine detaches mid-call. Cancel those deadlines and complete
  // callers on disposal; late JNI callbacks must not touch a new chat.
  final _timeouts = <Timer, void Function()>{};
  Future<T?> _invoke<T>(String method, {Object? arguments, int seconds = 15}) {
    if (_disposed) return Future<T?>.value();
    final result = Completer<T?>();
    late final Timer timer;
    void cancel() {
      if (result.isCompleted) return;
      timer.cancel();
      _timeouts.remove(timer);
      result.complete(null);
    }

    timer = Timer(Duration(seconds: seconds), cancel);
    _timeouts[timer] = cancel;
    unawaited(
      bridge
          .invokeMethod<T>(method, arguments)
          .then<void>(
            (value) {
              if (result.isCompleted) return;
              timer.cancel();
              _timeouts.remove(timer);
              result.complete(value);
            },
            onError: (Object error, StackTrace trace) {
              if (result.isCompleted) return;
              timer.cancel();
              _timeouts.remove(timer);
              result.completeError(error, trace);
            },
          ),
    );
    return result.future;
  }

  final _pending = <String, Future<String>>{};
  final _completed = <String, String>{};

  String _key(String text) => sha256.convert(utf8.encode('mlkit17.0.3:en+zh:ru:v2\u0000$text')).toString();

  // A synchronous hot path avoids even one frame of English when a row is
  // recycled. Cap both count and size, with no persistence or raw text keys.
  String? cached(String input) => ready && input.length <= 8192 ? _completed[_key(input)] : null;
  bool get ready => !_disposed && enabled && status == ModelStatus.ready;
  bool get busy => switch (status) {
    ModelStatus.checking || ModelStatus.downloading || ModelStatus.removing => true,
    _ => false,
  };

  Future<void> restore() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || _preferenceVersion != 0) return;
      enabled = prefs.getBool(preference) ?? false;
      if (enabled) {
        notifyListeners();
        if (status == ModelStatus.unchecked) await refresh();
      }
    } catch (_) {
      // A broken preference must not turn translation on or stop chat.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _pending.isEmpty) unawaited(_release());
    if (state == AppLifecycleState.resumed &&
        !busy &&
        (status == ModelStatus.failed || (enabled && status == ModelStatus.absent))) {
      unawaited(refresh());
    }
  }

  Future<void> setEnabled(bool value) async {
    final version = ++_preferenceVersion;
    enabled = value;
    saved = true;
    if (!value) {
      _clear();
      unawaited(_release());
    }
    notifyListeners();
    if (enabled && !busy && status != ModelStatus.ready) unawaited(refresh());
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || version != _preferenceVersion) return;
      if (await prefs.setBool(preference, value)) return;
    } catch (_) {
      // This session's switch still works.
    }
    if (!_disposed && version == _preferenceVersion) {
      saved = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    await _model('status', ModelStatus.checking);
    if (_disposed || chineseBusy) return;
    if (status == ModelStatus.failed) {
      if (chineseStatus == ModelStatus.unchecked) {
        chineseStatus = ModelStatus.failed;
        notifyListeners();
      }
      return;
    }
    await refreshChinese();
  }

  Future<void> refreshChinese() => _chinese('statusZh', ModelStatus.checking);
  Future<void> downloadChinese() async {
    if (status == ModelStatus.ready) await _chinese('downloadZh', ModelStatus.downloading);
  }

  Future<void> removeChinese() => _chinese('deleteZh', ModelStatus.removing);

  Future<void> _chinese(String method, ModelStatus progress) async {
    if (_disposed || chineseBusy || busy) return;
    final op = ++_chineseOperation;
    final wasInstalled = chineseStatus == ModelStatus.ready;
    chineseStatus = progress;
    if (method == 'deleteZh') _clear();
    notifyListeners();
    try {
      final installed = await _invoke<bool>(method, seconds: method == 'downloadZh' ? 300 : 15);
      if (_disposed || _chineseOperation != op) return;
      if (installed == null || (method == 'downloadZh' && !installed) || (method == 'deleteZh' && installed)) {
        chineseStatus = ModelStatus.failed;
      } else {
        chineseStatus = installed ? ModelStatus.ready : ModelStatus.absent;
      }
    } on MissingPluginException {
      if (_disposed || _chineseOperation != op) return;
      chineseStatus = ModelStatus.absent;
    } catch (_) {
      if (_disposed || _chineseOperation != op) return;
      chineseStatus = ModelStatus.failed;
    }
    // Flush a mixed-language row when this package becomes available.
    // Retain the English per-sentence results; no duplicate EN inference.
    if (wasInstalled || chineseStatus == ModelStatus.ready) _clear(keepPhrases: true);
    notifyListeners();
  }

  Future<void> download() => _model('download', ModelStatus.downloading);
  Future<void> remove() => _model('delete', ModelStatus.removing);

  Future<void> _model(String method, ModelStatus progress) async {
    if (_disposed || busy) return;
    final operation = ++_operation;
    status = progress;
    _clear();
    notifyListeners();
    try {
      final installed = await _invoke<bool>(method, seconds: method == 'download' ? 300 : 15);
      if (_disposed || operation != _operation) return;
      if (installed == null || method == 'download' && !installed || method == 'delete' && installed) {
        status = ModelStatus.failed;
      } else {
        status = installed ? ModelStatus.ready : ModelStatus.absent;
      }
    } catch (_) {
      if (_disposed || operation != _operation) return;
      status = ModelStatus.failed;
    }
    notifyListeners();
  }

  Future<void> _release() async {
    try {
      await bridge.invokeMethod<void>('release');
    } catch (_) {
      // A detached or absent engine needs no cleanup.
    }
  }

  void _clear({bool keepPhrases = false}) {
    _epoch++;
    _pending.clear();
    if (!keepPhrases) _cache.clear();
    _completed.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final cancel in _timeouts.values.toList()) {
      cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
    if (enabled) unawaited(_release());
    _clear();
    super.dispose();
  }

  Future<String> _phrase(String text, int epoch, bool chinese) {
    if (chinese && !chineseReady) return Future.value(text);
    final id = _key('${chinese ? "zh" : "en"}:$text');
    final stored = _cache.remove(id);
    if (stored != null) {
      _cache[id] = stored;
      return Future.value(stored);
    }
    return _pending.putIfAbsent(id, () async {
      try {
        final translated = await _invoke<String>(chinese ? 'translateZh' : 'translate', arguments: text);
        if (translated == null) throw TimeoutException('Model');
        if (!ready || _epoch != epoch) return text;
        final result = translated.trim();
        // A sentence cannot manufacture markdown structural characters,
        // a link, another paragraph or a command for the original renderer.
        final output = safeThoughtResult(result) ? result : text;
        if (_cache.length >= 768) _cache.remove(_cache.keys.first);
        _cache[id] = output;
        return output;
      } catch (_) {
        if (ready && epoch == _epoch) {
          if (chinese) {
            chineseStatus = ModelStatus.failed;
          } else {
            status = ModelStatus.failed;
          }
          _clear(keepPhrases: chinese);
          notifyListeners();
        }
        return text;
      } finally {
        if (epoch == _epoch) _pending.remove(id);
      }
    });
  }

  /// Only the already user-visible thought text enters this function.
  /// Code, separators and whitespace are copied directly, not placeholders.
  Future<String> translate(String input, {bool Function()? cancelled}) async {
    if (input.isEmpty) return input;
    final source = localizeThoughtNotice(input);
    if (!ready) return source;
    final epoch = _epoch;
    final result = StringBuffer();
    var start = 0;
    for (final (a, b, zh) in thoughtSegments(source)) {
      if (!ready || _epoch != epoch || cancelled?.call() == true) return input;
      result.write(source.substring(start, a));
      result.write(await _phrase(source.substring(a, b), epoch, zh));
      start = b;
    }
    if (!ready || _epoch != epoch || cancelled?.call() == true) return input;
    final output = (result..write(source.substring(start))).toString();
    if (input.length <= 8192 && output.length <= 12288) {
      if (_completed.length >= 96) _completed.remove(_completed.keys.first);
      _completed[_key(input)] = output;
    }
    return output;
  }
}
