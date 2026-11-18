import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/fy6900_protocol.dart';
import 'package:sdsremote/src/signal_generator/jds6600_protocol.dart';
import 'package:sdsremote/src/signal_generator/models.dart';

void main() {
  group('FY6900 arbitrary waveform codec', () {
    test('maps slots to the documented channel indices', () {
      expect(Fy6900Protocol.arbitraryIndexForSlot(1, 1), 36);
      expect(Fy6900Protocol.arbitraryIndexForSlot(1, 64), 99);
      expect(Fy6900Protocol.arbitraryIndexForSlot(2, 1), 35);
      expect(Fy6900Protocol.arbitraryIndexForSlot(2, 64), 98);
    });

    test('rejects out-of-range slots', () {
      expect(
        () => Fy6900Protocol.arbitraryIndexForSlot(1, 0),
        throwsA(isA<Jds6600RangeException>()),
      );
      expect(
        () => Fy6900Protocol.arbitraryIndexForSlot(1, 65),
        throwsA(isA<Jds6600RangeException>()),
      );
    });

    test('decodes slots only inside the documented ranges', () {
      expect(Fy6900Protocol.arbitrarySlotForIndex(1, 36), 1);
      expect(Fy6900Protocol.arbitrarySlotForIndex(1, 99), 64);
      expect(Fy6900Protocol.arbitrarySlotForIndex(2, 35), 1);
      expect(Fy6900Protocol.arbitrarySlotForIndex(2, 98), 64);
      expect(Fy6900Protocol.arbitrarySlotForIndex(1, 35), isNull);
      expect(Fy6900Protocol.arbitrarySlotForIndex(1, 100), isNull);
    });

    test('builds the upload header', () {
      expect(Fy6900Protocol.encodeArbitraryHeader(1), 'DDS_WAVE01\n');
      expect(Fy6900Protocol.encodeArbitraryHeader(64), 'DDS_WAVE64\n');
    });

    test('encodes 14-bit little-endian samples', () {
      final samples = List<double>.filled(8192, 0);
      final payload = Fy6900Protocol.encodeArbitraryPayload(samples);
      expect(payload.length, 16384);
      expect(payload[0], 0x00);
      expect(payload[1], 0x20);

      final minimum = Fy6900Protocol.encodeArbitraryPayload(
        List<double>.filled(8192, -1),
      );
      expect(minimum[0], 0x00);
      expect(minimum[1], 0x00);

      final maximum = Fy6900Protocol.encodeArbitraryPayload(
        List<double>.filled(8192, 1),
      );
      expect(maximum[0], 0xFF);
      expect(maximum[1], 0x3F);
    });

    test('rejects a wrong sample count', () {
      expect(
        () => Fy6900Protocol.encodeArbitraryPayload(const [0, 0]),
        throwsA(isA<Jds6600RangeException>()),
      );
    });

    test('requires a slot when selecting ARB through the shared API', () {
      expect(
        () => Fy6900Protocol.waveformIndex(1, Jds6600Waveform.arbitrary),
        throwsA(isA<Jds6600RangeException>()),
      );
      expect(
        Fy6900Protocol.waveformIndex(
          1,
          Jds6600Waveform.arbitrary,
          arbitrarySlot: 2,
        ),
        37,
      );
    });
  });

  group('JDS6600 arbitrary waveform codec', () {
    test('maps slots to registers 101..160', () {
      expect(Jds6600Protocol.arbitraryRegisterValue(1), 101);
      expect(Jds6600Protocol.arbitraryRegisterValue(60), 160);
      expect(Jds6600Protocol.arbitrarySlotForRegister(101), 1);
      expect(Jds6600Protocol.arbitrarySlotForRegister(160), 60);
      expect(Jds6600Protocol.arbitrarySlotForRegister(100), isNull);
      expect(Jds6600Protocol.arbitrarySlotForRegister(161), isNull);
    });

    test('rejects out-of-range slots', () {
      expect(
        () => Jds6600Protocol.arbitraryRegisterValue(0),
        throwsA(isA<Jds6600RangeException>()),
      );
      expect(
        () => Jds6600Protocol.arbitraryRegisterValue(61),
        throwsA(isA<Jds6600RangeException>()),
      );
    });

    test('encodes the upload command and sample range', () {
      final command = Jds6600Protocol.encodeArbitraryUpload(
        2,
        List<double>.filled(2048, 0),
      );
      expect(command.startsWith(':a02=2048,2048,'), isTrue);
      expect(command.endsWith('.\n'), isTrue);
      final payload = command.substring(':a02='.length, command.length - 2);
      final values = payload.split(',');
      expect(values.length, 2048);
      expect(values.toSet(), {'2048'});

      final maximum = Jds6600Protocol.encodeArbitraryUpload(
        60,
        List<double>.filled(2048, 1),
      );
      expect(maximum.startsWith(':a60=4095,4095,'), isTrue);

      final minimum = Jds6600Protocol.encodeArbitraryUpload(
        1,
        List<double>.filled(2048, -1),
      );
      expect(minimum.startsWith(':a01=0,0,'), isTrue);
    });

    test('rejects a wrong sample count', () {
      expect(
        () => Jds6600Protocol.encodeArbitraryUpload(1, const [0]),
        throwsA(isA<Jds6600RangeException>()),
      );
    });

    test('requires a slot when encoding ARB', () {
      expect(
        () => Jds6600Protocol.encodeWaveform(Jds6600Waveform.arbitrary),
        throwsA(isA<Jds6600RangeException>()),
      );
      expect(
        Jds6600Protocol.encodeWaveform(
          Jds6600Waveform.arbitrary,
          arbitrarySlot: 5,
        ),
        '105',
      );
    });
  });
}
