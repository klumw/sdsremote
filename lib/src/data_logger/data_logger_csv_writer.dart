/// CSV export, streaming writer and reference parser for Data Logger data.
///
/// Two formats exist:
///
/// * **Format version 1 (legacy)** — `Time (s)` plus the measurement columns.
///   Files carry `# Saved:`, `# Device:`, `# Duration:` and `# Interval:`
///   comments and may end with alarm-event comments.
/// * **Format version 2** — the same columns plus `Actual Time (s)` and a
///   `# Format Version: 2` comment. The streaming writer appends a
///   `# Recording End:` footer when the recording finalizes. A file without
///   that footer is reported as [DataLoggerRecordingStatus.interrupted], so a
///   partial file created by a crash never counts as a complete recording.
///
/// [parseDataLoggerCsv] is the reference parser: it reads both versions so
/// existing recordings stay usable while new recordings gain the actual
/// per-sample timestamp.
library;

import 'dart:io';
import 'dart:math' as math;

import 'data_logger_alarms.dart';
import 'data_logger_models.dart';
import 'data_logger_statistics.dart';

/// Current Data Logger CSV format version.
const int dataLoggerCsvFormatVersion = 2;

/// Column that carries the planned sample time.
const String dataLoggerCsvTimeHeader = 'Time (s)';

/// Column that carries the actual sample time from the monotonic clock.
///
/// Present in format version 2; absent from legacy version 1 files.
const String dataLoggerCsvActualTimeHeader = 'Actual Time (s)';

/// Header text for a parameter, e.g. `CH1 Vpp` with unit `V` becomes
/// `CH1 Vpp (V)`.
String _csvHeader(DataLoggerParameter parameter) => parameter.unit.isEmpty
    ? parameter.label
    : '${parameter.label} (${parameter.unit})';

/// Header name to stable parameter id, used by the reference parser.
final Map<String, String> _parameterIdByHeader = {
  for (final parameter in dataLoggerParameters)
    _csvHeader(parameter): parameter.id,
};

/// Parameter label to stable parameter id, used to read alarm-event comments.
final Map<String, String> _parameterIdByLabel = {
  for (final parameter in dataLoggerParameters) parameter.label: parameter.id,
};

List<DataLoggerParameter> _includedColumns(
  DataLoggerConfig config,
  Set<String> hiddenLines,
) => [
  for (final parameter in dataLoggerParameters)
    if (parameter.isEnabled(config) && !hiddenLines.contains(parameter.id))
      parameter,
];

String _columnHeaderLine(List<DataLoggerParameter> columns) {
  final headers = <String>[
    dataLoggerCsvTimeHeader,
    dataLoggerCsvActualTimeHeader,
    for (final parameter in columns) _csvHeader(parameter),
  ];
  return '${headers.join(',')}\n';
}

String _formatCsvNumber(double? value) {
  if (value == null || !value.isFinite) return '';
  return value.toStringAsFixed(6);
}

String _csvRow(DataLoggerPoint point, List<DataLoggerParameter> columns) {
  final cells = <String>[
    point.elapsedSeconds.toStringAsFixed(1),
    point.actualSeconds == null ? '' : point.actualSeconds!.toStringAsFixed(6),
    for (final parameter in columns) _formatCsvNumber(parameter.valueOf(point)),
  ];
  return '${cells.join(',')}\n';
}

String _alarmEventLine(DataLoggerAlarmEvent event) =>
    '# Alarm Event: t=${event.elapsedSeconds.toStringAsFixed(1)}s, '
    '${event.parameterLabel}=${event.value.toStringAsFixed(6)}, '
    '${event.direction.name}, '
    'lower=${event.lower?.toStringAsFixed(6) ?? '-'}, '
    'upper=${event.upper?.toStringAsFixed(6) ?? '-'}';

String _headerComments({
  required DataLoggerConfig config,
  required String deviceName,
  DateTime? savedAt,
  DateTime? startedAt,
}) {
  final buffer = StringBuffer()
    ..writeln('# SDS-Remote Data Logger Data')
    ..writeln('# Format Version: $dataLoggerCsvFormatVersion')
    ..writeln(
      '# Actual Time: monotonic seconds since the sampling clock started '
      '(after the initial setup)',
    );
  if (savedAt != null) {
    buffer.writeln('# Saved: ${savedAt.toIso8601String()}');
  }
  if (startedAt != null) {
    buffer.writeln('# Started: ${startedAt.toIso8601String()}');
  }
  buffer
    ..writeln('# Device: $deviceName')
    ..writeln('# Duration: ${config.durationMinutes} min')
    ..writeln('# Interval: ${config.intervalSeconds} s');
  if (config.description.isNotEmpty) {
    buffer.writeln('# Description: ${config.description}');
  }
  buffer.writeln('#');
  return buffer.toString();
}

