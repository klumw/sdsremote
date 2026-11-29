import 'dart:convert';
import 'dart:io';

import '../../app/app_paths.dart';
import '../../core/logger.dart';
import 'similarity.dart';
import 'suggestion_memory.dart';

/// Persists one suggestion memory as a JSON document.
///
/// The default file is `preferences/waveform_suggestion_memory.json`. Tests
/// inject a temp [File]. Reads are tolerant: a missing, corrupt or newer
/// document yields an empty memory and a warning instead of an exception.
class SuggestionStore {
  SuggestionStore({
    File? file,
    Similarity? similarity,
    this.threshold = defaultDuplicateThreshold,
  }) : _file = file ?? AppPaths.suggestionMemoryFile,
       _similarity = similarity;

  /// Current persisted schema version.
  static const int schemaVersion = 1;

  final File _file;
  final Similarity? _similarity;
  final double threshold;

  /// The file used by this store.
  File get file => _file;

  /// Loads the memory, or an empty memory when the file is missing/corrupt.
  Future<SuggestionMemory> load() async {
    if (!await _file.exists()) return _empty();
    try {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object.');
      }
      final version = decoded['schemaVersion'];
      if (version is int && version > schemaVersion) {
        throw FormatException(
          'Unsupported suggestion-memory schema version $version.',
        );
      }
      return SuggestionMemory.fromJson(
        decoded,
        similarity: _similarity,
        threshold: threshold,
      );
    } on Object catch (error) {
      await AppLogger(
        agentName: 'SuggestionStore',
        toolName: 'load',
      ).warning('Suggestion memory could not be read: $error');
      return _empty();
    }
  }

  /// Writes [memory] atomically via a temporary file and rename.
  Future<void> save(SuggestionMemory memory) async {
    await _file.parent.create(recursive: true);
    final data = <String, dynamic>{
      'schemaVersion': schemaVersion,
      ...memory.toJson(),
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(jsonEncode(data), flush: true);
    try {
      await temporary.rename(_file.path);
    } on FileSystemException {
      // Windows can refuse to replace an existing file; retry after delete.
      if (await _file.exists()) await _file.delete();
      await temporary.rename(_file.path);
    }
  }

  /// Deletes the persisted memory; a missing file is ignored.
  Future<void> delete() async {
    try {
      if (await _file.exists()) await _file.delete();
    } on Object catch (error) {
      await AppLogger(
        agentName: 'SuggestionStore',
        toolName: 'delete',
      ).warning('Suggestion memory could not be deleted: $error');
    }
  }

  SuggestionMemory _empty() =>
      SuggestionMemory(similarity: _similarity, threshold: threshold);
}
