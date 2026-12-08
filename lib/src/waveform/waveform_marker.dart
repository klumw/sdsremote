/// Named time markers of the analog waveform plot.
///
/// A marker stores an absolute time in the same coordinate system as the
/// waveform and the X cursors (relative to the trigger event). The optional
/// label is user-defined; a marker without a label is shown as `M1`, `M2`, …
library;

import 'waveform_measurements.dart' show formatTime;

/// Maximum number of named markers in the analog plot.
const int analogMarkerLimit = 4;

/// One named marker in the analog plot.
class WaveformMarker {
  const WaveformMarker({required this.timeSeconds, this.label});

  /// Marker time in seconds, relative to the trigger event.
  final double timeSeconds;

  /// Optional user name. Empty or null falls back to `M<index>`.
  final String? label;

  /// Label shown in the plot and the report.
  String displayLabel(int index) {
    final trimmed = label?.trim() ?? '';
    return trimmed.isEmpty ? 'M${index + 1}' : trimmed;
  }

  WaveformMarker copyWith({double? timeSeconds, String? label}) =>
      WaveformMarker(
        timeSeconds: timeSeconds ?? this.timeSeconds,
        label: label ?? this.label,
      );

  @override
  bool operator ==(Object other) =>
      other is WaveformMarker &&
      other.timeSeconds == timeSeconds &&
      other.label == label;

  @override
  int get hashCode => Object.hash(timeSeconds, label);
}

/// Signed time difference from [previous] to [current], or null without a
/// previous marker.
double? waveformMarkerDelta(WaveformMarker? previous, WaveformMarker current) =>
    previous == null ? null : current.timeSeconds - previous.timeSeconds;

/// Formats a marker time with an SI prefix, e.g. `1.25 ms`.
String formatWaveformMarkerTime(double seconds) => formatTime(seconds);
