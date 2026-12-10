import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_protocol.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

import 'can_fd_test_signals.dart';

ProtocolAssignment _assignment({required bool differential}) =>
    ProtocolAssignment(
      protocol: DigitalProtocol.canFd,
      channels: <ProtocolRole, int>{
        ProtocolRole.canBus: 16,
        if (differential) ProtocolRole.canLow: 17,
      },
      settings: <String, Object?>{
        'inputMode': differential ? 'differential' : 'singleEnded',
        'nominalBitRate': 500000,
        'dataBitRate': 2000000,
      },
    );

void main() {
  test('Mode A and Mode B agree on a clean analog capture', () {
    final spec = CanFdFrameSpec(
      identifier: 0x55,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('alternating', 8),
    );
    final capture = canFdAnalogCapture(spec: spec, riseTimeSeconds: 8e-9);
    final single = const CanFdProtocolDecoder().decode(
      capture,
      _assignment(differential: false),
    );
    final differential = const CanFdProtocolDecoder().decode(
      capture,
      _assignment(differential: true),
    );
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
    expect(
      singleFrames.single.metadata['data'],
      differentialFrames.single.metadata['data'],
    );
    expect(singleFrames.single.metadata['crcOk'], true);
    expect(differentialFrames.single.metadata['crcOk'], true);
  });

  test('warns when the data phase is undersampled', () {
    final spec = CanFdFrameSpec(
      identifier: 0x56,
      fd: true,
      brs: true,
      dlc: 8,
      data: canFdPattern('zeros', 8),
    );
    // Eight samples per nominal bit leave only two samples per 2 Mbit/s data
    // bit; below ten the decoder must warn.
    final capture = canFdAnalogCapture(
      spec: spec,
      samplesPerNominalBit: 8,
      riseTimeSeconds: 0,
    );
    final result = const CanFdProtocolDecoder().decode(
      capture,
      _assignment(differential: false),
    );
    expect(result, isNotNull);
    expect(result!.warnings.join(' '), contains('samples per data bit'));
  });
}
