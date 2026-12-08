import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'measurement_gate.dart';
import 'waveform_measurements.dart';
import 'waveform_models.dart';

/// One completed waveform capture kept in the in-memory history.
///
/// The entry owns the raw transferred bytes, the display-decimated channels,
/// the measurements and the device settings of the capture. The raw data is
/// retained so the capture can be exported as a complete-record CSV later.
class WaveformHistoryEntry {
  const WaveformHistoryEntry({
    required this.id,
    required this.capturedAt,
    required this.raw,
    this.ch1,
    this.ch2,
    this.ch3,
    this.ch4,
    this.measurementsCh1,
    this.measurementsCh2,
    this.measurementsCh3,
    this.measurementsCh4,
    required this.params,
    required this.gate,
    required this.cursorState,
    required this.channelCount,
    this.triggerSourceChannel,
    required this.fullMemory,
  });

  /// Monotonic identifier assigned by [WaveformHistoryController].
  final int id;

  /// Time the capture was started.
  final DateTime capturedAt;

  /// Raw transferred record of the capture.
  final WaveformRawData raw;

  final WaveformData? ch1;
  final WaveformData? ch2;
  final WaveformData? ch3;
  final WaveformData? ch4;

  final WaveformMeasurements? measurementsCh1;
  final WaveformMeasurements? measurementsCh2;
  final WaveformMeasurements? measurementsCh3;
  final WaveformMeasurements? measurementsCh4;

  /// Device settings shown in the axes and measurement cards.
  final DeviceParams params;

  /// Measurement gate that was active when the capture was measured.
  final MeasurementGate gate;

  /// Cursor switches and positions that were active when the capture was
  /// stored. Used in the CSV header of an exported capture.
  final CursorState cursorState;

  /// Analog channel count of the instrument (2 or 4).
  final int channelCount;

  /// Trigger source channel (`'ch1'`…`'ch4'`), when it was read back.
  final String? triggerSourceChannel;

  /// Whether the complete acquisition memory was transferred.
  final bool fullMemory;

  /// Short source description for the history list.
  String get sourceLabel => fullMemory ? 'Full memory' : 'Waveform';

  /// Highest number of transferred points across the acquired channels.
  int get maxTransferredPoints => [
    raw.ch1Raw?.length ?? 0,
    raw.ch2Raw?.length ?? 0,
    raw.ch3Raw?.length ?? 0,
    raw.ch4Raw?.length ?? 0,
  ].fold(0, (a, b) => a > b ? a : b);

  /// 1-based numbers of the channels that carry data.
  List<int> get activeChannels => [
    if (ch1 != null) 1,
    if (ch2 != null) 2,
    if (ch3 != null) 3,
    if (ch4 != null) 4,
  ];

  /// Approximate memory footprint of the entry.
  ///
  /// Raw bytes dominate regular captures; a display point occupies about
  /// two doubles (time and voltage) on 64-bit Dart.
  int get memoryBytes {
    var bytes = 0;
    for (final rawChannel in [raw.ch1Raw, raw.ch2Raw, raw.ch3Raw, raw.ch4Raw]) {
      bytes += rawChannel?.length ?? 0;
    }
    for (final channel in [ch1, ch2, ch3, ch4]) {
      bytes += (channel?.points.length ?? 0) * 16;
    }
    return bytes;
  }

  /// Raw bytes of one 1-based channel, or null when it was not acquired.
  Uint8List? rawForChannel(int channel) => switch (channel) {
    1 => raw.ch1Raw,
    2 => raw.ch2Raw,
    3 => raw.ch3Raw,
    4 => raw.ch4Raw,
    _ => null,
  };

  /// Measurements of one channel (`'ch1'` … `'ch4'`), or null.
  WaveformMeasurements? measurementForChannel(String channel) =>
      switch (channel) {
        'ch1' => measurementsCh1,
        'ch2' => measurementsCh2,
        'ch3' => measurementsCh3,
        'ch4' => measurementsCh4,
        _ => null,
      };
}

/// Bounded in-memory history of completed waveform captures.
///
/// The newest capture is at index 0. When the entry count or the memory
/// budget is exceeded, the oldest captures are dropped first; the newest
/// capture is always kept, even when it alone exceeds the budget.
class WaveformHistoryController extends ChangeNotifier {
  WaveformHistoryController({
    this.maxEntries = 20,
    this.maxBytes = 96 * 1024 * 1024,
  }) : assert(maxEntries > 0, 'The history needs at least one entry slot'),
       assert(maxBytes > 0, 'The history needs a positive memory budget');

