import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sdsremote/src/digital/digital_converter.dart';
import 'package:sdsremote/src/digital/digital_models.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

/// One real reference capture and its expected frames.
class CanFdGoldenCase {
  const CanFdGoldenCase({
    required this.name,
    required this.capture,
    required this.assignment,
    required this.expectedFrames,
  });

  final String name;
  final DigitalCapture capture;
  final ProtocolAssignment assignment;
  final List<Map<String, dynamic>> expectedFrames;
}

/// Loads all golden cases from `test/fixtures/can_fd/manifest.json`.
///
/// Returns an empty list when the manifest does not exist. A manifest that
/// exists but is malformed throws, so a present-but-broken fixture fails.
List<CanFdGoldenCase> loadCanFdGoldenCases() {
  final Directory root = Directory('test/fixtures/can_fd');
  final File manifest = File('${root.path}/manifest.json');
  if (!manifest.existsSync()) return const <CanFdGoldenCase>[];
  final Object? decoded = jsonDecode(manifest.readAsStringSync());
  if (decoded is! Map || decoded['cases'] is! List) {
    throw const FormatException('CAN FD manifest has no cases array.');
  }
  final cases = <CanFdGoldenCase>[];
  for (final Object? rawCase in decoded['cases'] as List<dynamic>) {
    if (rawCase is! Map) {
      throw const FormatException('Invalid CAN FD manifest case.');
    }
    final String name = rawCase['name']?.toString() ?? '';
    final String capturePath = rawCase['capture']?.toString() ?? '';
    final String expectedPath = rawCase['expected']?.toString() ?? '';
    if (name.isEmpty || capturePath.isEmpty || expectedPath.isEmpty) {
      throw const FormatException('Incomplete CAN FD manifest case.');
    }
    final File captureFile = File('${root.path}/$capturePath');
    final File expectedFile = File('${root.path}/$expectedPath');
    final Object? captureJson = jsonDecode(captureFile.readAsStringSync());
    final Object? expectedJson = jsonDecode(expectedFile.readAsStringSync());
    if (captureJson is! Map || expectedJson is! Map) {
      throw const FormatException('Invalid CAN FD golden JSON.');
    }
    cases.add(
      CanFdGoldenCase(
        name: name,
        capture: _buildCapture(root, captureJson),
        assignment: _buildAssignment(captureJson),
        expectedFrames: <Map<String, dynamic>>[
          for (final Object? frame in (expectedJson['frames'] as List?) ?? [])
            if (frame is Map) Map<String, dynamic>.from(frame),
        ],
      ),
    );
  }
  return cases;
}

ProtocolAssignment _buildAssignment(Map<dynamic, dynamic> json) {
  final ProtocolAssignment? assignment = ProtocolAssignment.tryFromJson(
    json['assignment'],
  );
  if (assignment == null || assignment.protocol != DigitalProtocol.canFd) {
    throw const FormatException(
      'CAN FD golden capture has no canFd assignment.',
    );
  }
  return assignment;
}

DigitalCapture _buildCapture(Directory root, Map<dynamic, dynamic> json) {
  final List<Uint8List?> analog = List<Uint8List?>.filled(4, null);
  final List<double?> analogVdiv = List<double?>.filled(4, null);
  final List<double?> analogVoffset = List<double?>.filled(4, null);
  final List<Uint8List?> digital = List<Uint8List?>.filled(16, null);
  final List<int> pointCounts = List<int>.filled(16, 0);
  final Object? analogList = json['analog'];
  if (analogList is List) {
    for (final Object? entry in analogList) {
      if (entry is! Map) continue;
      final int channel = (entry['channel'] as num?)?.toInt() ?? 0;
      if (channel < 1 || channel > 4) continue;
      analog[channel - 1] = File(
        '${root.path}/${entry['file']}',
      ).readAsBytesSync();
      analogVdiv[channel - 1] = (entry['vdiv'] as num?)?.toDouble();
      analogVoffset[channel - 1] = (entry['voffset'] as num?)?.toDouble();
    }
  }
  final Object? digitalList = json['digital'];
  if (digitalList is List) {
    for (final Object? entry in digitalList) {
      if (entry is! Map) continue;
      final int channel = (entry['channel'] as num?)?.toInt() ?? -1;
      if (channel < 0 || channel > 15) continue;
      final Uint8List payload = File(
        '${root.path}/${entry['file']}',
      ).readAsBytesSync();
      digital[channel] = payload;
      pointCounts[channel] =
          (entry['pointCount'] as num?)?.toInt() ?? payload.length * 8;
    }
  }
  final double sampleRate = (json['sampleRate'] as num?)?.toDouble() ?? 0;
  final double analogSampleRate =
      (json['analogSampleRate'] as num?)?.toDouble() ?? sampleRate;
  final double timebase = (json['timebase'] as num?)?.toDouble() ?? 0;
  final double trdl = (json['trdl'] as num?)?.toDouble() ?? 0;
  final int sparsing = (json['sparsing'] as num?)?.toInt() ?? 1;
  final int recordPoints = <int>[
    for (final int count in pointCounts) count,
    for (final Uint8List? payload in analog) payload?.length ?? 0,
  ].fold<int>(0, (a, b) => a > b ? a : b);
  final DigitalRawData raw = DigitalRawData(
    digitalEnabled: true,
    traceEnabled: List<bool>.filled(16, true),
    timebase: timebase,
    trdl: trdl,
    sampleRate: sampleRate,
    recordPoints: recordPoints,
    sparsing: sparsing,
    packedChannels: digital,
    pointCounts: pointCounts,
    analogPackedChannels: analog,
    analogVdiv: analogVdiv,
    analogVoffset: analogVoffset,
    analogSampleRate: analogSampleRate,
    analogSparsing: sparsing,
    acquiredAt: DateTime.utc(2026, 1, 1),
  );
  final DigitalTimebase timebaseModel = DigitalConverter.buildTimebase(raw);
  final List<DigitalTrace?> traces = List<DigitalTrace?>.of(
    DigitalConverter.buildTraces(raw),
  )..addAll(DigitalConverter.buildAnalogLogicTraces(raw, timebaseModel));
  return DigitalCapture(
    traces: traces,
    timebase: timebaseModel,
    sampleRate: sampleRate,
    analogChannelCount: 4,
    raw: raw,
  );
}
