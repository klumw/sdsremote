import 'dart:io';

import '../app/app_paths.dart';
import 'timelapse.dart';

/// A saved timelapse run on disk.
///
/// The folder layout is
/// `<base>/<YYYY-MM-DD_HH-MM-SS>/<prefix>_<NNNN>.png`. There is no metadata
/// file, so the start time, prefix and frame count are derived from the
/// folder and file names.
class TimelapseRun {
  TimelapseRun({
    required this.directory,
    required this.startedAt,
    required this.prefix,
    required List<File> frames,
  }) : frames = List<File>.unmodifiable(frames);

  final Directory directory;

  /// Start time parsed from the folder name, or the folder's modification
  /// time when the name does not follow the timestamp convention.
  final DateTime startedAt;

  /// File-name prefix shared by the frames (best effort).
  final String prefix;

  /// Frame files in playback order.
  final List<File> frames;

  String get folderName => timelapseFolderName(directory);

  int get frameCount => frames.length;

  bool get hasFrames => frames.isNotEmpty;

  File? get firstFrame => frames.isEmpty ? null : frames.first;

  File? get lastFrame => frames.isEmpty ? null : frames.last;
}

/// Lists and deletes timelapse runs below [directory].
///
/// All disk access for the timelapse browser lives here; the planning and
/// session logic in `timelapse.dart` stays I/O-free.
class TimelapseLibrary {
  TimelapseLibrary({Directory? directory})
    : directory = directory ?? AppPaths.timelapseDirectory;

  /// Base directory that contains one folder per run.
  final Directory directory;

  /// Returns the saved runs, newest first.
  ///
  /// A missing base directory yields an empty list. Entries that are not
  /// directories are ignored; unreadable run folders are skipped.
  Future<List<TimelapseRun>> listRuns() async {
    if (!await directory.exists()) return const <TimelapseRun>[];
    final runs = <TimelapseRun>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final run = await _readRun(entity);
      if (run != null) runs.add(run);
    }
    runs.sort((a, b) {
      final byTime = b.startedAt.compareTo(a.startedAt);
      if (byTime != 0) return byTime;
      return b.folderName.compareTo(a.folderName);
    });
    return runs;
  }

  /// Deletes [run] including all frames.
  ///
  /// Does nothing when the folder no longer exists. File-system errors are
  /// propagated so the dialog can report them.
  Future<void> deleteRun(TimelapseRun run) async {
    if (await run.directory.exists()) {
      await run.directory.delete(recursive: true);
    }
  }

  Future<TimelapseRun?> _readRun(Directory runDirectory) async {
    final files = <File>[];
    try {
      await for (final entity in runDirectory.list(followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.png')) {
          files.add(entity);
        }
      }
    } on FileSystemException {
      return null;
    }
    final frames = sortTimelapseFrames(files);
    final folderName = timelapseFolderName(runDirectory);
    DateTime startedAt;
    final parsed = parseTimelapseRunTimestamp(folderName);
    if (parsed != null) {
      startedAt = parsed;
    } else {
      try {
        startedAt = (await runDirectory.stat()).modified;
      } on FileSystemException {
        startedAt = DateTime.fromMillisecondsSinceEpoch(0);
      }
    }
    final prefix = timelapsePrefixFromFrameNames(
      frames.map((file) => timelapseFileName(file)),
    );
    return TimelapseRun(
      directory: runDirectory,
      startedAt: startedAt,
      prefix: prefix,
      frames: frames,
    );
  }
}

final RegExp _runFolderPattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})(?:_\d+)?$',
);

final RegExp _frameNamePattern = RegExp(
  r'^(.*)_([0-9]+)\.png$',
  caseSensitive: false,
);

/// Parses the timestamp of a run folder such as `2026-10-31_14-30-05`.
///
/// The optional `_N` suffix used to avoid same-second folder collisions is
/// ignored. Returns null for names that do not follow the convention or
/// contain out-of-range components.
DateTime? parseTimelapseRunTimestamp(String folderName) {
  final match = _runFolderPattern.firstMatch(folderName);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  final result = DateTime(year, month, day, hour, minute, second);
  if (result.year != year ||
      result.month != month ||
      result.day != day ||
      result.hour != hour ||
      result.minute != minute ||
      result.second != second) {
    return null;
  }
  return result;
}

/// Returns the numeric frame index of [fileName], or null when the name does
/// not follow `<prefix>_<digits>.png`.
int? timelapseFrameNumber(String fileName) {
  final match = _frameNamePattern.firstMatch(fileName);
  if (match == null) return null;
  return int.tryParse(match.group(2)!);
}

/// Derives the most likely prefix from a run's frame file names.
///
/// The most frequent prefix of numeric-suffixed PNG names wins; ties keep the
/// first one encountered. Without a recognizable name the first file stem is
/// used, then [fallback].
String timelapsePrefixFromFrameNames(
  Iterable<String> fileNames, {
  String fallback = 'timelapse',
}) {
  final counts = <String, int>{};
  String? firstStem;
  for (final name in fileNames) {
    firstStem ??= _stemOf(name);
    final match = _frameNamePattern.firstMatch(name);
    if (match == null) continue;
    final prefix = match.group(1)!;
    if (prefix.isEmpty) continue;
    counts[prefix] = (counts[prefix] ?? 0) + 1;
  }
  if (counts.isNotEmpty) {
    var best = counts.keys.first;
    var bestCount = counts[best]!;
    for (final entry in counts.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
      }
    }
    return best;
  }
  if (firstStem != null && firstStem.isNotEmpty) return firstStem;
  return fallback;
}

/// Sorts frames by their numeric suffix, falling back to the file name.
List<File> sortTimelapseFrames(Iterable<File> files) {
  final sorted = files.toList();
  sorted.sort((a, b) {
    final aNumber = timelapseFrameNumber(timelapseFileName(a));
    final bNumber = timelapseFrameNumber(timelapseFileName(b));
    if (aNumber != null && bNumber != null && aNumber != bNumber) {
      return aNumber.compareTo(bNumber);
    }
    if (aNumber != null && bNumber == null) return -1;
    if (aNumber == null && bNumber != null) return 1;
    return timelapseFileName(
      a,
    ).toLowerCase().compareTo(timelapseFileName(b).toLowerCase());
  });
  return sorted;
}

/// Creates a folder for a new run and avoids same-second collisions by
/// appending `_2`, `_3`, ... when the timestamped folder already exists.
Future<Directory> createTimelapseRunDirectory(
  Directory base,
  DateTime startedAt,
) async {
  final baseName = timelapseRunFolderName(startedAt);
  final separator = Platform.pathSeparator;
  var candidate = Directory('${base.path}$separator$baseName');
  var suffix = 2;
  while (await candidate.exists()) {
    candidate = Directory('${base.path}$separator${baseName}_$suffix');
    suffix++;
  }
  return candidate.create(recursive: true);
}

/// Returns the last path segment of [file].
String timelapseFileName(File file) {
  final segments = file.uri.pathSegments;
  for (var i = segments.length - 1; i >= 0; i--) {
    if (segments[i].isNotEmpty) return segments[i];
  }
  return file.path;
}

/// Returns the last path segment of [directory].
String timelapseFolderName(Directory directory) {
  final segments = directory.uri.pathSegments;
  for (var i = segments.length - 1; i >= 0; i--) {
    if (segments[i].isNotEmpty) return segments[i];
  }
  return directory.path;
}

String _stemOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return dot > 0 ? fileName.substring(0, dot) : fileName;
}
