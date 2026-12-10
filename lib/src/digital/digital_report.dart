/// PDF measurement report for an acquired digital (MSO) capture.
///
/// Contains the chart image, the per-channel signal measurements, the lane
/// layout, the time markers, the acquisition metadata and, when a protocol is
/// decoded, the protocol configuration, its decoded elements, the detection
/// evidence and any protocol deviations.
///
/// The class is pure computation and returns the PDF bytes without touching
/// the file system, mirroring `WaveformReport`, `BodeReport` and
/// `DataLoggerReport`.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'digital_models.dart';
import 'protocols/can_fd_models.dart';
import 'protocols/can_protocol.dart';
import 'protocols/i2c_protocol.dart';
import 'protocols/i2s_protocol.dart';
import 'protocols/protocol_display.dart';
import 'protocols/protocol_models.dart';
import 'protocols/spi_protocol.dart';
import 'protocols/uart_protocol.dart';

/// One digital channel row of the report.
class DigitalReportChannel {
  const DigitalReportChannel({
    required this.channel,
    required this.label,
    required this.visible,
    required this.frequencyHz,
    required this.periodSeconds,
    required this.dutyPercent,
    required this.jitterPercent,
    required this.highFractionPercent,
    required this.edgeCount,
    required this.pointCount,
  });

  /// Combined channel index (0 = D0, 16 = CH1).
  final int channel;

  /// Optional user-assigned lane name.
  final String? label;

  /// Whether the channel lane is currently shown in the chart.
  final bool visible;

  final double? frequencyHz;
  final double? periodSeconds;
  final double? dutyPercent;
  final double? jitterPercent;
  final double? highFractionPercent;
  final int? edgeCount;
  final int? pointCount;
}

/// One time marker of the digital chart.
class DigitalReportMarker {
  const DigitalReportMarker({
    required this.timeSeconds,
    required this.label,
    required this.deltaSeconds,
  });

  final double timeSeconds;
  final String? label;

  /// Distance to the previous marker, when a previous marker exists.
  final double? deltaSeconds;
}

/// Everything the digital report shows.
class DigitalReportData {
  const DigitalReportData({
    required this.deviceName,
    required this.timestamp,
    required this.digitalEnabled,
    required this.sampleRate,
    required this.recordPoints,
    required this.transferredPoints,
    required this.tdDiv,
    required this.trdl,
    required this.timebase,
    required this.acquiredAt,
    required this.lowThreshold,
    required this.highThreshold,
    required this.channels,
    required this.markers,
    required this.decodeSettings,
    required this.assignment,
    required this.decode,
    required this.detection,
    this.reportName,
  });

  final String deviceName;
  final DateTime timestamp;
  final bool digitalEnabled;
  final double sampleRate;
  final int recordPoints;
  final int transferredPoints;

  /// Time base in seconds per division.
  final double tdDiv;

  /// Trigger delay in seconds.
  final double trdl;

  final DigitalTimebase? timebase;
  final DateTime? acquiredAt;
  final DigitalGroupThreshold? lowThreshold;
  final DigitalGroupThreshold? highThreshold;
  final List<DigitalReportChannel> channels;
  final List<DigitalReportMarker> markers;
  final DigitalDecodeSettings decodeSettings;

  /// Assignment currently shown in the chart, when a decode exists.
  final ProtocolAssignment? assignment;

  /// Active decode result, or `null` when no protocol is decoded.
  final ProtocolDecodeResult? decode;

  /// Detector candidate of the current acquisition, when auto detection ran.
  final ProtocolDetection? detection;

  final String? reportName;

  /// Whether the decode comes from the automatic detector.
  bool get isAutoDetected => decodeSettings.autoDetect;
}

/// Builds the PDF bytes of the digital measurement report.
class DigitalReport {
  DigitalReport._();

  /// Maximum number of decoded elements listed in the table.
  ///
  /// Longer captures are summarized; the complete decode remains available in
  /// the application.
  static const int maxDecodedRows = 500;

