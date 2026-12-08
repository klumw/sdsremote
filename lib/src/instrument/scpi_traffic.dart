/// Bounded in-memory capture of the SCPI traffic to the oscilloscope.
///
/// The instrument layer records every low-level write and read here. The SCPI
/// console displays the entries and can save them as a text log. The recorder
/// is deliberately free of Flutter imports so it also works in standalone
/// probes; listeners are plain callbacks.
library;

/// Direction of one traffic entry.
enum ScpiTrafficDirection {
  /// Command sent to the instrument.
  sent,

  /// Response received from the instrument.
  received,

  /// Error raised while sending or reading.
  error,

  /// Informational note written by the application.
  info,
}

/// One captured line of SCPI traffic.
class ScpiTrafficEntry {
  const ScpiTrafficEntry({
    required this.timestamp,
    required this.direction,
    required this.text,
    this.duration,
  });

  final DateTime timestamp;
  final ScpiTrafficDirection direction;

  /// Command, response or message. Very long payloads are shortened with a
  /// `… (N characters)` suffix before they are stored.
  final String text;

  /// Time the command write needed, when measured.
  final Duration? duration;
}

/// Global recorder for the SCPI traffic.
class ScpiTrafficRecorder {
  ScpiTrafficRecorder._();

  /// Shared recorder used by the instrument and the SCPI console.
  static final ScpiTrafficRecorder instance = ScpiTrafficRecorder._();

  /// Maximum number of stored entries; the oldest entry is dropped first.
  static const int maxEntries = 2000;

  /// Maximum stored characters per entry.
  static const int maxTextLength = 2048;

  final List<ScpiTrafficEntry> _entries = <ScpiTrafficEntry>[];
  final List<void Function()> _listeners = <void Function()>[];

  /// Current entries, oldest first.
  List<ScpiTrafficEntry> get entries =>
      List<ScpiTrafficEntry>.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  int get length => _entries.length;

  /// Registers a callback that fires after every new entry or a clear.
  void addListener(void Function() listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void record(
    ScpiTrafficDirection direction,
    String text, {
    Duration? duration,
  }) {
    _entries.add(
      ScpiTrafficEntry(
        timestamp: DateTime.now(),
        direction: direction,
        text: _shorten(text),
        duration: duration,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
    _notify();
  }

  void recordSent(String command, {Duration? duration}) =>
      record(ScpiTrafficDirection.sent, command, duration: duration);

  void recordReceived(String response) =>
      record(ScpiTrafficDirection.received, response);

  void recordBinaryReceived(int byteCount) =>
      recordReceived('<binary data, $byteCount bytes>');

  void recordError(String message) =>
      record(ScpiTrafficDirection.error, message);

  void recordInfo(String message) => record(ScpiTrafficDirection.info, message);

  void clear() {
    _entries.clear();
    _notify();
  }

  /// Plain-text capture of the current entries.
  String buildLog() {
    final buffer = StringBuffer()
      ..writeln('# SDS-Remote SCPI traffic')
      ..writeln('# Saved: ${DateTime.now().toIso8601String()}')
      ..writeln('# Entries: ${_entries.length}')
      ..writeln();
    for (final entry in _entries) {
      final elapsed = entry.duration == null
          ? ''
          : ' (${entry.duration!.inMilliseconds} ms)';
      buffer.writeln(
        '${_formatTimestamp(entry.timestamp)}  '
        '${_prefix(entry.direction)} ${entry.text}$elapsed',
      );
    }
    return buffer.toString();
  }

  static String _prefix(ScpiTrafficDirection direction) => switch (direction) {
    ScpiTrafficDirection.sent => '>>',
    ScpiTrafficDirection.received => '<<',
    ScpiTrafficDirection.error => '!!',
    ScpiTrafficDirection.info => '--',
  };

  static String _formatTimestamp(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    String three(int number) => number.toString().padLeft(3, '0');
    return '${two(value.hour)}:${two(value.minute)}:${two(value.second)}.'
        '${three(value.millisecond)}';
  }

  static String _shorten(String text) {
    if (text.length <= maxTextLength) return text;
    return '${text.substring(0, maxTextLength)}… (${text.length} characters)';
  }

  void _notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } on Object {
        // A broken UI listener must not break the instrument traffic.
      }
    }
  }
}
