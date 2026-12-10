import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_fd_protocol.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

import 'can_fd_golden.dart';

void main() {
  final List<CanFdGoldenCase> cases = loadCanFdGoldenCases();

  test(
    'decodes real CAN FD reference captures',
    () {
      for (final CanFdGoldenCase golden in cases) {
        final ProtocolDecodeResult? result = const CanFdProtocolDecoder()
            .decode(golden.capture, golden.assignment);
        expect(result, isNotNull, reason: golden.name);
        final frames = result!.items
            .where((item) => item.metadata['kind'] == 'frame')
            .toList();
        expect(
          frames,
          hasLength(golden.expectedFrames.length),
          reason: '${golden.name}: ${result.warnings.join(' | ')}',
        );
        for (var index = 0; index < frames.length; index++) {
          final Map<String, Object?> actual = frames[index].metadata;
          final Map<String, dynamic> expected = golden.expectedFrames[index];
          final String where = '${golden.name} frame $index';
          expect(actual['format'], expected['format'], reason: '$where format');
          expect(
            actual['identifier'],
            expected['identifier'],
            reason: '$where identifier',
          );
          expect(
            actual['extended'],
            expected['extended'] ?? false,
            reason: '$where extended',
          );
          if (expected.containsKey('brs')) {
            expect(actual['brs'], expected['brs'], reason: '$where brs');
          }
          if (expected.containsKey('esi')) {
            expect(actual['esi'], expected['esi'], reason: '$where esi');
          }
          if (expected.containsKey('dlc')) {
            expect(actual['dlc'], expected['dlc'], reason: '$where dlc');
          }
          if (expected.containsKey('data')) {
            expect(actual['data'], expected['data'], reason: '$where data');
          }
          if (expected.containsKey('crcType')) {
            expect(
              actual['crcType'],
              expected['crcType'],
              reason: '$where crcType',
            );
          }
          if (expected.containsKey('crc')) {
            expect(
              actual['crcReceived'],
              expected['crc'],
              reason: '$where CRC',
            );
          }
          if (expected.containsKey('acked')) {
            expect(actual['acked'], expected['acked'], reason: '$where ACK');
          }
          if (expected.containsKey('stuffCount')) {
            expect(
              actual['stuffCount'],
              expected['stuffCount'],
              reason: '$where stuff count',
            );
          }
        }
      }
    },
    skip: cases.isEmpty
        ? 'No CAN FD reference captures in test/fixtures/can_fd.'
        : false,
  );
}
