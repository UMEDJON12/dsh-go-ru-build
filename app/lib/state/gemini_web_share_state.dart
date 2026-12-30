import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A file shared from another Android app into built-in Gemini Web and held
/// until the user taps the attach button inside `gemini.google.com`.
class PendingGeminiWebFile {
  const PendingGeminiWebFile({
    required this.name,
    required this.path,
    required this.uri,
  });

  final String name;
  final String path;
  final String uri;
}

class PendingGeminiWebFilesNotifier extends Notifier<List<PendingGeminiWebFile>> {
  @override
  List<PendingGeminiWebFile> build() => const [];

  void setFiles(List<PendingGeminiWebFile> files) {
    state = List.unmodifiable(files);
  }

  /// Returns all queued files and clears the queue at once.
  List<PendingGeminiWebFile> takeAll() {
    final current = state;
    if (current.isNotEmpty) state = const [];
    return current;
  }

  void clear() => state = const [];
}

final pendingGeminiWebFilesProvider =
    NotifierProvider<PendingGeminiWebFilesNotifier, List<PendingGeminiWebFile>>(
      PendingGeminiWebFilesNotifier.new,
    );
