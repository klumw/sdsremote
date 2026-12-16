/// PDF report files of the application's panels.
///
/// Each panel stores its generated reports in its own directory. The store
/// lists and deletes those files, newest first, so the report viewer uses one
/// implementation for every panel.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_paths.dart';

/// The panels that save PDF reports.
enum PdfReportCategory {
  waveform,
  digital,
  screenshot,
  logger,
  bode;

  /// Directory holding the PDF reports of this category.
  Directory get directory => switch (this) {
    PdfReportCategory.waveform => AppPaths.waveformReportsDirectory,
    PdfReportCategory.digital => AppPaths.digitalReportsDirectory,
    PdfReportCategory.screenshot => AppPaths.screenshotReportsDirectory,
    PdfReportCategory.logger => AppPaths.loggerReportsDirectory,
    PdfReportCategory.bode => AppPaths.bodeReportsDirectory,
  };

  /// Title of the report list dialog.
  String get reportTitle => switch (this) {
    PdfReportCategory.waveform => 'Waveform Reports',
    PdfReportCategory.digital => 'Digital Reports',
    PdfReportCategory.screenshot => 'Screenshot Reports',
    PdfReportCategory.logger => 'Data Logger Reports',
    PdfReportCategory.bode => 'Bode Plot Reports',
  };
}

/// One saved PDF report.
class PdfReportFile {
  const PdfReportFile({
    required this.path,
    required this.name,
    required this.modified,
  });

  /// Absolute path of the `.pdf` file.
  final String path;

  /// File name including the `.pdf` extension.
  final String name;

  /// Last modification time, used for sorting the list.
  final DateTime modified;

  /// File name without the `.pdf` extension.
  String get displayName => name.toLowerCase().endsWith('.pdf')
      ? name.substring(0, name.length - 4)
      : name;
}

/// Lists, opens and deletes the PDF reports of one category.
///
/// [directory] can be supplied by tests to use a temporary folder; production
/// code derives it from [PdfReportCategory.directory].
class PdfReportStore {
  PdfReportStore({PdfReportCategory? category, Directory? directory})
    : assert(category != null || directory != null),
      _category = category,
      _directory = directory;

  final PdfReportCategory? _category;
  final Directory? _directory;

  /// The panel category of this store, when constructed with one.
  PdfReportCategory? get category => _category;

  Directory get directory => _directory ?? _category!.directory;

  static final Map<PdfReportCategory, ValueNotifier<int>> _revisions = {
    for (final category in PdfReportCategory.values)
      category: ValueNotifier<int>(0),
  };

  /// Revision counter of [category].
  ///
  /// It changes whenever a report of the category is saved or deleted, so
  /// viewer buttons can update their enabled state.
  static ValueListenable<int> revisionOf(PdfReportCategory category) =>
      _revisions[category]!;

  /// Signals that the reports of [category] changed.
  static void notifyChanged(PdfReportCategory category) {
    _revisions[category]!.value++;
  }

  /// Saved reports, newest first.
  ///
  /// The directory holds only a few PDF files, so the listing uses
  /// synchronous I/O, mirroring `LabNoteStore.list`. Files are sorted by
  /// modification time descending, then by name ascending.
  Future<List<PdfReportFile>> list() async {
    final dir = directory;
    if (!dir.existsSync()) return const <PdfReportFile>[];

    final files = <PdfReportFile>[];
    for (final entity in dir.listSync()) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.pdf')) {
        continue;
      }
      final DateTime modified;
      try {
        modified = entity.statSync().modified;
      } on FileSystemException {
        // The file vanished between listing and stat; skip it.
        continue;
      }
      files.add(
        PdfReportFile(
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

  /// Opens [report] with the system's default PDF viewer.
  ///
  /// Returns false when no application could be started.
  Future<bool> open(PdfReportFile report) async {
    try {
      return await launchUrl(
        Uri.file(report.path),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  /// Deletes [report] from disk and notifies listeners of the change.
  ///
  /// A file that is already gone is ignored, matching `LabNoteStore.delete`.
  Future<void> delete(PdfReportFile report) async {
    final file = File(report.path);
    if (file.existsSync()) file.deleteSync();
    final category = _category;
    if (category != null) notifyChanged(category);
  }
}
