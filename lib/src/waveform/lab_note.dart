/// Lab notes are free-form Markdown texts attached to the current waveform
/// measurement. They are stored as `.md` files under `waveform/notes/` and are
/// included in the PDF measurement report.
library;

import 'dart:io';

import '../app/app_paths.dart';

/// One saved lab-note file.
class LabNoteFile {
  const LabNoteFile({
    required this.path,
    required this.name,
    required this.modified,
  });

  /// Absolute path of the `.md` file.
  final String path;

  /// File name including the `.md` extension.
  final String name;

  /// Last modification time, used for sorting the picker.
  final DateTime modified;

  /// Name without the `.md` extension, suitable for the editor field.
  String get displayName => name.toLowerCase().endsWith('.md')
      ? name.substring(0, name.length - 3)
      : name;
}

/// Lists, reads and writes lab notes.
///
/// [directory] can be supplied by tests to use a temporary folder; production
/// code uses `AppPaths.waveformNotesDirectory`.
class LabNoteStore {
  LabNoteStore({Directory? directory}) : _directory = directory;

  final Directory? _directory;

  Directory get directory => _directory ?? AppPaths.waveformNotesDirectory;

  /// Default base name when the user leaves the name field empty.
  static const String defaultBaseName = 'lab_note';

  /// Turns a user-supplied name into a safe file base name.
  static String baseName(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return defaultBaseName;
    final withoutExtension = trimmed.toLowerCase().endsWith('.md')
        ? trimmed.substring(0, trimmed.length - 3)
        : trimmed;
    final safe = withoutExtension
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (safe.isEmpty) return defaultBaseName;
    return safe.length > 60 ? safe.substring(0, 60) : safe;
  }

  /// Saved notes, newest first.
  ///
  /// The directory holds only small Markdown files, so the listing and the
  /// file reads use synchronous I/O. This keeps the dialog state updates
  /// deterministic and avoids blocking on the event loop for a few kilobytes.
  Future<List<LabNoteFile>> list() async {
    final dir = directory;
    if (!dir.existsSync()) return const <LabNoteFile>[];

    final files = <LabNoteFile>[];
    for (final entity in dir.listSync()) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.md')) {
        continue;
      }
      final DateTime modified;
      try {
        modified = entity.statSync().modified;
      } on FileSystemException {
        // The file vanished between listing and stat; keep the row but sort
        // it last.
        continue;
      }
      files.add(
        LabNoteFile(
          path: entity.path,
          name: entity.uri.pathSegments.last,
          modified: modified,
        ),
      );
    }
    files.sort((a, b) {
      final byDate = b.modified.compareTo(a.modified);
      return byDate != 0
          ? byDate
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return files;
  }

  /// Writes [text] under [name].
  ///
  /// An existing file with the same base name is replaced, so saving a loaded
  /// note updates it instead of creating numbered copies.
  Future<File> save({required String name, required String text}) async {
    final dir = directory;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final base = baseName(name);
    final target = File('${dir.path}${Platform.pathSeparator}$base.md');
    final file = target.existsSync() ? target : _uniqueFile(dir, base);
    file.writeAsStringSync(text, flush: true);
    return file;
  }

  static File _uniqueFile(Directory dir, String base) {
    final separator = Platform.pathSeparator;
    var candidate = File('${dir.path}$separator$base.md');
    var number = 1;
    while (candidate.existsSync()) {
      candidate = File('${dir.path}$separator$base($number).md');
      number++;
    }
    return candidate;
  }

  /// Reads the Markdown text of [note].
  Future<String> read(LabNoteFile note) async =>
      File(note.path).readAsStringSync();

  /// Deletes [note] from disk. A file that is already gone is ignored.
  Future<void> delete(LabNoteFile note) async {
    final file = File(note.path);
    if (file.existsSync()) file.deleteSync();
  }
}

/// Short single-line preview of a Markdown note for the Wave Tools panel.
String labNotePreview(String text, {int maxLength = 90}) {
  final line = text
      .split(RegExp(r'\r?\n'))
      .map((value) => value.trim())
      .firstWhere((value) => value.isNotEmpty, orElse: () => '');
  if (line.isEmpty) return '';
  final cleaned = line
      .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
      .replaceFirst(RegExp(r'^[-*+]\s+'), '')
      .replaceFirst(RegExp(r'^\d+[.)]\s+'), '')
      .replaceFirst(RegExp(r'^>\s*'), '')
      .trim();
  if (cleaned.length <= maxLength) return cleaned;
  return '${cleaned.substring(0, maxLength).trimRight()}...';
}
