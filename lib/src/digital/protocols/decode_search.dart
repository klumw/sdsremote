/// Text search over decoded protocol elements.
///
/// The search is deliberately protocol-agnostic: every term must occur in the
/// element's label, numeric/hex value, printable ASCII rendering or metadata.
/// This lets the same field find an I2C address, a UART character, an SPI word,
/// a CAN identifier or a frame field without a protocol-specific query syntax.
library;

import 'protocol_models.dart';

/// One search over a decode result.
class DecodeSearchResult {
  const DecodeSearchResult({
    required this.query,
    required this.indices,
    required this.items,
  });

  final String query;

  /// Indices into [ProtocolDecodeResult.items].
  final List<int> indices;

  /// Matching elements, in decode order.
  final List<DecodedItem> items;

  int get count => indices.length;

  bool get isEmpty => indices.isEmpty;

  bool get isNotEmpty => indices.isNotEmpty;
}

/// Returns the elements of [decode] that match every whitespace-separated
/// term in [query]. An empty query matches nothing.
DecodeSearchResult searchDecodedItems(
  ProtocolDecodeResult decode,
  String query,
) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList();
  if (terms.isEmpty) {
    return DecodeSearchResult(
      query: query,
      indices: const <int>[],
      items: const <DecodedItem>[],
    );
  }

  final indices = <int>[];
  final items = <DecodedItem>[];
  for (var index = 0; index < decode.items.length; index++) {
    final item = decode.items[index];
    final haystack = decodeItemSearchText(item).toLowerCase();
    if (terms.every(haystack.contains)) {
      indices.add(index);
      items.add(item);
    }
  }
  return DecodeSearchResult(query: query, indices: indices, items: items);
}

/// Searchable text of one decoded element.
String decodeItemSearchText(DecodedItem item) {
  final buffer = StringBuffer(item.label);
  final value = item.value;
  if (value != null) {
    buffer
      ..write(' ')
      ..write(value)
      ..write(' 0x')
      ..write(value.toRadixString(16));
    final ascii = _printableAscii(value, item.bitCount ?? 8);
    if (ascii.isNotEmpty) {
      buffer
        ..write(' ')
        ..write(ascii);
    }
  }
  for (final entry in item.metadata.entries) {
    if (_isSampleIndexKey(entry.key)) continue;
    final metadataValue = entry.value;
    buffer
      ..write(' ')
      ..write(entry.key)
      ..write('=')
      ..write(metadataValue);
    if (metadataValue is List) {
      for (final element in metadataValue) {
        buffer
          ..write(' ')
          ..write(element)
          ..write(' 0x')
          ..write(element is int ? element.toRadixString(16) : element);
      }
    }
  }
  return buffer.toString();
}

/// Printable characters of [value] for the given bit width.
///
/// UART data and CAN payloads then match a short text query such as `OK`.
String _printableAscii(int value, int bitCount) {
  final width = ((bitCount + 7) ~/ 8).clamp(1, 8);
  final bytes = <int>[];
  for (var shift = (width - 1) * 8; shift >= 0; shift -= 8) {
    final byte = (value >> shift) & 0xFF;
    if (byte >= 0x20 && byte <= 0x7E) bytes.add(byte);
  }
  return String.fromCharCodes(bytes);
}

bool _isSampleIndexKey(String key) =>
    key == 'firstBitSample' ||
    key == 'lastBitSample' ||
    key == 'ackSample' ||
    key == 'fieldRanges';