  static Future<Uint8List> generatePdf({
    required Uint8List chartImageBytes,
    required DigitalReportData data,
  }) async {
    final pdf = pw.Document();
    final chartImage = pw.MemoryImage(chartImageBytes);
    final deviations = data.decode == null
        ? const <String>[]
        : analyzeDigitalProtocolDeviations(
            decode: data.decode!,
            detection: data.detection,
            autoDetect: data.isAutoDetected,
          );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Center(
            child: pw.Text(
              'Digital Measurement Report',
              style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
            ),
          ),
          if (data.reportName != null &&
              data.reportName!.trim().isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'Report Name: ${data.reportName!.trim()}',
              style: const pw.TextStyle(fontSize: 12),
            ),
          ],
          pw.SizedBox(height: 8),
          pw.Text(
            'Date: ${_fmtTimestamp(data.timestamp)}',
            style: const pw.TextStyle(fontSize: 12),
          ),
          if (data.deviceName.isNotEmpty)
            pw.Text(
              'Device: ${data.deviceName}',
              style: const pw.TextStyle(fontSize: 12),
            ),
          pw.SizedBox(height: 20),

          // ---- Chart image ----
          pw.Center(
            child: pw.Container(
              width: double.infinity,
              constraints: const pw.BoxConstraints(maxHeight: 400),
              child: pw.Image(chartImage, fit: pw.BoxFit.contain),
            ),
          ),
          pw.SizedBox(height: 24),

