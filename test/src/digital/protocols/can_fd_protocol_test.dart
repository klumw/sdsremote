import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_protocol.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

import 'can_fd_test_signals.dart';

ProtocolAssignment _assignment({
  bool differential = true,
  Map<String, Object?> settings = const <String, Object?>{},
}) => ProtocolAssignment(
  protocol: DigitalProtocol.canFd,
  channels: <ProtocolRole, int>{
    ProtocolRole.canBus: 0,
    if (differential) ProtocolRole.canLow: 1,
  },
  settings: <String, Object?>{
    'inputMode': differential ? 'differential' : 'singleEnded',
    'polarity': 'dominantHigh',
    'nominalBitRate': 500000,
    'dataBitRate': 2000000,
    ...settings,
  },
);

void main() {
  test('decodes a standard FD data frame with BRS', () {
    final spec = CanFdFrameSpec(
      identifier: 0x123,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('alternating', 8),
    );
    final capture = canFdDigitalCapture(spec: spec);
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(1), reason: result.warnings.join(' | '));
    final frame = frames.single;
    expect(frame.metadata['identifier'], 0x123);
    expect(frame.metadata['extended'], false);
    expect(frame.metadata['format'], 'fd');
    expect(frame.metadata['brs'], true);
    expect(frame.metadata['dlc'], 8);
    expect(frame.metadata['data'], spec.data);
    expect(frame.metadata['crcType'], 17);
    expect(frame.metadata['crcOk'], true);
  });

  test('decodes a classic standard data frame', () {
    final spec = CanFdFrameSpec(
      identifier: 0x321,
      fd: false,
      dlc: 2,
      data: <int>[0x11, 0x22],
    );
    final capture = canFdDigitalCapture(spec: spec);
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(1), reason: result.warnings.join(' | '));
    final frame = frames.single;
    expect(frame.metadata['identifier'], 0x321);
    expect(frame.metadata['format'], 'classic');
    expect(frame.metadata['data'], <int>[0x11, 0x22]);
    expect(frame.metadata['crcType'], 15);
    expect(frame.metadata['crcOk'], true);
  });

  test('analog Mode A and Mode B agree on a clean FD frame', () {
    final spec = CanFdFrameSpec(
      identifier: 0x2AB,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('alternating', 8),
    );
    final capture = canFdAnalogCapture(spec: spec, riseTimeSeconds: 5e-9);
    final single = const CanFdProtocolDecoder().decode(
      capture,
      const ProtocolAssignment(
        protocol: DigitalProtocol.canFd,
        channels: <ProtocolRole, int>{ProtocolRole.canBus: 16},
        settings: <String, Object?>{
          'inputMode': 'singleEnded',
          'nominalBitRate': 500000,
          'dataBitRate': 2000000,
        },
      ),
    );
    final differential = const CanFdProtocolDecoder().decode(
      capture,
      const ProtocolAssignment(
        protocol: DigitalProtocol.canFd,
        channels: <ProtocolRole, int>{
          ProtocolRole.canBus: 16,
          ProtocolRole.canLow: 17,
        },
        settings: <String, Object?>{
          'inputMode': 'differential',
          'nominalBitRate': 500000,
          'dataBitRate': 2000000,
        },
      ),
    );
    expect(single, isNotNull);
    expect(differential, isNotNull);
    final singleFrames = single!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    final differentialFrames = differential!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(singleFrames, hasLength(1), reason: single.warnings.join(' | '));
    expect(
      differentialFrames,
      hasLength(1),
      reason: differential.warnings.join(' | '),
    );
    final a = singleFrames.single.metadata;
    final b = differentialFrames.single.metadata;
    expect(a['identifier'], b['identifier']);
    expect(a['extended'], b['extended']);
    expect(a['brs'], b['brs']);
    expect(a['dlc'], b['dlc']);
    expect(a['data'], b['data']);
    expect(a['crcOk'], true);
    expect(b['crcOk'], true);
  });

  test('decodes an extended FD frame without BRS', () {
    final spec = CanFdFrameSpec(
      identifier: 0x18DAF110,
      extended: true,
      fd: true,
      brs: false,
      dlc: 12,
      data: canFdPattern('zeros', 24),
    );
    final capture = canFdDigitalCapture(spec: spec);
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(1), reason: result.warnings.join(' | '));
    final frame = frames.single;
    expect(frame.metadata['identifier'], 0x18DAF110);
    expect(frame.metadata['extended'], true);
    expect(frame.metadata['brs'], false);
    expect(frame.metadata['dlc'], 12);
    expect(frame.metadata['dataLength'], 24);
    expect(frame.metadata['crcType'], 21);
    expect(frame.metadata['crcOk'], true);
  });

  test('maps every FD DLC and selects CRC-17 or CRC-21', () {
    for (final bool extended in <bool>[false, true]) {
      for (final bool brs in <bool>[false, true]) {
        for (var dlc = 0; dlc <= 15; dlc++) {
          final int length = canFdDataLengthForDlc(dlc, fd: true);
          final spec = CanFdFrameSpec(
            identifier: extended ? 0x18DAF110 : 0x123,
            extended: extended,
            fd: true,
            brs: brs,
            dlc: dlc,
            data: canFdPattern('alternating', length),
          );
          final capture = canFdDigitalCapture(spec: spec);
          final result = const CanFdProtocolDecoder().decode(
            capture,
            _assignment(),
          );
          expect(result, isNotNull);
          final frames = result!.items
              .where((item) => item.metadata['kind'] == 'frame')
              .toList();
          expect(
            frames,
            hasLength(1),
            reason:
                'ext=$extended brs=$brs dlc=$dlc: '
                '${result.warnings.join(' | ')}',
          );
          final metadata = frames.single.metadata;
          expect(metadata['dataLength'], length);
          expect(metadata['dlc'], dlc);
          expect(metadata['crcType'], length <= 16 ? 17 : 21);
          expect(metadata['data'], spec.data);
          expect(metadata['crcOk'], true);
        }
      }
    }
  });

  test('maps every classic DLC and clamps above eight bytes', () {
    for (final bool extended in <bool>[false, true]) {
      for (var dlc = 0; dlc <= 15; dlc++) {
        final int length = canFdDataLengthForDlc(dlc, fd: false);
        final spec = CanFdFrameSpec(
          identifier: extended ? 0x18DAF110 : 0x123,
          extended: extended,
          fd: false,
          dlc: dlc,
          data: canFdPattern('ones', length),
        );
        final stream = buildCanFdBitStream(
          spec: spec,
          nominalBitRate: 500000,
          dataBitRate: 2000000,
          nominalSamplePoint: 0.8,
          dataSamplePoint: 0.75,
        );
        final capture = canFdDigitalCapture(spec: spec);
        final result = const CanFdProtocolDecoder().decode(
          capture,
          _assignment(),
        );
        final frames = result!.items
            .where((item) => item.metadata['kind'] == 'frame')
            .toList();
        expect(
          frames,
          hasLength(1),
          reason: 'ext=$extended dlc=$dlc: ${result.warnings.join(' | ')}',
        );
        final metadata = frames.single.metadata;
        expect(metadata['dataLength'], length);
        expect(metadata['dlc'], dlc);
        expect(metadata['crcType'], 15);
        expect(
          metadata['crcOk'],
          true,
          reason:
              'ext=$extended dlc=$dlc data=${metadata['data']} '
              'rx=${metadata['crcReceived']} calc=${metadata['crcCalculated']} '
              'errors=${metadata['errors']} gen=${stream.crcValue}',
        );
      }
    }
  });

  test('reports injected frame errors and keeps the frame identifiable', () {
    final cases = <(String, CanFdFrameSpec, String)>[
      (
        'dynamic stuff error',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('zeros', 8),
          stuffError: true,
        ),
        'stuff',
      ),
      (
        'fixed stuff error',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('zeros', 8),
          fixedStuffError: true,
        ),
        'stuff',
      ),
      (
        'CRC error',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('alternating', 8),
          crcError: true,
        ),
        'crc',
      ),
      (
        'stuff count error',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('ones', 8),
          stuffCountError: true,
        ),
        'stuffCount',
      ),
      (
        'stuff count parity error',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('ones', 8),
          stuffCountParityError: true,
        ),
        'stuffCountParity',
      ),
      (
        'recessive RRS',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('zeros', 8),
          rrsRecessive: true,
        ),
        'form',
      ),
      (
        'recessive res',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('zeros', 8),
          resRecessive: true,
        ),
        'form',
      ),
      (
        'dominant CRC delimiter',
        CanFdFrameSpec(
          identifier: 0x123,
          fd: true,
          brs: true,
          dlc: 8,
          data: canFdPattern('zeros', 8),
          dominantCrcDelimiter: true,
        ),
        'form',
      ),
    ];
    for (final (String name, CanFdFrameSpec spec, String expected) in cases) {
      final capture = canFdDigitalCapture(spec: spec);
      final result = const CanFdProtocolDecoder().decode(
        capture,
        _assignment(),
      );
      expect(result, isNotNull, reason: name);
      final frames = result!.items
          .where((item) => item.metadata['kind'] == 'frame')
          .toList();
      expect(frames, hasLength(1), reason: '$name: ${result.warnings}');
      final errors = frames.single.metadata['errors'] as List<String>;
      expect(errors, contains(expected), reason: name);
    }
  });

  test('decodes multiple mixed classic and FD frames', () {
    final specs = <CanFdFrameSpec>[
      CanFdFrameSpec(
        identifier: 0x100,
        fd: false,
        dlc: 2,
        data: <int>[0x01, 0x02],
      ),
      CanFdFrameSpec(
        identifier: 0x200,
        fd: true,
        brs: true,
        dlc: 8,
        data: canFdPattern('alternating', 8),
      ),
      CanFdFrameSpec(
        identifier: 0x18DAF110,
        extended: true,
        fd: true,
        brs: false,
        dlc: 12,
        data: canFdPattern('zeros', 24),
      ),
    ];
    final capture = canFdDigitalSequenceCapture(specs: specs);
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(3), reason: result.warnings.join(' | '));
    expect(frames.map((item) => item.metadata['identifier']), <int>[
      0x100,
      0x200,
      0x18DAF110,
    ]);
    expect(frames.every((item) => item.metadata['crcOk'] == true), isTrue);
  });

  test('resynchronizes after an errored frame and decodes the next one', () {
    final specs = <CanFdFrameSpec>[
      CanFdFrameSpec(
        identifier: 0x111,
        fd: true,
        brs: true,
        dlc: 8,
        data: canFdPattern('zeros', 8),
        stuffError: true,
      ),
      CanFdFrameSpec(
        identifier: 0x222,
        fd: true,
        brs: true,
        dlc: 8,
        data: canFdPattern('alternating', 8),
      ),
    ];
    final capture = canFdDigitalSequenceCapture(specs: specs);
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final good = result!.items.where(
      (item) =>
          item.metadata['kind'] == 'frame' &&
          item.metadata['identifier'] == 0x222 &&
          item.metadata['crcOk'] == true,
    );
    expect(good, hasLength(1), reason: result.warnings.join(' | '));
  });

  test('marks a frame cut by the record end as incomplete', () {
    final spec = CanFdFrameSpec(
      identifier: 0x123,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('zeros', 8),
    );
    final capture = canFdDigitalSequenceCapture(
      specs: <CanFdFrameSpec>[spec],
      trailingIdleBits: 0,
      dropLastFrameBits: 10,
    );
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(1), reason: result.warnings.join(' | '));
    expect(frames.single.metadata['status'], 'incomplete');
    final errors = frames.single.metadata['errors'] as List<String>;
    expect(errors, contains('incompleteEnd'));
  });

  test('starts no frame when the record begins inside a frame', () {
    final spec = CanFdFrameSpec(
      identifier: 0x123,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('zeros', 8),
    );
    final capture = canFdDigitalSequenceCapture(
      specs: <CanFdFrameSpec>[spec],
      leadingIdleBits: 0,
    );
    final result = const CanFdProtocolDecoder().decode(capture, _assignment());
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, isEmpty);
  });

  test('decodes a noisy Mode A analog frame with skew and offset', () {
    final spec = CanFdFrameSpec(
      identifier: 0x321,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('alternating', 8),
    );
    final capture = canFdAnalogCapture(
      spec: spec,
      riseTimeSeconds: 10e-9,
      noiseVolts: 0.04,
      commonModeOffsetVolts: 0.3,
      jitterSeconds: 2e-9,
      skewSeconds: 3e-9,
    );
    final result = const CanFdProtocolDecoder().decode(
      capture,
      const ProtocolAssignment(
        protocol: DigitalProtocol.canFd,
        channels: <ProtocolRole, int>{ProtocolRole.canBus: 16},
        settings: <String, Object?>{
          'inputMode': 'singleEnded',
          'nominalBitRate': 500000,
          'dataBitRate': 2000000,
        },
      ),
    );
    expect(result, isNotNull);
    final frames = result!.items
        .where((item) => item.metadata['kind'] == 'frame')
        .toList();
    expect(frames, hasLength(1), reason: result.warnings.join(' | '));
    expect(frames.single.metadata['crcOk'], true);
  });
}
