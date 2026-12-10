// ignore_for_file: avoid_print

// Diagnostic for the ISO CAN FD CRC interpretation.
//
// Usage:
//   dart run tool/can_fd_crc_diagnostic.dart --demo
//   dart run tool/can_fd_crc_diagnostic.dart frame.json
//
// frame.json:
// {
//   "crcType": 17,                       // 15, 17 or 21
//   "physicalBits": [0, 1, ...],         // SOF..end of data, dynamic stuff included
//   "logicalBits": [0, 1, ...],          // optional, destuffed SOF..end of data
//   "stuffCountBits": [1, 1, 0, 0],      // optional, 3 Gray bits + parity
//   "expectedCrc": 1725,                 // optional
//   "description": "PCAN trace ..."      // optional
// }
//
// The tool tries the start value, stuff-bit, stuff-count, bit-order and final
// XOR variants and prints every combination that matches the expected CRC.
import 'dart:convert';
import 'dart:io';

import 'package:sdsremote/src/digital/protocols/can_crc.dart';

void main(List<String> arguments) {
  if (arguments.isEmpty || arguments.first == '--demo') {
    _runDemo();
    return;
  }
  final File file = File(arguments.first);
  if (!file.existsSync()) {
    stderr.writeln('File not found: ${file.path}');
    exitCode = 2;
    return;
  }
  final Object? decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map) {
    stderr.writeln('The frame description must be a JSON object.');
    exitCode = 2;
    return;
  }
  final int crcType = (decoded['crcType'] as num?)?.toInt() ?? 17;
  final CanCrcKind? kind = _kindFor(crcType);
  if (kind == null) {
    stderr.writeln('crcType must be 15, 17 or 21.');
    exitCode = 2;
    return;
  }
  final List<int> physical = _bits(decoded['physicalBits']);
  final List<int> logical = _bits(decoded['logicalBits']);
  final List<int> stuffCount = _bits(decoded['stuffCountBits']);
  final int? expected = (decoded['expectedCrc'] as num?)?.toInt();
  final String description = decoded['description']?.toString() ?? file.path;
  if (physical.isEmpty && logical.isEmpty) {
    stderr.writeln('Provide physicalBits and/or logicalBits.');
    exitCode = 2;
    return;
  }
  print('Frame: $description');
  print('CRC: ${kind.width} bit, expected ${_hex(expected)}');
  final List<_Variant> variants = _variants(
    kind,
    physical,
    logical,
    stuffCount,
  );
  final List<_Variant> matches = <_Variant>[];
  for (final _Variant variant in variants) {
    final int value = variant.parameters.calculate(variant.bits);
    final bool match = expected == null || value == expected;
    if (match) matches.add(variant);
    print(
      '${match ? 'MATCH ' : '      '}'
      '${variant.name.padRight(58)} CRC=${_hex(value)}',
    );
  }
  if (expected == null) {
    print('No expectedCrc given; all variants are shown.');
  } else if (matches.length == 1) {
    print('Unique match: ${matches.single.name}');
  } else if (matches.isEmpty) {
    print('No variant matches. Check the bit dump and the fixed-stuff order.');
  } else {
    print(
      '${matches.length} variants match; more reference frames are needed.',
    );
  }
}

CanCrcKind? _kindFor(int type) => switch (type) {
  15 => CanCrcKind.classic15,
  17 => CanCrcKind.fd17,
  21 => CanCrcKind.fd21,
  _ => null,
};

List<int> _bits(Object? raw) {
  if (raw is! List) return const <int>[];
  return <int>[
    for (final Object? value in raw)
      if (value is num) value.toInt() & 1,
  ];
}

List<_Variant> _variants(
  CanCrcKind kind,
  List<int> physical,
  List<int> logical,
  List<int> stuffCount,
) {
  final List<int> inits = <int>{0, kind.initialValue, kind.mask}.toList();
  final List<_Variant> variants = <_Variant>[];
  final List<(String, List<int>)> bases = <(String, List<int>)>[
    if (physical.isNotEmpty) ('physical', physical),
    if (logical.isNotEmpty) ('logical', logical),
  ];
  for (final (String baseName, List<int> base) in bases) {
    for (final int init in inits) {
      for (final bool withStuffCount in <bool>[false, true]) {
        if (withStuffCount && stuffCount.isEmpty) continue;
        for (final bool reverse in <bool>[false, true]) {
          for (final int xor in <int>[0, kind.mask]) {
            final List<int> bits = <int>[
              ...base,
              if (withStuffCount) ...stuffCount,
            ];
            final String name =
                '$baseName init=${_hex(init)} '
                'stuffCount=$withStuffCount reverse=$reverse '
                'xor=${_hex(xor)}';
            variants.add(
              _Variant(
                name: name,
                bits: bits,
                parameters: CanCrcParameters(
                  width: kind.width,
                  polynomial: kind.polynomial,
                  initialValue: init,
                  finalXor: xor,
                  reverseBits: reverse,
                ),
              ),
            );
          }
        }
      }
    }
  }
  return variants;
}

void _runDemo() {
  // Published Elmue/Oszi-Waveform-Analyzer demo frame: standard FD,
  // ID 0x5AA, BRS=1, DLC=8, eight 0xFF bytes -> CRC-17 0x6BD.
  final logical = <int>[
    0,
    ..._valueBits(0x5AA, 11),
    0,
    0,
    1,
    0,
    1,
    0,
    ..._valueBits(8, 4),
    for (var byte = 0; byte < 8; byte++) ..._valueBits(0xFF, 8),
  ];
  final (List<int> physical, int stuffBits) = _stuff(logical);
  final int gray = canGrayEncode3(stuffBits & 0x7);
  final List<int> stuffCount = <int>[
    ..._valueBits(gray, 3),
    canEvenParity(gray),
  ];
  print('Elmue demo frame: ID 0x5AA, BRS=1, DLC=8, data 8x 0xFF');
  print('Dynamic stuff bits: $stuffBits, stuff count: $stuffCount');
  final List<_Variant> variants = _variants(
    CanCrcKind.fd17,
    physical,
    logical,
    stuffCount,
  );
  for (final _Variant variant in variants) {
    final int value = variant.parameters.calculate(variant.bits);
    final bool match = value == 0x6BD;
    print(
      '${match ? 'MATCH ' : '      '}'
      '${variant.name.padRight(58)} CRC=${_hex(value)}',
    );
  }
  print('Expected CRC-17: 0x6BD');
}

(List<int>, int) _stuff(List<int> logical) {
  final List<int> raw = <int>[];
  var run = 0;
  var last = -1;
  var stuffBits = 0;
  for (var index = 0; index < logical.length; index++) {
    final int bit = logical[index] & 1;
    raw.add(bit);
    if (bit == last) {
      run++;
    } else {
      last = bit;
      run = 1;
    }
    if (run == 5 && index < logical.length - 1) {
      raw.add(1 - bit);
      stuffBits++;
      run = 0;
    }
  }
  if (run == 5) {
    raw.add(1 - (logical.last & 1));
    stuffBits++;
  }
  return (raw, stuffBits);
}

List<int> _valueBits(int value, int count) => <int>[
  for (var bit = count - 1; bit >= 0; bit--) (value >> bit) & 1,
];

String _hex(int? value) =>
    value == null ? 'none' : '0x${value.toRadixString(16).toUpperCase()}';

class _Variant {
  const _Variant({
    required this.name,
    required this.bits,
    required this.parameters,
  });

  final String name;
  final List<int> bits;
  final CanCrcParameters parameters;
}
