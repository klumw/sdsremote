/// Measurement gate for time-domain analysis.
///
/// A gate restricts measurements to a horizontal slice of the acquisition.
/// The start and end are stored as fractions of the data time span, so the
/// gate keeps its meaning when the timebase changes and can be drawn directly
/// over the chart.
library;

/// Horizontal measurement window of an acquisition.
class MeasurementGate {
  const MeasurementGate({
    this.enabled = false,
    this.startFraction = 0,
    this.endFraction = 1,
  });

  /// Whether the gate restricts the measurements.
  final bool enabled;

  /// Start of the window as a fraction of the data time span, 0–1.
  final double startFraction;

  /// End of the window as a fraction of the data time span, 0–1.
  final double endFraction;

  /// Whether the gate actually narrows the acquisition window.
  bool get isActive =>
      enabled &&
      startFraction.isFinite &&
      endFraction.isFinite &&
      startFraction >= 0 &&
      endFraction <= 1 &&
      endFraction > startFraction;

  /// Gate bounds in seconds for a data span from [firstTime] to [lastTime].
  (double, double) resolve(double firstTime, double lastTime) {
    final span = lastTime - firstTime;
    return (firstTime + startFraction * span, firstTime + endFraction * span);
  }

  /// Clamped copy with the start kept below the end.
  MeasurementGate normalized() {
    final start = startFraction.isFinite ? startFraction.clamp(0.0, 1.0) : 0.0;
    var end = endFraction.isFinite ? endFraction.clamp(0.0, 1.0) : 1.0;
    if (end <= start) end = (start + 0.001).clamp(0.0, 1.0);
    return MeasurementGate(
      enabled: enabled,
      startFraction: start,
      endFraction: end,
    );
  }

  MeasurementGate copyWith({
    bool? enabled,
    double? startFraction,
    double? endFraction,
  }) => MeasurementGate(
    enabled: enabled ?? this.enabled,
    startFraction: startFraction ?? this.startFraction,
    endFraction: endFraction ?? this.endFraction,
  );

  @override
  bool operator ==(Object other) =>
      other is MeasurementGate &&
      other.enabled == enabled &&
      other.startFraction == startFraction &&
      other.endFraction == endFraction;

  @override
  int get hashCode => Object.hash(enabled, startFraction, endFraction);

  @override
  String toString() =>
      'MeasurementGate(enabled: $enabled, start: $startFraction, '
      'end: $endFraction)';
}
