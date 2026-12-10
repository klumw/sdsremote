import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_models.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_signal.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_timing.dart';

const double _tn = 1 / 500000;

CanFdEdgeList _edges(
  List<(double, bool)> transitions, {
  bool initialDominant = false,
  double endSeconds = 0.01,
}) => CanFdEdgeList(
  channel: 0,
  edgeTimes: Float64List.fromList(<double>[
    for (final (double time, bool _) in transitions) time,
  ]),
  edgeLevels: Uint8List.fromList(<int>[
    for (final (double _, bool dominant) in transitions) dominant ? 1 : 0,
  ]),
  initialDominant: initialDominant,
  startSeconds: 0,
  endSeconds: endSeconds,
  sampleIntervalSeconds: 1e-9,
  pointCount: (endSeconds / 1e-9).round(),
  fullResolution: true,
  inputMode: CanFdInputMode.singleEnded,
  thresholdHighVolts: 0.5,
  thresholdLowVolts: 0.5,
  hubVolts: 1,
  polarityInverted: false,
  commonModeVolts: null,
  warnings: const <String>[],
  metrics: const <String, Object?>{},
);

CanFdBitClock _clock(CanFdEdgeList edges) => CanFdBitClock(
  edges: edges,
  settings: const CanFdDecoderSettings(
    nominalBitRate: 500000,
    dataBitRate: 2000000,
    nominalSamplePointPercent: 80,
    dataSamplePointPercent: 75,
  ),
);

void main() {
  test('a frame starts only after eleven idle nominal bits', () {
    final start = _clock(
      _edges(<(double, bool)>[(12 * _tn, true)]),
    ).findFrameStart(0);
    expect(start, isNotNull);
    expect(start!.time, closeTo(12 * _tn, 1e-12));
    expect(
      _clock(_edges(<(double, bool)>[(5 * _tn, true)])).findFrameStart(0),
      isNull,
    );
  });

  test('samples at the configured sample point and hard-syncs on an edge', () {
    final reader = _clock(
      _edges(<(double, bool)>[
        (1 * _tn, true),
        (2 * _tn, false),
        (3.25 * _tn, true),
      ]),
    ).readerFor(const CanFdFrameStart(time: 1 * _tn, edgeIndex: 1));
    final bit0 = reader.readBit()!;
    expect(bit0.dominant, true);
    expect(bit0.startSeconds, closeTo(1 * _tn, 1e-12));
    expect(bit0.sampleSeconds, closeTo(1.8 * _tn, 1e-12));
    final bit1 = reader.readBit()!;
    expect(bit1.dominant, false);
    expect(bit1.sampleSeconds, closeTo(2.8 * _tn, 1e-12));
    final bit2 = reader.readBit()!;
    expect(bit2.dominant, true);
    expect(bit2.startSeconds, closeTo(3.25 * _tn, 1e-12));
    expect(bit2.sampleSeconds, closeTo(4.05 * _tn, 1e-12));
  });

  test('BRS and CRC-delimiter switches use the residual bit time', () {
    final reader = _clock(
      _edges(<(double, bool)>[(1 * _tn, true)]),
    ).readerFor(const CanFdFrameStart(time: 1 * _tn, edgeIndex: 1));
    final bit0 = reader.readBit()!;
    expect(bit0.timingDomain, CanFdTimingDomain.nominal);
    reader.switchToDataPhase();
    expect(reader.lastBitEnd, closeTo(3.725e-6, 1e-12));
    final bit1 = reader.readBit()!;
    expect(bit1.startSeconds, closeTo(3.725e-6, 1e-12));
    expect(bit1.sampleSeconds, closeTo(4.1e-6, 1e-12));
    expect(bit1.timingDomain, CanFdTimingDomain.data);
    reader.switchToNominalPhase();
    expect(reader.lastBitEnd, closeTo(bit1.sampleSeconds + 0.4e-6, 1e-12));
  });

  test('an edge exactly at the sample instant belongs to the next bit', () {
    final reader = _clock(
      _edges(<(double, bool)>[
        (1 * _tn, true),
        (1.3 * _tn, false),
        (1.8 * _tn, true),
      ]),
    ).readerFor(const CanFdFrameStart(time: 1 * _tn, edgeIndex: 1));
    final bit0 = reader.readBit()!;
    expect(bit0.dominant, false);
    expect(bit0.sampleSeconds, closeTo(1.8 * _tn, 1e-12));
    final bit1 = reader.readBit()!;
    expect(bit1.startSeconds, closeTo(1.8 * _tn, 1e-12));
    expect(bit1.dominant, true);
  });

  test('finds an edge inside the ACK tolerance window', () {
    final reader = _clock(
      _edges(<(double, bool)>[(1e-3, true)]),
    ).readerFor(const CanFdFrameStart(time: 0, edgeIndex: 1));
    expect(reader.hasEdgeNear(1e-3, windowSeconds: 1e-6), true);
    expect(reader.hasEdgeNear(1e-3 + 2e-6, windowSeconds: 1e-6), false);
  });
}