String _footerComments({
  required DataLoggerRecordingStatus status,
  required int sampleCount,
  DateTime? savedAt,
  double? setupDurationSeconds,
  int alarmEventCount = 0,
}) {
  final buffer = StringBuffer()..writeln('#');
  if (alarmEventCount > 0) {
    buffer.writeln('# Alarm Events: $alarmEventCount');
  }
  buffer
    ..writeln('# Recording End: ${status.name}')
    ..writeln('# Sample Count: $sampleCount');
  if (savedAt != null) {
    buffer.writeln('# Saved: ${savedAt.toIso8601String()}');
  }
  if (setupDurationSeconds != null && setupDurationSeconds > 0) {
    buffer.writeln(
      '# Setup Duration: ${setupDurationSeconds.toStringAsFixed(3)} s',
    );
  }
  return buffer.toString();
}

/// Infers the recording status of an in-memory point list.
///
/// A recording is complete when its last sample reached the configured
/// duration. Anything shorter was stopped by the user and must not be
/// presented as a complete recording.
DataLoggerRecordingStatus inferDataLoggerRecordingStatus(
  DataLoggerConfig config,
  List<DataLoggerPoint> points,
) {
  if (points.isEmpty) return DataLoggerRecordingStatus.interrupted;
  final totalSeconds = config.durationMinutes * 60.0;
  if (points.last.elapsedSeconds + 1e-9 >= totalSeconds) {
    return DataLoggerRecordingStatus.complete;
  }
  return DataLoggerRecordingStatus.stopped;
}

/// Builds the CSV content for Data Logger measurements.
///
/// Columns are included only for measurements enabled in [config] AND not
/// hidden via [hiddenLines] (the chip toggle buttons in the UI).
///
/// This is a pure function with no I/O dependency and is used for the
/// explicit CSV save. The live recording is written incrementally by
/// [DataLoggerCsvStreamWriter].
String buildDataLoggerCsv({
  required DataLoggerConfig config,
  required List<DataLoggerPoint> points,
  required Set<String> hiddenLines,
  required String deviceName,
  DateTime? savedAt,
  DateTime? startedAt,
  DataLoggerRecordingStatus? recordingStatus,
  double? setupDurationSeconds,
}) {
  final saved = savedAt ?? DateTime.now();
  final started = startedAt ?? (points.isEmpty ? null : points.first.timestamp);
  final status =
      recordingStatus ?? inferDataLoggerRecordingStatus(config, points);
  final columns = _includedColumns(config, hiddenLines);
  final alarmEvents = dataLoggerAlarmEvents(config: config, points: points);

  final csvBuffer = StringBuffer()
    ..write(
      _headerComments(
        config: config,
        deviceName: deviceName,
        savedAt: saved,
        startedAt: started,
      ),
    )
    ..write(_columnHeaderLine(columns));

  for (final point in points) {
    csvBuffer.write(_csvRow(point, columns));
  }

  // ---- Alarm events ----
  // Kept as comment lines so tools that parse the data table are unaffected.
  if (alarmEvents.isNotEmpty) {
    csvBuffer
      ..writeln('#')
      ..writeln('# Alarm Events: ${alarmEvents.length}');
    for (final event in alarmEvents) {
      csvBuffer.writeln(_alarmEventLine(event));
    }
  }

  csvBuffer.write(
    _footerComments(
      status: status,
      sampleCount: points.length,
      savedAt: saved,
      setupDurationSeconds: setupDurationSeconds,
    ),
  );
  return csvBuffer.toString();
}

/// Appends Data Logger rows to a file while a recording is running.
///
/// The writer creates the file and writes the header immediately, then
/// appends and flushes every sample so a crash loses at most the sample that
/// was being written. [finish] appends the completion footer that the
/// reference parser requires before it treats a file as complete.
class DataLoggerCsvStreamWriter {
  DataLoggerCsvStreamWriter._({
    required this.file,
    required RandomAccessFile handle,
    required List<DataLoggerParameter> columns,
  }) : _handle = handle,
       _columns = columns;

  /// The file being written.
  final File file;

  final RandomAccessFile _handle;
  final List<DataLoggerParameter> _columns;

