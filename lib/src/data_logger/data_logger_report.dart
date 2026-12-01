/// PDF report generator for the Data Logger feature.
///
/// Produces a formatted multi-page PDF document containing:
/// - A headline
/// - An image of the recorded data logging chart
/// - Start and end values for all selected measurement parameters
/// - Total recording time with automatic unit scaling (s / min / h)
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'data_logger_alarms.dart';
import 'data_logger_csv_writer.dart';
import 'data_logger_models.dart';
import 'data_logger_statistics.dart';

/// Generates a PDF report for a completed Data Logger recording session.
class DataLoggerReport {
  DataLoggerReport._();

  /// Build a [Uint8List] containing the PDF bytes for the data logger report.
  ///
  /// [points] must contain at least one data point.
  /// [config] is the active configuration that was used for the recording.
  /// [chartImageBytes] is the raw PNG bytes of the captured chart widget.
  /// When it is null the chart section is omitted, which lets a report be
  /// generated from a stored CSV file without a live chart.
  ///
  /// [recordingStatus] defaults to the status inferred from [points].
  /// [alarmEvents] overrides the events replayed from [config] and [points];
  /// parsed CSV files pass their stored events here.
  static Future<Uint8List> generatePdf({
    required List<DataLoggerPoint> points,
    required DataLoggerConfig config,
    Uint8List? chartImageBytes,
    DataLoggerRecordingStatus? recordingStatus,
    double? setupDurationSeconds,
    List<DataLoggerAlarmEvent>? alarmEvents,
  }) async {
    if (points.isEmpty) {
      throw ArgumentError.value(points, 'points', 'must not be empty');
    }

    final pdf = pw.Document();
    final chartImage = chartImageBytes == null
        ? null
        : pw.MemoryImage(chartImageBytes);

    final first = points.first;
    final last = points.last;
    final status =
        recordingStatus ?? inferDataLoggerRecordingStatus(config, points);
    final timing = _computeTimingSummary(config, points);

    // Build the measurement rows for all enabled parameters.
    final measurementRows = _buildMeasurementRows(config, points, first, last);
    final statistics = computeDataLoggerStatistics(
      config: config,
      points: points,
    );
    final events =
        alarmEvents ?? dataLoggerAlarmEvents(config: config, points: points);

    // Prefer the actual monotonic span; it is the time the data covers. A
    // legacy file or an in-memory recording without actual times falls back
    // to the planned sample span.
    final plannedSeconds = config.durationMinutes * 60.0;
    final recordedSeconds =
        timing.actualDurationSeconds ??
        (last.elapsedSeconds - first.elapsedSeconds)
            .clamp(0.0, plannedSeconds)
            .toDouble();
    final timeStr = _formatDuration(recordedSeconds);
    final plannedStr = _formatDuration(plannedSeconds);
    final statusNote = _recordingWarningText(status, points.length);
    final severeStatus =
        status == DataLoggerRecordingStatus.aborted ||
        status == DataLoggerRecordingStatus.interrupted;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          // ---- Headline ----
          pw.Center(
            child: pw.Text(
              'Data Logger Report',
              style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
            ),
          ),

          // ---- Report Name (description) ----
          if (config.description.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'Report Name: ${config.description}',
              style: const pw.TextStyle(fontSize: 12),
            ),
          ],
          pw.SizedBox(height: 20),

          // ---- Recording status ----
          if (statusNote != null) ...[
            _buildStatusBanner(statusNote, severe: severeStatus),
            pw.SizedBox(height: 16),
          ] else if (status == DataLoggerRecordingStatus.legacy) ...[
            _buildLegacyNote(),
            pw.SizedBox(height: 16),
          ],

          // ---- Chart Image ----
          if (chartImage != null) ...[
            pw.Center(
              child: pw.Container(
                width: double.infinity,
                constraints: const pw.BoxConstraints(maxHeight: 400),
                child: pw.Image(chartImage, fit: pw.BoxFit.contain),
              ),
            ),
            pw.SizedBox(height: 24),
          ],