  /// Maximum number of captures kept in memory.
  final int maxEntries;

  /// Soft memory budget for the kept captures in bytes.
  final int maxBytes;

  final List<WaveformHistoryEntry> _entries = <WaveformHistoryEntry>[];
  int _nextId = 1;
  int? _lastAddedId;

  /// Id of the most recently stored capture, or null before the first add.
  ///
  /// The history listener uses it to distinguish a new live capture from a
  /// removal while playback is active.
  int? get lastAddedId => _lastAddedId;

  /// Captures, newest first.
  List<WaveformHistoryEntry> get entries =>
      UnmodifiableListView<WaveformHistoryEntry>(_entries);

  int get count => _entries.length;

  bool get isEmpty => _entries.isEmpty;

  /// Sum of the approximate entry sizes.
  int get totalBytes =>
      _entries.fold(0, (sum, entry) => sum + entry.memoryBytes);

  WaveformHistoryEntry? get newest => _entries.isEmpty ? null : _entries.first;

  WaveformHistoryEntry? entryById(int id) {
    for (final entry in _entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Index of the entry in [entries], or -1 when it is not stored.
  int indexOf(int id) {
    for (var index = 0; index < _entries.length; index++) {
      if (_entries[index].id == id) return index;
    }
    return -1;
  }

  /// Stores one completed capture and returns the created entry.
  WaveformHistoryEntry add({
    required DateTime capturedAt,
    required WaveformRawData raw,
    WaveformData? ch1,
    WaveformData? ch2,
    WaveformData? ch3,
    WaveformData? ch4,
    WaveformMeasurements? measurementsCh1,
    WaveformMeasurements? measurementsCh2,
    WaveformMeasurements? measurementsCh3,
    WaveformMeasurements? measurementsCh4,
    required DeviceParams params,
    required MeasurementGate gate,
    required CursorState cursorState,
    required int channelCount,
    String? triggerSourceChannel,
    required bool fullMemory,
  }) {
    final entry = WaveformHistoryEntry(
      id: _nextId++,
      capturedAt: capturedAt,
      raw: raw,
      ch1: ch1,
      ch2: ch2,
      ch3: ch3,
      ch4: ch4,
      measurementsCh1: measurementsCh1,
      measurementsCh2: measurementsCh2,
      measurementsCh3: measurementsCh3,
      measurementsCh4: measurementsCh4,
      params: params,
      gate: gate,
      cursorState: cursorState,
      channelCount: channelCount,
      triggerSourceChannel: triggerSourceChannel,
      fullMemory: fullMemory,
    );
    _entries.insert(0, entry);
    _lastAddedId = entry.id;
    _trim();
    notifyListeners();
    return entry;
  }

  /// Removes one capture. The current display is not affected.
  void remove(int id) {
    final index = indexOf(id);
    if (index < 0) return;
    _entries.removeAt(index);
    notifyListeners();
  }

  /// Removes every capture.
  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  void _trim() {
    while (_entries.length > maxEntries) {
      _entries.removeLast();
    }
    while (_entries.length > 1 && totalBytes > maxBytes) {
      _entries.removeLast();
    }
  }
}

/// Aggregates the stored capture measurements per channel.
///
/// Channels without measurements are omitted. The result feeds the mean, min
/// and max menu entries of the measurement cards, so they always reflect the
/// captures listed in the history browser.
Map<String, WaveformChannelStatistics> historyMeasurementStatistics(
  Iterable<WaveformHistoryEntry> entries,
) {
  final lists = <String, List<WaveformMeasurements>>{
    'ch1': <WaveformMeasurements>[],
    'ch2': <WaveformMeasurements>[],
    'ch3': <WaveformMeasurements>[],
    'ch4': <WaveformMeasurements>[],
  };
  for (final entry in entries) {
    for (final channel in lists.keys) {
      final measurement = entry.measurementForChannel(channel);
      if (measurement != null) lists[channel]!.add(measurement);
    }
  }
  final statistics = <String, WaveformChannelStatistics>{};
  for (final entry in lists.entries) {
    if (entry.value.isNotEmpty) {
      statistics[entry.key] = measureChannelStatistics(entry.value);
    }
  }
  return statistics;
}