          // ---- Acquisition ----
          ..._sectionHeader('Digital Acquisition'),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FlexColumnWidth(2),
              1: const pw.FlexColumnWidth(1.6),
            },
            headers: ['Parameter', 'Value'],
            data: _acquisitionRows(data),
          ),
          pw.SizedBox(height: 24),

          // ---- Channels ----
          ..._sectionHeader('Channel Measurements'),
          if (data.channels.isEmpty)
            pw.Text('No digital channel data available.')
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FlexColumnWidth(0.5),
                1: const pw.FlexColumnWidth(1.0),
                2: const pw.FlexColumnWidth(0.55),
                3: const pw.FlexColumnWidth(1.1),
                4: const pw.FlexColumnWidth(1.1),
                5: const pw.FlexColumnWidth(0.8),
                6: const pw.FlexColumnWidth(0.8),
                7: const pw.FlexColumnWidth(0.65),
                8: const pw.FlexColumnWidth(0.8),
                9: const pw.FlexColumnWidth(0.8),
              },
              headers: [
                'Line',
                'Name',
                'View',
                'Frequency',
                'Period',
                'Duty',
                'Jitter',
                'Edges',
                'High',
                'Points',
              ],
              data: [
                for (final channel in data.channels)
                  [
                    digitalChannelName(channel.channel),
                    _text(channel.label) ?? 'N/A',
                    channel.visible ? 'yes' : 'no',
                    _fmtFrequency(channel.frequencyHz),
                    _fmtTime(channel.periodSeconds),
                    _fmtPercent(channel.dutyPercent),
                    _fmtPercent(channel.jitterPercent),
                    channel.edgeCount == null ? 'N/A' : '${channel.edgeCount}',
                    _fmtPercent(channel.highFractionPercent),
                    channel.pointCount == null
                        ? 'N/A'
                        : '${channel.pointCount}',
                  ],
              ],
            ),
          pw.SizedBox(height: 24),

          // ---- Markers ----
          ..._sectionHeader('Time Markers'),
          if (data.markers.isEmpty)
            pw.Text('No time markers placed.')
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FlexColumnWidth(0.5),
                1: const pw.FlexColumnWidth(1.4),
                2: const pw.FlexColumnWidth(2.0),
                3: const pw.FlexColumnWidth(1.2),
              },
              headers: ['#', 'Time', 'Label', 'Delta'],
              data: [
                for (var index = 0; index < data.markers.length; index++)
                  [
                    '${index + 1}',
                    _fmtTime(data.markers[index].timeSeconds),
                    _text(data.markers[index].label) ?? 'N/A',
                    _fmtTime(data.markers[index].deltaSeconds),
                  ],
              ],
            ),
          pw.SizedBox(height: 24),

          // ---- Protocol decode ----
          ..._protocolSection(data, deviations),
        ],
      ),
    );

    return pdf.save();
  }

  static List<pw.Widget> _sectionHeader(String text) => [
    pw.Header(
      text: text,
      level: 1,
      textStyle: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 12),
  ];

  static List<List<String>> _acquisitionRows(DigitalReportData data) {
    final rows = <List<String>>[
      ['Digital state', data.digitalEnabled ? 'ON' : 'OFF'],
      ['Sample rate', _fmtSi(data.sampleRate, 'Sa/s')],
      ['Record', data.recordPoints > 0 ? '${data.recordPoints} pts' : 'N/A'],
      [
        'Transferred',
        data.transferredPoints > 0 ? '${data.transferredPoints} pts' : 'N/A',
      ],
      ['Time base', _fmtSi(data.tdDiv, 's/div')],
      ['Trigger delay', _fmtSi(data.trdl, 's')],
      if (data.timebase != null) ...[
        ['Sample interval', _fmtTime(data.timebase!.sampleInterval)],
        ['Captured span', _fmtTime(_capturedSpan(data.timebase!))],
      ],
      [
        'Acquired',
        data.acquiredAt == null ? 'N/A' : _fmtTimestamp(data.acquiredAt!),
      ],
      ['L8 threshold', _fmtThreshold(data.lowThreshold)],
      ['H8 threshold', _fmtThreshold(data.highThreshold)],
      if (data.channels.isNotEmpty)
        [
          'Channels with data',
          data.channels
              .map((channel) => digitalChannelName(channel.channel))
              .join(', '),
        ],
    ];
    return rows;
  }

  static double _capturedSpan(DigitalTimebase timebase) {
    final points = timebase.pointCount;
    return points > 1 ? (points - 1) * timebase.sampleInterval : 0;
  }

  static String _fmtThreshold(DigitalGroupThreshold? threshold) {
    if (threshold == null) return 'N/A';
    final family = threshold.family;
    if (family == DigitalLogicFamily.custom) {
      return '${family.label} '
          '(${threshold.customVolts.toStringAsFixed(3)} V)';
    }
    return family.label;
  }

  static List<pw.Widget> _protocolSection(
    DigitalReportData data,
    List<String> deviations,
  ) {
    final decode = data.decode;
    final widgets = <pw.Widget>[..._sectionHeader('Protocol Decode')];
    if (decode == null) {
      widgets.add(pw.Text('No protocol is decoded for this acquisition.'));
      return widgets;
    }

    widgets.add(
      pw.TableHelper.fromTextArray(
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        headerAlignment: pw.Alignment.centerLeft,
        cellAlignment: pw.Alignment.centerLeft,
        columnWidths: {
          0: const pw.FlexColumnWidth(1.6),
          1: const pw.FlexColumnWidth(2.0),
        },
        headers: ['Protocol Setting', 'Value'],
        data: _protocolConfigurationRows(data, decode),
      ),
    );
    widgets.add(pw.SizedBox(height: 12));

    widgets.add(
      pw.TableHelper.fromTextArray(
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        headerAlignment: pw.Alignment.centerLeft,
        cellAlignment: pw.Alignment.centerLeft,
        columnWidths: {
          0: const pw.FlexColumnWidth(1.6),
          1: const pw.FlexColumnWidth(2.0),
        },
        headers: ['Decode Result', 'Value'],
        data: _protocolResultRows(data, decode),
      ),
    );

    final detection = data.detection;
    if (data.isAutoDetected &&
        detection != null &&
        detection.evidence.isNotEmpty) {
      widgets.add(pw.SizedBox(height: 16));
      widgets.add(
        pw.Header(
          text: 'Detection Evidence',
          level: 2,
          textStyle: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
        ),
      );
      widgets.add(pw.SizedBox(height: 8));
      for (final line in detection.evidence) {
        widgets.add(
          pw.Bullet(
            text: _asciiSafe(line),
            style: const pw.TextStyle(fontSize: 9),
          ),
        );
      }
    }

    widgets.add(pw.SizedBox(height: 16));
    widgets.add(
      pw.Header(
        text: 'Protocol Deviations',
        level: 2,
        textStyle: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
    );
    widgets.add(pw.SizedBox(height: 8));
    if (deviations.isEmpty) {
      widgets.add(pw.Text('No protocol deviations detected.'));
    } else {
      for (final deviation in deviations) {
        widgets.add(
          pw.Bullet(
            text: _asciiSafe(deviation),
            style: const pw.TextStyle(fontSize: 9),
          ),
        );
      }
    }

    widgets.add(pw.SizedBox(height: 16));
    widgets.add(
      pw.Header(
        text: 'Decoded Elements',
        level: 2,
        textStyle: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
    );
    widgets.add(pw.SizedBox(height: 8));
    final items = decode.items;
    if (items.isEmpty) {
      widgets.add(pw.Text('No decoded elements available.'));
      return widgets;
    }
    final shown = items.length > maxDecodedRows
        ? items.sublist(0, maxDecodedRows)
        : items;
    final String lastColumnHeader = switch (decode.assignment.protocol) {
      DigitalProtocol.i2c => 'Type',
      DigitalProtocol.spi => 'Line',
      DigitalProtocol.uart => 'Line',
      DigitalProtocol.can => 'Type',
      DigitalProtocol.canFd => 'Type',
      _ => 'Slot',
    };
    widgets.add(
      pw.TableHelper.fromTextArray(
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 8),
        headerAlignment: pw.Alignment.centerLeft,
        cellAlignment: pw.Alignment.centerLeft,
        columnWidths: {
          0: const pw.FlexColumnWidth(0.4),
          1: const pw.FlexColumnWidth(1.3),
          2: const pw.FlexColumnWidth(1.8),
          3: const pw.FlexColumnWidth(1.3),
          4: const pw.FlexColumnWidth(0.6),
          5: const pw.FlexColumnWidth(0.8),
        },
        headers: ['#', 'Start', 'Label', 'Value', 'Bits', lastColumnHeader],
        data: [
          for (var index = 0; index < shown.length; index++)
            [
              '${index + 1}',
              _fmtTime(shown[index].startSeconds),
              _asciiSafe(shown[index].label),
              _fmtValue(shown[index].value),
              shown[index].bitCount == null
                  ? 'N/A'
                  : '${shown[index].bitCount}',
              switch (decode.assignment.protocol) {
                DigitalProtocol.i2c => _i2cElementType(shown[index]),
                DigitalProtocol.spi => _spiElementLine(shown[index]),
                DigitalProtocol.uart => _uartElementLine(shown[index]),
                DigitalProtocol.can => _canElementType(shown[index]),
                DigitalProtocol.canFd => _canFdElementType(shown[index]),
                _ => _text(shown[index].metadata['slot']) ?? 'N/A',
              },
            ],
        ],
      ),
    );
    if (items.length > maxDecodedRows) {
      widgets.add(pw.SizedBox(height: 6));
      widgets.add(
        pw.Text(
          'Showing the first $maxDecodedRows of ${items.length} decoded '
          'elements.',
          style: const pw.TextStyle(fontSize: 9),
        ),
      );
    }
    return widgets;
  }

  static List<List<String>> _protocolConfigurationRows(
    DigitalReportData data,
    ProtocolDecodeResult decode,
  ) {
    // The decode result carries the effective assignment: manual role-only
    // assignments have their slot geometry and word length derived by the
    // decoder, and the report must show the values that were actually used.
    final assignment = decode.assignment;
    final detection = data.detection;
    final rows = <List<String>>[
      ['Protocol', assignment.protocol.label],
      [
        'Mode',
        data.isAutoDetected
            ? 'Auto detect'
                  '${detection != null ? ' (${(detection.confidence * 100).toStringAsFixed(1)} %)' : ''}'
            : 'Manual',
      ],
    ];
    for (final entry in _orderedChannels(assignment).entries) {
      rows.add([
        protocolRoleDisplayLabel(entry.key, assignment),
        digitalChannelName(entry.value),
      ]);
    }
    rows.addAll(_settingRows(assignment));
    return rows;
  }

  static Map<ProtocolRole, int> _orderedChannels(
    ProtocolAssignment assignment,
  ) {
    final ordered = <ProtocolRole, int>{};
    for (final role in ProtocolRole.values) {
      final channel = assignment.channels[role];
      if (channel != null) ordered[role] = channel;
    }
    return ordered;
  }

  static List<List<String>> _settingRows(ProtocolAssignment assignment) {
    final settings = assignment.settings;
    if (assignment.protocol == DigitalProtocol.spi) {
      final decoder = SpiDecoderSettings.fromAssignment(assignment);
      return <List<String>>[
        ['Mode', decoder.mode.label],
        ['Word length', '${decoder.wordLength} bit'],
        ['Bit order', decoder.msbFirst ? 'MSB first' : 'LSB first'],
        [
          'CS polarity',
          decoder.chipSelectActiveLow ? 'Active low' : 'Active high',
        ],
      ];
    }
    if (assignment.protocol == DigitalProtocol.i2c) {
      final decoder = I2cDecoderSettings.fromAssignment(assignment);
      return <List<String>>[
        ['Address mode', decoder.addressMode.label],
        ['Sampling', 'SCL rising edge'],
      ];
    }
    if (assignment.protocol == DigitalProtocol.uart) {
      final decoder = UartDecoderSettings.fromAssignment(assignment);
      return <List<String>>[
        [
          'Baud rate',
          decoder.baudRate == null ? 'Auto' : '${decoder.baudRate} bit/s',
        ],
        ['Frame', uartFrameFormatLabel(decoder)],
        ['Data bits', '${decoder.dataBits} bit'],
        ['Parity', decoder.parity.label],
        ['Stop bits', decoder.stopBits.label],
        ['Idle level', decoder.idleHigh ? 'High (1)' : 'Low (0)'],
        ['Bit order', decoder.msbFirst ? 'MSB first' : 'LSB first'],
      ];
    }
    if (assignment.protocol == DigitalProtocol.can) {
      final decoder = CanDecoderSettings.fromAssignment(assignment);
      return <List<String>>[
        [
          'Bit rate',
          decoder.bitRate == null ? 'Auto' : '${decoder.bitRate} bit/s',
        ],
        ['Polarity', decoder.polarity.label],
        [
          'Lines',
          assignment.hasRole(ProtocolRole.canLow)
              ? 'Differential (CAN_H + CAN_L)'
              : 'Single line',
        ],
      ];
    }
    if (assignment.protocol == DigitalProtocol.canFd) {
      final decoder = CanFdDecoderSettings.fromAssignment(assignment);
      final bool differential =
          decoder.inputMode == CanFdInputMode.differential ||
          (decoder.inputMode == CanFdInputMode.auto &&
              assignment.hasRole(ProtocolRole.canLow));
      final double? manualThreshold = differential
          ? decoder.differentialThresholdVolts
          : decoder.singleEndedThresholdVolts;
      return <List<String>>[
        ['Nominal bit rate', '${decoder.nominalBitRate} bit/s'],
        ['Data bit rate', '${decoder.dataBitRate} bit/s'],
        [
          'Sample points',
          '${decoder.nominalSamplePointPercent.toStringAsFixed(1)} % / '
              '${decoder.dataSamplePointPercent.toStringAsFixed(1)} %',
        ],
        [
          'Input',
          differential ? 'Differential (CAN_H + CAN_L)' : 'Single line',
        ],
        ['Threshold', decoder.thresholdMode.label],
        if (manualThreshold != null)
          ['Manual threshold', '${manualThreshold.toStringAsFixed(2)} V'],
        [
          'Hysteresis',
          '${(differential ? decoder.differentialHysteresisPercent : decoder.singleEndedHysteresisPercent).toStringAsFixed(1)} %',
        ],
        ['Polarity', decoder.polarity.label],
        [
          'Deskew',
          '${decoder.deskew.toStringAsFixed(1)} ${decoder.deskewUnit.label}',
        ],
        [
          'CRC',
          decoder.isoFd ? 'ISO 11898-1:2015' : 'Bosch 2012 (experimental)',
        ],
      ];
    }
    if (assignment.protocol == DigitalProtocol.i2s) {
      final decoder = I2sDecoderSettings.fromAssignment(assignment);
      return <List<String>>[
        ['Format', decoder.format.label],
        ['Word length', '${decoder.wordLength} bit'],
        ['Slot width', '${decoder.slotBits} bit'],
        ['Frame width', '${decoder.frameBits} bit'],
        ['Sample edge', decoder.sampleOnRisingEdge ? 'Rising' : 'Falling'],
        [
          'WS polarity',
          decoder.wordSelectHighIsLeft ? 'High = left' : 'Low = left',
        ],
        ['Bit order', decoder.msbFirst ? 'MSB first' : 'LSB first'],
        ['Slots', decoder.slotMode.label],
      ];
    }
    final rows = <List<String>>[];
    final keys = settings.keys.toList()..sort();
    for (final key in keys) {
      rows.add([key, _text(settings[key]) ?? 'N/A']);
    }
    return rows;
  }

  static List<List<String>> _protocolResultRows(
    DigitalReportData data,
    ProtocolDecodeResult decode,
  ) {
    final List<List<String>> rows;
    if (decode.assignment.protocol == DigitalProtocol.spi) {
      rows = <List<String>>[
        ['Clock rate', _fmtFrequency(decode.framesPerSecond)],
        ['Transfers', '${decode.frameCount}'],
        ['Decoded words', '${decode.items.length}'],
        [
          'Word length',
          decode.wordLength == null ? 'N/A' : '${decode.wordLength} bit',
        ],
      ];
    } else if (decode.assignment.protocol == DigitalProtocol.uart) {
      final int parityErrors = decode.items
          .where((item) => item.metadata['parityOk'] == false)
          .length;
      rows = <List<String>>[
        [
          'Baud rate',
          decode.framesPerSecond == null
              ? 'N/A'
              : '${decode.framesPerSecond!.round()} bit/s',
        ],
        ['Frames', '${decode.frameCount}'],
        ['Parity errors', '$parityErrors'],
        [
          'Data bits',
          decode.wordLength == null ? 'N/A' : '${decode.wordLength} bit',
        ],
      ];
    } else if (decode.assignment.protocol == DigitalProtocol.i2c) {
      final int bytes = decode.items.fold<int>(
        0,
        (sum, item) => sum + _intMetadata(item, 'byteCount', 1),
      );
      final int addresses = decode.items
          .where((item) => item.metadata['kind'] == 'address')
          .length;
      final int unacknowledged = decode.items
          .where((item) => item.metadata['ack'] == false)
          .length;
      rows = <List<String>>[
        ['Bus rate', _fmtFrequency(decode.framesPerSecond)],
        ['Transfers', '${decode.frameCount}'],
        ['Decoded bytes', '$bytes'],
        ['Addresses', '$addresses'],
        ['Not acknowledged', '$unacknowledged'],
      ];
    } else if (decode.assignment.protocol == DigitalProtocol.can) {
      final int extended = decode.items
          .where((item) => item.metadata['extended'] == true)
          .length;
      final int remote = decode.items
          .where((item) => item.metadata['remote'] == true)
          .length;
      final int crcErrors = decode.items
          .where((item) => item.metadata['crcOk'] == false)
          .length;
      rows = <List<String>>[
        [
          'Bit rate',
          decode.framesPerSecond == null
              ? 'N/A'
              : '${decode.framesPerSecond!.round()} bit/s',
        ],
        ['Frames', '${decode.frameCount}'],
        ['Standard frames', '${decode.frameCount - extended}'],
        ['Extended frames', '$extended'],
        ['Remote frames', '$remote'],
        ['CRC errors', '$crcErrors'],
      ];
    } else if (decode.assignment.protocol == DigitalProtocol.canFd) {
      final settings = CanFdDecoderSettings.fromAssignment(decode.assignment);
      final int classic = decode.items
          .where((item) => item.metadata['format'] == 'classic')
          .length;
      final int fd = decode.items
          .where((item) => item.metadata['format'] == 'fd')
          .length;
      final int brs = decode.items
          .where((item) => item.metadata['brs'] == true)
          .length;
      final int crcErrors = decode.items
          .where((item) => item.metadata['crcOk'] == false)
          .length;
      final int stuffErrors = decode.items.where((item) {
        final errors = item.metadata['errors'];
        return errors is List && errors.contains('stuff');
      }).length;
      final int incomplete = decode.items
          .where((item) => item.metadata['status'] == 'incomplete')
          .length;
      rows = <List<String>>[
        ['Nominal bit rate', '${settings.nominalBitRate} bit/s'],
        ['Data bit rate', '${settings.dataBitRate} bit/s'],
        ['Frames', '${decode.frameCount}'],
        ['Classic frames', '$classic'],
        ['FD frames', '$fd'],
        ['BRS frames', '$brs'],
        ['CRC errors', '$crcErrors'],
        ['Stuff errors', '$stuffErrors'],
        ['Incomplete frames', '$incomplete'],
      ];
    } else {
      rows = <List<String>>[
        ['Frame rate', _fmtFrequency(decode.framesPerSecond)],
        ['Decoded elements', '${decode.items.length}'],
        ['Frames', '${decode.frameCount}'],
        [
          'Word length',
          decode.wordLength == null ? 'N/A' : '${decode.wordLength} bit',
        ],
      ];
    }
    final detection = data.detection;
    if (data.isAutoDetected && detection != null) {
      rows.add([
        'Detection confidence',
        '${(detection.confidence * 100).toStringAsFixed(1)} %',
      ]);
    }
    return rows;
  }

  static int _intMetadata(DecodedItem item, String key, int fallback) {
    final Object? value = item.metadata[key];
    return value is num ? value.toInt() : fallback;
  }

  static String _i2cElementType(DecodedItem item) {
    final bool ack = item.metadata['ack'] != false;
    final bool read = item.metadata['read'] == true;
    final String base;
    if (item.metadata['kind'] == 'address') {
      base = read ? 'Address R' : 'Address W';
    } else {
      base = read ? 'Data R' : 'Data W';
    }
    return ack ? base : '$base NACK';
  }

  static String _spiElementLine(DecodedItem item) =>
      switch (item.metadata['line']) {
        'mosi' => 'MOSI',
        'miso' => 'MISO',
        _ => 'N/A',
      };

  static String _uartElementLine(DecodedItem item) =>
      switch (item.metadata['line']) {
        'rx' => 'RX',
        'tx' => 'TX',
        _ => 'N/A',
      };

  static String _canFdElementType(DecodedItem item) {
    if (item.metadata['kind'] == 'errorFrame') {
      return 'Error/overload frame';
    }
    if (item.metadata['status'] == 'incomplete') return 'Incomplete frame';
    final bool fd = item.metadata['format'] == 'fd';
    final bool extended = item.metadata['extended'] == true;
    final String base =
        '${fd ? 'FD ' : ''}${extended ? 'Extended' : 'Standard'} Data';
    if (item.metadata['crcOk'] == false) return '$base CRC error';
    final Object? errors = item.metadata['errors'];
    if (errors is List && errors.contains('stuff')) {
      return '$base stuff error';
    }
    if (item.metadata['acked'] == false) return '$base no ACK';
    return base;
  }

  static String _canElementType(DecodedItem item) {
    final bool extended = item.metadata['extended'] == true;
    final bool remote = item.metadata['remote'] == true;
    final String base =
        '${extended ? 'Extended' : 'Standard'} '
        '${remote ? 'Remote' : 'Data'}';
    if (item.metadata['crcOk'] == false) return '$base CRC error';
    if (item.metadata['acked'] == false) return '$base no ACK';
    return base;
  }

  static String _fmtValue(int? value) {
    if (value == null) return 'N/A';
    final hex = value.toRadixString(16).toUpperCase();
    return '0x${hex.length.isOdd ? '0$hex' : hex}';
  }

  static String? _text(Object? value) {
    if (value == null) return null;
    final text = value is double && value.isFinite
        ? _trimNumber(value)
        : value.toString();
    return text.trim().isEmpty ? null : _asciiSafe(text);
  }

  static String _trimNumber(double value) {
    final text = value.toStringAsFixed(6);
    return text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  static String _fmtTimestamp(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }

  static String _fmtPercent(double? value) => value == null || !value.isFinite
      ? 'N/A'
      : '${value.toStringAsFixed(2)} %';

  static String _fmtFrequency(double? value) {
    if (value == null || !value.isFinite || value <= 0) return 'N/A';
    if (value >= 1e6) return '${(value / 1e6).toStringAsFixed(4)} MHz';
    if (value >= 1e3) return '${(value / 1e3).toStringAsFixed(4)} kHz';
    return '${value.toStringAsFixed(2)} Hz';
  }

  static String _fmtTime(double? value) {
    if (value == null || !value.isFinite) return 'N/A';
    final abs = value.abs();
    if (abs >= 1) return '${value.toStringAsFixed(4)} s';
    if (abs >= 1e-3) return '${(value * 1e3).toStringAsFixed(3)} ms';
    if (abs >= 1e-6) return '${(value * 1e6).toStringAsFixed(3)} us';
    if (abs >= 1e-9) return '${(value * 1e9).toStringAsFixed(3)} ns';
    return '${(value * 1e12).toStringAsFixed(0)} ps';
  }

  /// ASCII-safe SI formatting (the PDF's Helvetica has no Unicode support).
  static String _fmtSi(double value, String unit) {
    if (!value.isFinite) return 'N/A';
    if (value == 0) return '0 $unit';
    final abs = value.abs();
    final (factor, prefix) = switch (abs) {
      >= 1e9 => (1e9, 'G'),
      >= 1e6 => (1e6, 'M'),
      >= 1e3 => (1e3, 'k'),
      >= 1 => (1.0, ''),
      >= 1e-3 => (1e-3, 'm'),
      >= 1e-6 => (1e-6, 'u'),
      >= 1e-9 => (1e-9, 'n'),
      _ => (1e-12, 'p'),
    };
    return '${_trimNumber(value / factor)} $prefix$unit';
  }

  static String _asciiSafe(String text) {
    const replacements = <String, String>{
      'µ': 'u',
      'μ': 'u',
      'Ω': 'Ohm',
      '°': 'deg',
      '±': '+/-',
      '×': 'x',
      '≤': '<=',
      '≥': '>=',
      '≈': '~',
      '→': '->',
      '–': '-',
      'N/A': '-',
      '’': "'",
      '‘': "'",
      '“': '"',
      '”': '"',
      '…': '...',
      '·': '.',
    };
    var result = text;
    for (final entry in replacements.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result.replaceAll(RegExp(r'[^\x00-\x7F]'), '?');
  }
}

/// Protocol deviations of a decode result.
///
/// Combines the decoder's own warnings with structural checks on the decoded
/// element timeline: gaps that indicate missing elements, slot-sequence
/// breaks, and a low automatic-detection confidence.
List<String> analyzeDigitalProtocolDeviations({
  required ProtocolDecodeResult decode,
  ProtocolDetection? detection,
  bool autoDetect = false,
}) {
  final deviations = <String>[];
  void addIfNew(String text) {
    final trimmed = text.trim();
    if (trimmed.isNotEmpty && !deviations.contains(trimmed)) {
      deviations.add(trimmed);
    }
  }

  for (final warning in decode.warnings) {
    addIfNew(warning);
  }

  final items = decode.items;
  final bool isI2c = decode.assignment.protocol == DigitalProtocol.i2c;
  final bool isSpi = decode.assignment.protocol == DigitalProtocol.spi;
  // Every UART and CAN frame is independent; idle time between frames is
  // normal and is not a missing element in the decoded timeline.
  final bool isUart = decode.assignment.protocol == DigitalProtocol.uart;
  final bool isCan =
      decode.assignment.protocol == DigitalProtocol.can ||
      decode.assignment.protocol == DigitalProtocol.canFd;
  if (!isUart && !isCan && items.length >= 2) {
    final durations = <double>[
      for (final item in items)
        if (item.durationSeconds.isFinite && item.durationSeconds > 0)
          item.durationSeconds,
    ]..sort();
    if (durations.isNotEmpty) {
      final median = durations[durations.length ~/ 2];
      var gapCount = 0;
      var missing = 0;
      double largestGap = 0;
      double largestGapAt = 0;
      for (var index = 1; index < items.length; index++) {
        // Idle bus time between two I2C transfers is not a missing element.
        if (isI2c &&
            items[index].metadata['transaction'] !=
                items[index - 1].metadata['transaction']) {
          continue;
        }
        // The same holds for the idle time between two SPI chip-select frames.
        if (isSpi &&
            items[index].metadata['transfer'] !=
                items[index - 1].metadata['transfer']) {
          continue;
        }
        final gap = items[index].startSeconds - items[index - 1].endSeconds;
        if (gap <= median * 0.5) continue;
        gapCount++;
        final estimate = (gap / median).round();
        if (estimate > 0) missing += estimate;
        if (gap > largestGap) {
          largestGap = gap;
          largestGapAt = items[index - 1].endSeconds;
        }
      }
      if (gapCount > 0) {
        addIfNew(
          '$gapCount gap(s) in the decoded timeline, about $missing missing '
          'element(s); largest gap ${DigitalReport._fmtTime(largestGap)} at '
          '${DigitalReport._fmtTime(largestGapAt)}.',
        );
      }
    }
  }

  if (decode.assignment.protocol == DigitalProtocol.i2s &&
      I2sSlotMode.fromName(decode.assignment.settings['slotMode']) ==
          I2sSlotMode.both) {
    final slots = <String>[
      for (final item in items) item.metadata['slot']?.toString() ?? '',
    ];
    if (slots.every((slot) => slot == 'left' || slot == 'right')) {
      var breaks = 0;
      for (var index = 1; index < slots.length; index++) {
        if (slots[index] == slots[index - 1]) breaks++;
      }
      if (breaks > 0) {
        addIfNew(
          '$breaks slot-sequence break(s): consecutive decoded elements '
          'carry the same L/R slot.',
        );
      }
    }
  }

  if (autoDetect && detection != null) {
    for (final warning in detection.warnings) {
      addIfNew(warning);
    }
    if (detection.confidence < 0.6) {
      addIfNew(
        'Low detection confidence '
        '(${(detection.confidence * 100).toStringAsFixed(1)} %).',
      );
    }
  }

  return List<String>.unmodifiable(deviations);
}