  /// Serializes writes so the completion footer cannot overtake a sample.
  Future<void> _writeChain = Future<void>.value();
  bool _finished = false;
  int _sampleCount = 0;
  int _alarmEventCount = 0;

  /// Number of sample rows written so far.
  int get sampleCount => _sampleCount;

  /// Whether the completion footer has been written.
  bool get isFinished => _finished;

  /// Creates [file] and writes the CSV header.
  ///
  /// The file is created with [FileMode.write], so an existing file at the
  /// same path is truncated; callers must pick a unique path.
  static Future<DataLoggerCsvStreamWriter> create({
    required File file,
    required DataLoggerConfig config,
    required String deviceName,
    required DateTime startedAt,
    Set<String> hiddenLines = const {},
  }) async {
    await file.parent.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    try {
      final columns = _includedColumns(config, hiddenLines);
      await handle.writeString(
        _headerComments(
          config: config,
          deviceName: deviceName,
          startedAt: startedAt,
        ),
      );
      await handle.writeString(_columnHeaderLine(columns));
      await handle.flush();
      return DataLoggerCsvStreamWriter._(
        file: file,
        handle: handle,
        columns: columns,
      );
    } catch (_) {
      await handle.close();
      rethrow;
    }
  }

  /// Appends one sample row and flushes it to the operating system.
  Future<void> addPoint(DataLoggerPoint point) {
    final task = _writeChain.then((_) async {
      if (_finished) return;
      await _handle.writeString(_csvRow(point, _columns));
      await _handle.flush();
      _sampleCount++;
    });
    _writeChain = task.catchError((Object _) {});
    return task;
  }

  /// Appends one alarm-event comment line.
  Future<void> addAlarmEvent(DataLoggerAlarmEvent event) {
    final task = _writeChain.then((_) async {
      if (_finished) return;
      await _handle.writeString('${_alarmEventLine(event)}\n');
      await _handle.flush();
      _alarmEventCount++;
    });
    _writeChain = task.catchError((Object _) {});
    return task;
  }

  /// Writes the completion footer and closes the file.
  ///
  /// [DataLoggerRecordingStatus.complete] is reserved for recordings that
  /// reached their configured duration. Stopped and aborted recordings keep
  /// the footer but are reported as incomplete by the parser.
  Future<void> finish(
    DataLoggerRecordingStatus status, {
    double? setupDurationSeconds,
  }) {
    final task = _writeChain.then((_) async {
      if (_finished) return;
      _finished = true;
      try {
        await _handle.writeString(
          _footerComments(
            status: status,
            sampleCount: _sampleCount,
            savedAt: DateTime.now(),
            setupDurationSeconds: setupDurationSeconds,
            alarmEventCount: _alarmEventCount,
          ),
        );
        await _handle.flush();
      } finally {
        await _handle.close();
      }
    });
    _writeChain = task.catchError((Object _) {});
    return task;
  }
}

/// Parsed contents of a Data Logger CSV file (version 1 or 2).
class DataLoggerCsvDocument {
  /// Format version read from the file, or inferred from its columns.
  final int formatVersion;

  /// Wall-clock time of the first sample, when the file records it.
  final DateTime? startedAt;

  /// Wall-clock time at which the file was saved, when recorded.
  final DateTime? savedAt;

  /// Wall-clock time at which the recording finalized, when recorded.
  final DateTime? endedAt;

  final String? deviceName;
  final String? description;

  /// Configuration reconstructed from the file's metadata and columns.
  ///
  /// Columns that are absent from the file are disabled, so the report only
  /// shows the measurements the file actually carries.
  final DataLoggerConfig config;

  final List<DataLoggerPoint> points;
  final List<DataLoggerAlarmEvent> alarmEvents;

  /// Completion state derived from the footer.
  final DataLoggerRecordingStatus recordingStatus;

  /// Duration of the one-time initial setup, when the writer recorded it.
  final double? setupDurationSeconds;

  const DataLoggerCsvDocument({
    required this.formatVersion,
    required this.startedAt,
    required this.savedAt,
    required this.endedAt,
    required this.deviceName,
    required this.description,
    required this.config,
    required this.points,
    required this.alarmEvents,
    required this.recordingStatus,
    required this.setupDurationSeconds,
  });

  /// Whether the recording can be treated as complete.
  ///
  /// Legacy version 1 files count as complete because they were only written
  /// on explicit save; stopped, aborted and interrupted recordings do not.
  bool get isComplete => recordingStatus.isComplete;

