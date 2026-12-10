import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_models.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_signal.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

import 'can_fd_test_signals.dart';

CanFdFrameSpec _spec() => CanFdFrameSpec(
  identifier: 0x123,
  fd: true,
  brs: true,
  dlc: 8,
  data: canFdPattern('alternating', 8),
);

ProtocolAssignment _assignment({
  int high = 16,
  int? low,
  Map<String, Object?> settings = const <String, Object?>{},
}) => ProtocolAssignment(
  protocol: DigitalProtocol.canFd,
  channels: <ProtocolRole, int>{
    ProtocolRole.canBus: high,
    ProtocolRole.canLow: ?low,
  },
  settings: <String, Object?>{
    'nominalBitRate': 500000,
    'dataBitRate': 2000000,
    ...settings,
  },
);

CanFdSignalResult _read(
  ProtocolAssignment assignment,
  CanFdFrameSpec spec, {
  double noiseVolts = 0,
  double commonModeOffsetVolts = 0,
  double skewSeconds = 0,
  double dominantHighVolts = 3.5,
  double dominantLowVolts = 1.5,
}) {
  final capture = canFdAnalogCapture(
    spec: spec,
    noiseVolts: noiseVolts,
    commonModeOffsetVolts: commonModeOffsetVolts,
    skewSeconds: skewSeconds,
    dominantHighVolts: dominantHighVolts,
    dominantLowVolts: dominantLowVolts,
    riseTimeSeconds: 5e-9,
  );
  return CanFdSignalReader.read(
    capture,
    assignment,
    CanFdDecoderSettings.fromAssignment(assignment),
  );
}

void main() {
  test('derives a single-ended threshold from the two levels', () {
    final result = _read(
      _assignment(
        settings: const <String, Object?>{'inputMode': 'singleEnded'},
      ),
      _spec(),
    );
    expect(result.edges, isNotNull);
    expect(result.edges!.metrics['dominantHigh'], true);
    expect(result.edges!.hubVolts, closeTo(1.0, 0.2));
    final thresholds =
        result.edges!.metrics['thresholds'] as Map<String, Object?>;
    expect(thresholds['centerVolts'] as double, closeTo(3.0, 0.3));
    expect(result.warnings.join(' '), isNot(contains('hub is only')));
  });

  test('honours a manual single-ended threshold', () {
    final result = _read(
      _assignment(
        settings: const <String, Object?>{
          'inputMode': 'singleEnded',
          'thresholdMode': 'manual',
          'singleEndedThresholdVolts': 3.2,
        },
      ),
      _spec(),
    );
    final thresholds =
        result.edges!.metrics['thresholds'] as Map<String, Object?>;
    expect(thresholds['centerVolts'] as double, closeTo(3.2, 0.01));
  });

  test('detects swapped differential inputs', () {
    final result = _read(
      _assignment(
        high: 17,
        low: 16,
        settings: const <String, Object?>{'inputMode': 'differential'},
      ),
      _spec(),
    );
    expect(result.edges, isNotNull);
    expect(result.edges!.metrics['swappedLines'], true);
    expect(result.warnings.join(' '), contains('swapped'));
  });

  test('warns about a common-mode offset and a small hub', () {
    final result = _read(
      _assignment(
        low: 17,
        settings: const <String, Object?>{'inputMode': 'differential'},
      ),
      _spec(),
      commonModeOffsetVolts: 1.5,
      dominantHighVolts: 2.6,
      dominantLowVolts: 2.4,
    );
    final warnings = result.warnings.join(' ');
    expect(warnings, contains('Common-mode'));
    expect(warnings, contains('hub is only'));
  });

  test('applies a nanosecond deskew with interpolation', () {
    final result = _read(
      _assignment(
        low: 17,
        settings: const <String, Object?>{
          'inputMode': 'differential',
          'deskew': 6.0,
          'deskewUnit': 'nanoseconds',
          'interpolateDeskew': true,
        },
      ),
      _spec(),
      skewSeconds: 6e-9,
    );
    expect(result.edges, isNotNull);
    expect(result.edges!.inputMode, CanFdInputMode.differential);
    expect(result.warnings.join(' '), isNot(contains('swapped')));
  });

  test('uses the digital fallback when no analog payload exists', () {
    final capture = canFdDigitalCapture(spec: _spec());
    final assignment = _assignment(
      high: 0,
      low: 1,
      settings: const <String, Object?>{'inputMode': 'differential'},
    );
    final result = CanFdSignalReader.read(
      capture,
      assignment,
      CanFdDecoderSettings.fromAssignment(assignment),
    );
    expect(result.edges, isNotNull);
    expect(result.edges!.metrics['digitalInput'], true);
  });
}
