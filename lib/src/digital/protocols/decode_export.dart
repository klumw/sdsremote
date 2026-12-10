/// File-ready exports of decoded protocol elements.
///
/// Three text formats are provided: a comma-separated table, a grouped hex
/// dump and a tab-separated state table. All formats keep the timestamp of
/// every element and the protocol-specific frame fields from the element
/// metadata.
library;

import '../digital_models.dart';
import 'protocol_models.dart';

/// Export format of the decode table.
enum DecodeExportFormat {
  csv('csv', 'CSV'),
  hexDump('txt', 'Hex dump'),
  stateTable('tsv', 'State table');

  const DecodeExportFormat(this.extension, this.label);

  final String extension;
  final String label;
}

/// Builds a CSV table of the decoded elements.
///
/// [itemIndices] restricts the export to search hits; null exports all
/// elements. One row is written per element.
String buildDecodeCsv(ProtocolDecodeResult decode, {List<int>? itemIndices}) {
  final selected = _selectedItems(decode, itemIndices);
  final buffer = StringBuffer()
    ..writeln(
      'Item,Start (s),End (s),Duration (s),Protocol,Channel,Role,Label,'
      'Value,Hex,Bits,Kind,Line,Slot,Ack,Read,Extended,Remote,CrcOk,'
      'Transaction,Transfer,Frame,Details',
    );
  for (final entry in selected) {
    final item = entry.$2;
    buffer.writeln(
      <String>[
        '${entry.$1 + 1}',
        _number(item.startSeconds),
        _number(item.endSeconds),
        _number(item.durationSeconds),
        item.protocol.label,
        digitalChannelName(item.channel),
        item.role.label,
        _csv(item.label),
        item.value?.toString() ?? '',
        item.value == null ? '' : '0x${item.value!.toRadixString(16)}',
        item.bitCount?.toString() ?? '',
        _csv(_metadataText(item, 'kind')),
        _csv(_metadataText(item, 'line')),
        _csv(_metadataText(item, 'slot')),
        _csv(_metadataText(item, 'ack')),
        _csv(_metadataText(item, 'read')),
        _csv(_metadataText(item, 'extended')),
        _csv(_metadataText(item, 'remote')),
        _csv(_metadataText(item, 'crcOk')),
        _csv(_metadataText(item, 'transaction')),
        _csv(_metadataText(item, 'transfer')),
        _csv(_metadataText(item, 'frameIndex')),
        _csv(_details(item)),
      ].join(','),
    );
  }
  return buffer.toString();
}

/// Builds a tab-separated state table with one row per decoded element.
String buildDecodeStateTable(
  ProtocolDecodeResult decode, {
  List<int>? itemIndices,
}) {
  final selected = _selectedItems(decode, itemIndices);
  final buffer = StringBuffer()
    ..writeln(
      '#\tStart (s)\tEnd (s)\tDuration (s)\tProtocol\tChannel\tRole\tLabel\t'
      'Value\tHex\tBits\tDetails',
    );
  for (final entry in selected) {
    final item = entry.$2;
    buffer.writeln(
      <String>[
        '${entry.$1 + 1}',
        _number(item.startSeconds),
        _number(item.endSeconds),
        _number(item.durationSeconds),
        item.protocol.label,
        digitalChannelName(item.channel),
        item.role.label,
        _tsv(item.label),
        item.value?.toString() ?? '',
        item.value == null ? '' : '0x${item.value!.toRadixString(16)}',
        item.bitCount?.toString() ?? '',
        _tsv(_details(item)),
      ].join('\t'),
    );
  }
  return buffer.toString();
}