  /// Whether the file ended before the configured duration.
  bool get isIncomplete => recordingStatus.isIncomplete;

  /// Whether at least one point carries an actual monotonic timestamp.
  bool get hasActualTimes => points.any((point) => point.actualSeconds != null);

  /// Number of recorded samples.
  int get sampleCount => points.length;
}

class _RawDataRow {
  final double plannedSeconds;
  final double? actualSeconds;
  final Map<String, double?> values;

  const _RawDataRow({
    required this.plannedSeconds,
    required this.actualSeconds,
    required this.values,
  });
}

class _RawAlarmEvent {
  final double elapsedSeconds;
  final String parameterId;
  final String parameterLabel;
  final double value;
  final DataLoggerAlarmDirection direction;
  final double? lower;
  final double? upper;

  const _RawAlarmEvent({
    required this.elapsedSeconds,
    required this.parameterId,
    required this.parameterLabel,
    required this.value,
    required this.direction,
    required this.lower,
    required this.upper,
  });
}

String _commentValue(String body, String label) =>
    body.substring(label.length).trim();

DateTime? _parseCommentDate(String value) {
  final token = value.split(RegExp(r'\s+')).first;
  return DateTime.tryParse(token);
}

int? _leadingInt(String value) {
  final match = RegExp(r'^[+-]?\d+').firstMatch(value);
  return match == null ? null : int.tryParse(match.group(0)!);
}

double? _leadingDouble(String value) {
  final match = RegExp(
    r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?',
  ).firstMatch(value);
  return match == null ? null : double.tryParse(match.group(0)!);
}

DataLoggerRecordingStatus? _parseRecordingStatus(String value) {
  final name = value.split(RegExp(r'[\s;,]')).first.toLowerCase();
  for (final status in DataLoggerRecordingStatus.values) {
    if (status.name == name) return status;
  }
  return null;
}

final RegExp _alarmEventPattern = RegExp(
  r'^t=([+-]?(?:\d+(?:\.\d*)?|\.\d+))s,\s*'
  r'(.+?)=([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?),\s*'
  r'(belowLower|aboveUpper),\s*'
  r'lower=([^,]+),\s*upper=(.+)$',
);

_RawAlarmEvent? _parseAlarmEvent(String value) {
  final match = _alarmEventPattern.firstMatch(value);
  if (match == null) return null;
  final elapsed = double.tryParse(match.group(1)!);
  final label = match.group(2)!.trim();
  final measured = double.tryParse(match.group(3)!);
  DataLoggerAlarmDirection? direction;
  for (final candidate in DataLoggerAlarmDirection.values) {
    if (candidate.name == match.group(4)) {
      direction = candidate;
      break;
    }
  }
  final parameterId = _parameterIdByLabel[label];
  if (elapsed == null ||
      measured == null ||
      direction == null ||
      parameterId == null) {
    return null;
  }
  return _RawAlarmEvent(
    elapsedSeconds: elapsed,
    parameterId: parameterId,
    parameterLabel: label,
    value: measured,
    direction: direction,
    lower: double.tryParse(match.group(5)!.trim()),
    upper: double.tryParse(match.group(6)!.trim()),
  );
}