          // ---- Measurement Values Table ----
          pw.Header(
            text: 'Measurement Values',
            level: 1,
            textStyle: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FlexColumnWidth(2),
              1: const pw.FlexColumnWidth(1.2),
              2: const pw.FlexColumnWidth(1.2),
              3: const pw.FlexColumnWidth(1.2),
              4: const pw.FlexColumnWidth(1.2),
            },
            headers: ['Parameter', 'Start', 'End', 'Min', 'Max'],
            data: measurementRows,
          ),
          pw.SizedBox(height: 24),

          // ---- Statistics ----
          if (statistics.isNotEmpty) ...[
            pw.Header(
              text: 'Statistics',
              level: 1,
              textStyle: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FlexColumnWidth(2),
                1: const pw.FlexColumnWidth(1.2),
                2: const pw.FlexColumnWidth(1.2),
                3: const pw.FlexColumnWidth(1.2),
                4: const pw.FlexColumnWidth(1.4),
                5: const pw.FlexColumnWidth(1.2),
              },
              headers: [
                'Parameter',
                'Mean',
                'Median',
                'Std Dev',
                'Trend/min',
                'Drift',
              ],
              data: _buildStatisticsRows(statistics),
            ),
            pw.SizedBox(height: 24),
          ],

          // ---- Timing Integrity ----
          if (timing.hasActualTimes) ...[
            pw.Header(
              text: 'Timing Integrity',
              level: 1,
              textStyle: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FlexColumnWidth(2),
                1: const pw.FlexColumnWidth(3),
              },
              headers: ['Metric', 'Value'],
              data: _buildTimingRows(
                config,
                timing,
                points.length,
                setupDurationSeconds,
              ),
            ),
            if (timing.warningSamples > 0) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Timing jitter warning: ${timing.warningSamples} of '
                '${timing.timedSamples} samples deviated by more than '
                '±${timing.thresholdSeconds.toStringAsFixed(1)} s.',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.red700,
                ),
              ),
            ],
            pw.SizedBox(height: 24),
          ],

          // ---- Alarm Events ----
          if (events.isNotEmpty) ...[
            pw.Header(
              text: 'Alarm Events',
              level: 1,
              textStyle: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FlexColumnWidth(1),
                1: const pw.FlexColumnWidth(2),
                2: const pw.FlexColumnWidth(1.2),
                3: const pw.FlexColumnWidth(2),
              },
              headers: ['Time', 'Parameter', 'Value', 'Rule'],
              data: _buildAlarmRows(events),
            ),
            pw.SizedBox(height: 24),
          ],

          // ---- Total Recording Time ----
          pw.Text(
            'Total Recording Time: $timeStr',
            style: pw.TextStyle(fontSize: 14),
          ),
          if (status.isIncomplete)
            pw.Text(
              'Planned duration: $plannedStr',
              style: const pw.TextStyle(fontSize: 11),
            ),
        ],
      ),
    );

    return pdf.save();
  }

  /// Generates a report from a Data Logger CSV file.
  ///
  /// The reference parser accepts both the legacy format version 1 and the
  /// current version 2. The recording status footer is preserved, so a file
  /// written by an interrupted or stopped session is marked as incomplete in
  /// the report. [chartImageBytes] is optional; without it the report omits
  /// the chart.
  static Future<Uint8List> generatePdfFromCsv({
    required String csvContent,
    Uint8List? chartImageBytes,
  }) {
    final document = parseDataLoggerCsv(csvContent);
    if (document.points.isEmpty) {
      throw const FormatException('Data Logger CSV contains no samples');
    }
    return generatePdf(
      points: document.points,
      config: document.config,
      chartImageBytes: chartImageBytes,
      recordingStatus: document.recordingStatus,
      setupDurationSeconds: document.setupDurationSeconds,
      alarmEvents: document.alarmEvents,
    );
  }

  /// Timing statistics computed from the actual monotonic sample times.
  static _TimingSummary _computeTimingSummary(
    DataLoggerConfig config,
    List<DataLoggerPoint> points,
  ) {
    final threshold = dataLoggerJitterWarningThresholdSeconds(
      config.intervalSeconds,
    );
    final timed = <DataLoggerPoint>[
      for (final point in points)
        if (point.actualSeconds != null) point,
    ];
    if (timed.isEmpty) {
      return _TimingSummary(
        timedSamples: 0,
        meanAbsoluteJitterSeconds: null,
        maxAbsoluteJitterSeconds: null,
        actualDurationSeconds: null,
        warningSamples: 0,
        thresholdSeconds: threshold,
      );
    }

    var sum = 0.0;
    var max = 0.0;
    var warnings = 0;
    for (final point in timed) {
      final jitter =
          point.jitterSeconds ?? (point.actualSeconds! - point.elapsedSeconds);
      final absolute = jitter.abs();
      sum += absolute;
      if (absolute > max) max = absolute;
      if (absolute > threshold) warnings++;
    }

    return _TimingSummary(
      timedSamples: timed.length,
      meanAbsoluteJitterSeconds: sum / timed.length,
      maxAbsoluteJitterSeconds: max,
      actualDurationSeconds: timed.length > 1
          ? timed.last.actualSeconds! - timed.first.actualSeconds!
          : null,
      warningSamples: warnings,
      thresholdSeconds: threshold,
    );
  }

  /// Rows of the Timing Integrity table.
  static List<List<String>> _buildTimingRows(
    DataLoggerConfig config,
    _TimingSummary timing,
    int totalSamples,
    double? setupDurationSeconds,
  ) {
    return [
      ['Planned interval', '${config.intervalSeconds} s'],
      ['Samples with actual time', '${timing.timedSamples} of $totalSamples'],
      ['Mean deviation', _fmtSeconds(timing.meanAbsoluteJitterSeconds)],
      ['Maximum deviation', _fmtSeconds(timing.maxAbsoluteJitterSeconds)],
      [
        'Jitter warning limit',
        '±${timing.thresholdSeconds.toStringAsFixed(1)} s',
      ],
      ['Samples above limit', '${timing.warningSamples}'],
      if (timing.actualDurationSeconds != null)
        [
          'Actual recording time',
          _formatDuration(timing.actualDurationSeconds!),
        ],
      if (setupDurationSeconds != null)
        ['Initial setup', _fmtSeconds(setupDurationSeconds)],
    ];
  }

  /// Warning text for a recording that did not reach its configured duration.
  static String? _recordingWarningText(
    DataLoggerRecordingStatus status,
    int sampleCount,
  ) {
    switch (status) {
      case DataLoggerRecordingStatus.complete:
      case DataLoggerRecordingStatus.legacy:
        return null;
      case DataLoggerRecordingStatus.stopped:
        return 'Recording stopped before the configured duration: '
            '$sampleCount samples recorded.';
      case DataLoggerRecordingStatus.aborted:
        return 'Recording aborted after $sampleCount samples.';
      case DataLoggerRecordingStatus.interrupted:
        return 'Recording incomplete: the file has no completion marker. '
            '$sampleCount samples were recovered.';
    }
  }

  /// A coloured banner for an incomplete recording.
  static pw.Widget _buildStatusBanner(String text, {required bool severe}) {
    final color = severe ? PdfColors.red700 : PdfColors.orange800;
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: severe ? PdfColors.red50 : PdfColors.orange50,
        border: pw.Border.all(color: color),
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  /// Informational note for a legacy format version 1 file.
  static pw.Widget _buildLegacyNote() {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: const pw.BoxDecoration(color: PdfColors.blue50),
      child: pw.Text(
        'Legacy CSV (format version 1): actual sample times and the '
        'recording completion status were not recorded.',
        style: const pw.TextStyle(fontSize: 10, color: PdfColors.blue900),
      ),
    );
  }

  /// Formats a timing value with three decimals and its unit.
  static String _fmtSeconds(double? seconds) {
    if (seconds == null) return 'N/A';
    return '${seconds.toStringAsFixed(3)} s';
  }

  /// Builds the table data rows for the enabled measurement parameters.
  ///
  /// Each row contains: Parameter, Start, End, Min, Max.
  static List<List<String>> _buildMeasurementRows(
    DataLoggerConfig config,
    List<DataLoggerPoint> points,
    DataLoggerPoint first,
    DataLoggerPoint last,
  ) {
    final rows = <List<String>>[];

    if (config.ch1VppEnabled) {
      rows.add([
        'CH1 Vpp',
        _fmtValue(first.ch1Vpp, 'V'),
        _fmtValue(last.ch1Vpp, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch1Vpp)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch1Vpp)), 'V'),
      ]);
    }
    if (config.ch1MeanEnabled) {
      rows.add([
        'CH1 Mean',
        _fmtValue(first.ch1Mean, 'V'),
        _fmtValue(last.ch1Mean, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch1Mean)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch1Mean)), 'V'),
      ]);
    }
    if (config.ch1RmsEnabled) {
      rows.add([
        'CH1 Rms',
        _fmtValue(first.ch1Rms, 'V'),
        _fmtValue(last.ch1Rms, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch1Rms)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch1Rms)), 'V'),
      ]);
    }
    if (config.ch1DutyEnabled) {
      rows.add([
        'CH1 Duty',
        _fmtDuty(first.ch1Duty),
        _fmtDuty(last.ch1Duty),
        _fmtDuty(_minValue(points.map((p) => p.ch1Duty))),
        _fmtDuty(_maxValue(points.map((p) => p.ch1Duty))),
      ]);
    }
    if (config.ch1FreqEnabled) {
      rows.add([
        'CH1 Freq',
        _fmtFreq(first.ch1Freq),
        _fmtFreq(last.ch1Freq),
        _fmtFreq(_minValue(points.map((p) => p.ch1Freq))),
        _fmtFreq(_maxValue(points.map((p) => p.ch1Freq))),
      ]);
    }
    if (config.ch2VppEnabled) {
      rows.add([
        'CH2 Vpp',
        _fmtValue(first.ch2Vpp, 'V'),
        _fmtValue(last.ch2Vpp, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch2Vpp)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch2Vpp)), 'V'),
      ]);
    }
    if (config.ch2MeanEnabled) {
      rows.add([
        'CH2 Mean',
        _fmtValue(first.ch2Mean, 'V'),
        _fmtValue(last.ch2Mean, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch2Mean)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch2Mean)), 'V'),
      ]);
    }
    if (config.ch2RmsEnabled) {
      rows.add([
        'CH2 Rms',
        _fmtValue(first.ch2Rms, 'V'),
        _fmtValue(last.ch2Rms, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch2Rms)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch2Rms)), 'V'),
      ]);
    }
    if (config.ch2DutyEnabled) {
      rows.add([
        'CH2 Duty',
        _fmtDuty(first.ch2Duty),
        _fmtDuty(last.ch2Duty),
        _fmtDuty(_minValue(points.map((p) => p.ch2Duty))),
        _fmtDuty(_maxValue(points.map((p) => p.ch2Duty))),
      ]);
    }
    if (config.ch2FreqEnabled) {
      rows.add([
        'CH2 Freq',
        _fmtFreq(first.ch2Freq),
        _fmtFreq(last.ch2Freq),
        _fmtFreq(_minValue(points.map((p) => p.ch2Freq))),
        _fmtFreq(_maxValue(points.map((p) => p.ch2Freq))),
      ]);
    }
    if (config.ch3VppEnabled) {
      rows.add([
        'CH3 Vpp',
        _fmtValue(first.ch3Vpp, 'V'),
        _fmtValue(last.ch3Vpp, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch3Vpp)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch3Vpp)), 'V'),
      ]);
    }
    if (config.ch3MeanEnabled) {
      rows.add([
        'CH3 Mean',
        _fmtValue(first.ch3Mean, 'V'),
        _fmtValue(last.ch3Mean, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch3Mean)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch3Mean)), 'V'),
      ]);
    }
    if (config.ch3RmsEnabled) {
      rows.add([
        'CH3 Rms',
        _fmtValue(first.ch3Rms, 'V'),
        _fmtValue(last.ch3Rms, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch3Rms)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch3Rms)), 'V'),
      ]);
    }
    if (config.ch3DutyEnabled) {
      rows.add([
        'CH3 Duty',
        _fmtDuty(first.ch3Duty),
        _fmtDuty(last.ch3Duty),
        _fmtDuty(_minValue(points.map((p) => p.ch3Duty))),
        _fmtDuty(_maxValue(points.map((p) => p.ch3Duty))),
      ]);
    }
    if (config.ch3FreqEnabled) {
      rows.add([
        'CH3 Freq',
        _fmtFreq(first.ch3Freq),
        _fmtFreq(last.ch3Freq),
        _fmtFreq(_minValue(points.map((p) => p.ch3Freq))),
        _fmtFreq(_maxValue(points.map((p) => p.ch3Freq))),
      ]);
    }
    if (config.ch4VppEnabled) {
      rows.add([
        'CH4 Vpp',
        _fmtValue(first.ch4Vpp, 'V'),
        _fmtValue(last.ch4Vpp, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch4Vpp)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch4Vpp)), 'V'),
      ]);
    }
    if (config.ch4MeanEnabled) {
      rows.add([
        'CH4 Mean',
        _fmtValue(first.ch4Mean, 'V'),
        _fmtValue(last.ch4Mean, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch4Mean)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch4Mean)), 'V'),
      ]);
    }
    if (config.ch4RmsEnabled) {
      rows.add([
        'CH4 Rms',
        _fmtValue(first.ch4Rms, 'V'),
        _fmtValue(last.ch4Rms, 'V'),
        _fmtValue(_minValue(points.map((p) => p.ch4Rms)), 'V'),
        _fmtValue(_maxValue(points.map((p) => p.ch4Rms)), 'V'),
      ]);
    }
    if (config.ch4DutyEnabled) {
      rows.add([
        'CH4 Duty',
        _fmtDuty(first.ch4Duty),
        _fmtDuty(last.ch4Duty),
        _fmtDuty(_minValue(points.map((p) => p.ch4Duty))),
        _fmtDuty(_maxValue(points.map((p) => p.ch4Duty))),
      ]);
    }
    if (config.ch4FreqEnabled) {
      rows.add([
        'CH4 Freq',
        _fmtFreq(first.ch4Freq),
        _fmtFreq(last.ch4Freq),
        _fmtFreq(_minValue(points.map((p) => p.ch4Freq))),
        _fmtFreq(_maxValue(points.map((p) => p.ch4Freq))),
      ]);
    }
    if (config.gainDbEnabled) {
      rows.add([
        'Gain (dB)',
        _fmtValue(first.gainDb, 'dB'),
        _fmtValue(last.gainDb, 'dB'),
        _fmtValue(_minValue(points.map((p) => p.gainDb)), 'dB'),
        _fmtValue(_maxValue(points.map((p) => p.gainDb)), 'dB'),
      ]);
    }

    return rows;
  }

  /// Statistics rows in the parameter registry order.
  static List<List<String>> _buildStatisticsRows(
    Map<String, ParameterStatistics> statistics,
  ) {
    final rows = <List<String>>[];
    for (final parameter in dataLoggerParameters) {
      final stats = statistics[parameter.id];
      if (stats == null) continue;
      rows.add([
        parameter.label,
        _fmtUnit(stats.mean, stats.unit),
        _fmtUnit(stats.median, stats.unit),
        _fmtUnit(stats.standardDeviation, stats.unit),
        stats.trendPerMinute == null
            ? 'N/A'
            : '${_fmtUnit(stats.trendPerMinute, stats.unit)}/min',
        stats.driftPercent == null
            ? 'N/A'
            : '${stats.driftPercent!.toStringAsFixed(2)} %',
      ]);
    }
    return rows;
  }

  /// Alarm event rows with the configured bound as the rule description.
  static List<List<String>> _buildAlarmRows(List<DataLoggerAlarmEvent> events) {
    return [
      for (final event in events)
        [
          _formatDuration(event.elapsedSeconds),
          event.parameterLabel,
          _fmtUnit(
            event.value,
            dataLoggerParameterById(event.parameterId)?.unit ?? '',
          ),
          _alarmRuleText(event),
        ],
    ];
  }

  static String _alarmRuleText(DataLoggerAlarmEvent event) {
    final unit = dataLoggerParameterById(event.parameterId)?.unit ?? '';
    if (event.direction == DataLoggerAlarmDirection.belowLower) {
      return 'below ${_fmtUnit(event.lower, unit)}';
    }
    return 'above ${_fmtUnit(event.upper, unit)}';
  }

  /// Formats a value with the unit conventions used by the Data Logger.
  static String _fmtUnit(double? value, String unit) {
    if (value == null) return 'N/A';
    switch (unit) {
      case 'Hz':
        return _fmtFreq(value);
      case '%':
        return '${value.toStringAsFixed(1)} %';
      case 'dB':
        return '${value.toStringAsFixed(2)} dB';
      default:
        return '${value.toStringAsFixed(3)} $unit';
    }
  }

  /// Returns the minimum non-null double from the iterable, or null if empty.
  static double? _minValue(Iterable<double?> values) {
    double? min;
    for (final v in values) {
      if (v != null && (min == null || v < min)) min = v;
    }
    return min;
  }

  /// Returns the maximum non-null double from the iterable, or null if empty.
  static double? _maxValue(Iterable<double?> values) {
    double? max;
    for (final v in values) {
      if (v != null && (max == null || v > max)) max = v;
    }
    return max;
  }

  /// Format a numeric value with its [unit] (volts or decibels),
  /// returning "N/A" if null.
  static String _fmtValue(double? value, String unit) {
    if (value == null) return 'N/A';
    return '${value.toStringAsFixed(3)} $unit';
  }

  /// Format a duty cycle value, returning "N/A" if null.
  static String _fmtDuty(double? value) {
    if (value == null) return 'N/A';
    return '${value.toStringAsFixed(1)} %';
  }

  /// Format a frequency value with SI prefix, returning "N/A" if null.
  static String _fmtFreq(double? value) {
    if (value == null) return 'N/A';
    final abs = value.abs();
    if (abs >= 1e6) return '${(value / 1e6).toStringAsFixed(2)} MHz';
    if (abs >= 1e3) return '${(value / 1e3).toStringAsFixed(2)} kHz';
    return '${value.toStringAsFixed(1)} Hz';
  }

  /// Formats a duration in seconds to a human-readable string.
  ///
  /// - Less than 120 seconds → "X seconds"
  /// - Less than 7200 seconds (2 hours) → "X min Y s"
  /// - 7200 seconds or more → "X h Y min"
  static String _formatDuration(double totalSeconds) {
    final s = totalSeconds.round();
    if (s < 120) {
      return '$s seconds';
    } else if (s < 7200) {
      final min = s ~/ 60;
      final sec = s % 60;
      if (sec == 0) return '$min min';
      return '$min min $sec s';
    } else {
      final h = s ~/ 3600;
      final min = (s % 3600) ~/ 60;
      if (min == 0) return '$h h';
      return '$h h $min min';
    }
  }
}

/// Timing summary for the report's Timing Integrity section.
class _TimingSummary {
  /// Number of points that carry an actual monotonic time.
  final int timedSamples;

  final double? meanAbsoluteJitterSeconds;
  final double? maxAbsoluteJitterSeconds;

  /// Span between the first and last actual sample time, when at least two
  /// samples carry one.
  final double? actualDurationSeconds;

  /// Number of samples above [thresholdSeconds].
  final int warningSamples;

  /// Deviation limit derived from the configured sampling interval.
  final double thresholdSeconds;

  const _TimingSummary({
    required this.timedSamples,
    required this.meanAbsoluteJitterSeconds,
    required this.maxAbsoluteJitterSeconds,
    required this.actualDurationSeconds,
    required this.warningSamples,
    required this.thresholdSeconds,
  });

  bool get hasActualTimes => timedSamples > 0;
}