/// Builds a grouped hex dump of the decoded elements.
///
/// Elements that belong to the same transfer or transaction share one line;
/// UART bytes without such a field are grouped in rows of 16. A CAN element
/// prints its payload list. Every line starts with the element number,
/// absolute start/end times, the hex bytes and the printable ASCII.
String buildDecodeHexDump(
  ProtocolDecodeResult decode, {
  List<int>? itemIndices,
}) {
  final selected = _selectedItems(decode, itemIndices);
  final buffer = StringBuffer()
    ..writeln(
      '# ${decode.assignment.protocol.label} decode, '
      '${selected.length} elements',
    );
  if (selected.isEmpty) return buffer.toString();

  var group = <(int, DecodedItem)>[];
  Object? groupKey;
  var lineNumber = 0;

  void flush() {
    if (group.isEmpty) return;
    lineNumber++;
    final firstIndex = group.first.$1;
    final first = group.first.$2;
    final start = first.startSeconds;
    final end = group
        .map((entry) => entry.$2.endSeconds)
        .reduce((a, b) => a > b ? a : b);
    final bytes = <int>[];
    for (final entry in group) {
      final item = entry.$2;
      final data = item.metadata['data'];
      if (data is List) {
        for (final byte in data) {
          if (byte is int) bytes.add(byte & 0xFF);
        }
        continue;
      }
      final value = item.value;
      if (value == null) continue;
      final width = ((item.bitCount ?? 8) + 7) ~/ 8;
      for (var shift = (width.clamp(1, 8) - 1) * 8; shift >= 0; shift -= 8) {
        bytes.add((value >> shift) & 0xFF);
      }
    }
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    final ascii = String.fromCharCodes(
      bytes.map((byte) => byte >= 0x20 && byte <= 0x7E ? byte : 0x2E),
    );
    final label = _text(first.label);
    final details = _details(first);
    buffer.writeln(
      '#${lineNumber.toString().padLeft(4, '0')}  '
      'start=${_number(start)}s  end=${_number(end)}s  '
      '${hex.isEmpty ? '' : 'hex=$hex  '}'
      '${ascii.isEmpty ? '' : 'ascii=|$ascii|  '}'
      'label=$label'
      '${details.isEmpty ? '' : '  fields=$details'}  '
      'elements=${group.length} first=${firstIndex + 1}',
    );
    group = <(int, DecodedItem)>[];
  }

  for (final entry in selected) {
    final item = entry.$2;
    final data = item.metadata['data'];
    if (data is List) {
      flush();
      group = <(int, DecodedItem)>[entry];
      flush();
      groupKey = null;
      continue;
    }
    final key =
        item.metadata['transaction'] ??
        item.metadata['transfer'] ??
        item.metadata['frameIndex'];
    if (key != null && key == groupKey) {
      group.add(entry);
      continue;
    }
    if (key == null && groupKey == null && group.length < 16) {
      group.add(entry);
      continue;
    }
    flush();
    groupKey = key;
    group.add(entry);
  }
  flush();
  return buffer.toString();
}

List<(int, DecodedItem)> _selectedItems(
  ProtocolDecodeResult decode,
  List<int>? itemIndices,
) {
  if (itemIndices == null) {
    return <(int, DecodedItem)>[
      for (var index = 0; index < decode.items.length; index++)
        (index, decode.items[index]),
    ];
  }
  final selected = <(int, DecodedItem)>[];
  for (final index in itemIndices) {
    if (index >= 0 && index < decode.items.length) {
      selected.add((index, decode.items[index]));
    }
  }
  return selected;
}

String _details(DecodedItem item) {
  final parts = <String>[];
  for (final entry in item.metadata.entries) {
    if (_isSampleIndexKey(entry.key)) continue;
    parts.add('${entry.key}=${entry.value}');
  }
  return parts.join('; ');
}

String _metadataText(DecodedItem item, String key) {
  final value = item.metadata[key];
  if (value == null) return '';
  return '$value';
}

bool _isSampleIndexKey(String key) =>
    key == 'firstBitSample' ||
    key == 'lastBitSample' ||
    key == 'ackSample' ||
    key == 'fieldRanges';

String _number(double value) => value.isFinite ? value.toStringAsFixed(9) : '';

String _csv(String value) {
  if (!value.contains(',') &&
      !value.contains('"') &&
      !value.contains('\n') &&
      !value.contains('\r')) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}

String _tsv(String value) =>
    value.replaceAll('\t', ' ').replaceAll('\r', ' ').replaceAll('\n', ' ');

String _text(String value) =>
    value.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