/// Parses a Data Logger CSV file.
///
/// Version 1 (legacy) and version 2 files are accepted. Version 2 files
/// carry `Actual Time (s)` and are considered complete only when the
/// `# Recording End: complete` footer is present. A version 2 file without a
/// footer is [DataLoggerRecordingStatus.interrupted].
///
/// Throws a [FormatException] when the content is not a Data Logger CSV.
DataLoggerCsvDocument parseDataLoggerCsv(String content) {
  int? declaredVersion;
  DateTime? savedAt;
  DateTime? startedAt;
  DateTime? endedAt;
  String? deviceName;
  String? description;
  int? intervalSeconds;
  int? durationMinutes;
  double? setupDurationSeconds;
  DataLoggerRecordingStatus? endStatus;
  int? declaredSampleCount;
  final rawAlarms = <_RawAlarmEvent>[];
  List<String>? headerCells;
  final rawRows = <_RawDataRow>[];

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#')) {
      final body = line.substring(1).trim();
      if (body.startsWith('Format Version:')) {
        declaredVersion ??= _leadingInt(_commentValue(body, 'Format Version:'));
      } else if (body.startsWith('Saved:')) {
        savedAt ??= _parseCommentDate(_commentValue(body, 'Saved:'));
      } else if (body.startsWith('Started:')) {
        startedAt ??= _parseCommentDate(_commentValue(body, 'Started:'));
      } else if (body.startsWith('Recording End Time:')) {
        endedAt ??= _parseCommentDate(
          _commentValue(body, 'Recording End Time:'),
        );
      } else if (body.startsWith('Recording End:')) {
        endStatus ??= _parseRecordingStatus(
          _commentValue(body, 'Recording End:'),
        );
      } else if (body.startsWith('Device:')) {
        deviceName ??= _commentValue(body, 'Device:');
      } else if (body.startsWith('Description:')) {
        description ??= _commentValue(body, 'Description:');
      } else if (body.startsWith('Duration:')) {
        durationMinutes ??= _leadingInt(_commentValue(body, 'Duration:'));
      } else if (body.startsWith('Interval:')) {
        intervalSeconds ??= _leadingInt(_commentValue(body, 'Interval:'));
      } else if (body.startsWith('Setup Duration:')) {
        setupDurationSeconds ??= _leadingDouble(
          _commentValue(body, 'Setup Duration:'),
        );
      } else if (body.startsWith('Sample Count:')) {
        declaredSampleCount ??= _leadingInt(
          _commentValue(body, 'Sample Count:'),
        );
      } else if (body.startsWith('Alarm Event:')) {
        final event = _parseAlarmEvent(_commentValue(body, 'Alarm Event:'));
        if (event != null) rawAlarms.add(event);
      }
      continue;
    }

    if (headerCells == null) {
      headerCells = line.split(',').map((cell) => cell.trim()).toList();
      if (!headerCells.contains(dataLoggerCsvTimeHeader)) {
        throw const FormatException(
          'Not a Data Logger CSV: Time (s) column is missing',
        );
      }
      if (!headerCells.any(_parameterIdByHeader.containsKey)) {
        throw const FormatException(
          'Not a Data Logger CSV: no measurement columns',
        );
      }
      continue;
    }

    final cells = line.split(',');
    final timeIndex = headerCells.indexOf(dataLoggerCsvTimeHeader);
    final actualIndex = headerCells.indexOf(dataLoggerCsvActualTimeHeader);
    if (timeIndex < 0 || timeIndex >= cells.length) continue;
    final planned = double.tryParse(cells[timeIndex].trim());
    if (planned == null || !planned.isFinite) continue;

    final actual = actualIndex >= 0 && actualIndex < cells.length
        ? double.tryParse(cells[actualIndex].trim())
        : null;

    final values = <String, double?>{};
    for (var i = 0; i < headerCells.length && i < cells.length; i++) {
      final parameterId = _parameterIdByHeader[headerCells[i]];
      if (parameterId == null) continue;
      values[parameterId] = double.tryParse(cells[i].trim());
    }
    rawRows.add(
      _RawDataRow(
        plannedSeconds: planned,
        actualSeconds: actual,
        values: values,
      ),
    );
  }

  if (headerCells == null) {
    throw const FormatException('Not a Data Logger CSV: header row is missing');
  }

  final actualIndex = headerCells.indexOf(dataLoggerCsvActualTimeHeader);
  final formatVersion = declaredVersion ?? (actualIndex >= 0 ? 2 : 1);
  final parameterIds = <String>{
    for (var i = 0; i < headerCells.length; i++)
      if (_parameterIdByHeader[headerCells[i]] != null)
        _parameterIdByHeader[headerCells[i]]!,
  };

  final inferredDuration = rawRows.isEmpty
      ? 1
      : math.max(1, (rawRows.last.plannedSeconds / 60).ceil());
  final effectiveInterval = intervalSeconds != null && intervalSeconds > 0
      ? intervalSeconds
      : 10;
  final effectiveDuration = durationMinutes != null && durationMinutes >= 0
      ? durationMinutes
      : inferredDuration;
  var config = DataLoggerConfig(
    intervalSeconds: effectiveInterval,
    durationMinutes: effectiveDuration,
    description: description ?? '',
  );
  for (final id in parameterIds) {
    config = switch (id) {
      'ch1_vpp' => config.copyWith(ch1VppEnabled: true),
      'ch1_mean' => config.copyWith(ch1MeanEnabled: true),
      'ch1_rms' => config.copyWith(ch1RmsEnabled: true),
      'ch1_duty' => config.copyWith(ch1DutyEnabled: true),
      'ch1_freq' => config.copyWith(ch1FreqEnabled: true),
      'ch2_vpp' => config.copyWith(ch2VppEnabled: true),
      'ch2_mean' => config.copyWith(ch2MeanEnabled: true),
      'ch2_rms' => config.copyWith(ch2RmsEnabled: true),
      'ch2_duty' => config.copyWith(ch2DutyEnabled: true),
      'ch2_freq' => config.copyWith(ch2FreqEnabled: true),
      'ch3_vpp' => config.copyWith(ch3VppEnabled: true),
      'ch3_mean' => config.copyWith(ch3MeanEnabled: true),
      'ch3_rms' => config.copyWith(ch3RmsEnabled: true),
      'ch3_duty' => config.copyWith(ch3DutyEnabled: true),
      'ch3_freq' => config.copyWith(ch3FreqEnabled: true),
      'ch4_vpp' => config.copyWith(ch4VppEnabled: true),
      'ch4_mean' => config.copyWith(ch4MeanEnabled: true),
      'ch4_rms' => config.copyWith(ch4RmsEnabled: true),
      'ch4_duty' => config.copyWith(ch4DutyEnabled: true),
      'ch4_freq' => config.copyWith(ch4FreqEnabled: true),
      'gain_db' => config.copyWith(gainDbEnabled: true),
      _ => config,
    };
  }

  final baseTime = startedAt ?? savedAt;
  DateTime timeFor(double elapsedSeconds) =>
      baseTime?.add(
        Duration(microseconds: (elapsedSeconds * 1000000).round()),
      ) ??
      DateTime.fromMillisecondsSinceEpoch(0);

  final points = <DataLoggerPoint>[
    for (final row in rawRows)
      DataLoggerPoint(
        timestamp: timeFor(row.plannedSeconds),
        elapsedSeconds: row.plannedSeconds,
        actualSeconds: row.actualSeconds,
        jitterSeconds: row.actualSeconds == null
            ? null
            : row.actualSeconds! - row.plannedSeconds,
        ch1Vpp: row.values['ch1_vpp'],
        ch1Mean: row.values['ch1_mean'],
        ch1Rms: row.values['ch1_rms'],
        ch1Duty: row.values['ch1_duty'],
        ch1Freq: row.values['ch1_freq'],
        ch2Vpp: row.values['ch2_vpp'],
        ch2Mean: row.values['ch2_mean'],
        ch2Rms: row.values['ch2_rms'],
        ch2Duty: row.values['ch2_duty'],
        ch2Freq: row.values['ch2_freq'],
        ch3Vpp: row.values['ch3_vpp'],
        ch3Mean: row.values['ch3_mean'],
        ch3Rms: row.values['ch3_rms'],
        ch3Duty: row.values['ch3_duty'],
        ch3Freq: row.values['ch3_freq'],
        ch4Vpp: row.values['ch4_vpp'],
        ch4Mean: row.values['ch4_mean'],
        ch4Rms: row.values['ch4_rms'],
        ch4Duty: row.values['ch4_duty'],
        ch4Freq: row.values['ch4_freq'],
        gainDb: row.values['gain_db'],
      ),
  ];

  final alarmEvents = <DataLoggerAlarmEvent>[
    for (final raw in rawAlarms)
      DataLoggerAlarmEvent(
        timestamp: timeFor(raw.elapsedSeconds),
        elapsedSeconds: raw.elapsedSeconds,
        parameterId: raw.parameterId,
        parameterLabel: raw.parameterLabel,
        value: raw.value,
        direction: raw.direction,
        lower: raw.lower,
        upper: raw.upper,
      ),
  ]..sort((a, b) => a.elapsedSeconds.compareTo(b.elapsedSeconds));

  var recordingStatus =
      endStatus ??
      (formatVersion <= 1
          ? DataLoggerRecordingStatus.legacy
          : DataLoggerRecordingStatus.interrupted);
  if (recordingStatus == DataLoggerRecordingStatus.complete &&
      declaredSampleCount != null &&
      declaredSampleCount != points.length) {
    // The footer promises a different number of rows than the file contains:
    // part of the recording was lost, so it must not count as complete.
    recordingStatus = DataLoggerRecordingStatus.interrupted;
  }

  return DataLoggerCsvDocument(
    formatVersion: formatVersion,
    startedAt: startedAt,
    savedAt: savedAt,
    endedAt: endedAt,
    deviceName: deviceName,
    description: description,
    config: config,
    points: points,
    alarmEvents: alarmEvents,
    recordingStatus: recordingStatus,
    setupDurationSeconds: setupDurationSeconds,
  );
}
