import 'digital_converter.dart';
import 'digital_models.dart';

/// Holds the current digital acquisition and its device state.
///
/// Follows the plain-class style of `WaveformAcquisitionController`: the home
/// page owns the instance and calls `_setState` after mutating it.
class DigitalAcquisitionController {
  bool isAcquiringDigital = false;
  int progressDone = 0;
  int progressTotal = 0;
  String? lastError;

  bool digitalEnabled = false;

  /// Local channel selection (D0–D15), independent of the scope's `TRA`
  /// display state. Starts with every channel switched off; it survives view
  /// changes and is only reset when the connection or instrument changes.
  List<bool> channelVisible = List<bool>.filled(16, false);

  /// Vertical position of each channel, in lane-height units (0 = its
  /// default lane). Purely a local display setting: the SDS1000X-E series
  /// has no SCPI command for digital channel position.
  List<double> channelOffsets = List<double>.filled(16, 0.0);
  List<DigitalTrace?> traces = List<DigitalTrace?>.filled(16, null);
  DigitalTimebase? timebase;
  double tdDiv = 0.0;
  double trdl = 0.0;
  double sampleRate = 0.0;
  int recordPoints = 0;
  int transferredPoints = 0;
  DateTime? acquiredAt;
  int acquisitionGeneration = 0;

  DigitalGroupThreshold lowThreshold = const DigitalGroupThreshold(
    family: DigitalLogicFamily.ttl,
  );
  DigitalGroupThreshold highThreshold = const DigitalGroupThreshold(
    family: DigitalLogicFamily.ttl,
  );
  DigitalDisplaySettings display = const DigitalDisplaySettings();

  bool get hasAnyTrace => traces.any((trace) => trace != null);

  bool get allChannelsHidden => channelVisible.every((visible) => !visible);

  bool get hasSelection => channelVisible.any((visible) => visible);

  bool get hasCustomOffsets =>
      channelOffsets.any((offset) => offset.abs() > 1e-9);

  bool isChannelSelected(int channel) =>
      channel >= 0 &&
      channel < channelVisible.length &&
      channelVisible[channel];

  /// Applies a completed acquisition and drops the packed payloads.
  ///
  /// [channels] limits the update to the acquired channels; the local
  /// selection and the cached traces of other channels are preserved. A
  /// state-only result (no payloads) updates the device state but keeps the
  /// previous traces.
  void apply(DigitalRawData raw, {List<int>? channels}) {
    digitalEnabled = raw.digitalEnabled;

    if (raw.hasAnyPayload) {
      final built = DigitalConverter.buildTraces(raw);
      if (channels == null) {
        traces = List<DigitalTrace?>.unmodifiable(built);
      } else {
        final updated = List<DigitalTrace?>.from(traces);
        for (final channel in channels) {
          if (channel >= 0 && channel < updated.length) {
            updated[channel] = built[channel];
          }
        }
        traces = List<DigitalTrace?>.unmodifiable(updated);
      }
      timebase = DigitalConverter.buildTimebase(raw);
      tdDiv = raw.timebase;
      trdl = raw.trdl;
      recordPoints = raw.recordPoints;
      transferredPoints = raw.maxPointCount;
      acquiredAt = raw.acquiredAt;
      acquisitionGeneration++;
    }

    sampleRate = raw.sampleRate;
    if (raw.lowThreshold != null) lowThreshold = raw.lowThreshold!;
    if (raw.highThreshold != null) highThreshold = raw.highThreshold!;
  }

  /// Clears the acquired data while keeping the device thresholds.
  void clear() {
    digitalEnabled = false;
    channelVisible = List<bool>.filled(16, false);
    channelOffsets = List<double>.filled(16, 0.0);
    traces = List<DigitalTrace?>.filled(16, null);
    timebase = null;
    tdDiv = 0.0;
    trdl = 0.0;
    sampleRate = 0.0;
    recordPoints = 0;
    transferredPoints = 0;
    acquiredAt = null;
    lastError = null;
  }

  void setChannelVisible(int channel, bool visible) {
    if (channel < 0 || channel >= channelVisible.length) return;
    final updated = List<bool>.from(channelVisible);
    updated[channel] = visible;
    channelVisible = List<bool>.unmodifiable(updated);
  }

  /// Selects or deselects the inclusive channel range [first]…[last].
  void setChannelRangeVisible(int first, int last, bool visible) {
    final updated = List<bool>.from(channelVisible);
    for (var channel = first; channel <= last; channel++) {
      if (channel >= 0 && channel < updated.length) {
        updated[channel] = visible;
      }
    }
    channelVisible = List<bool>.unmodifiable(updated);
  }

  /// Selected channel indices in ascending order.
  List<int> get selectedChannels => [
    for (var channel = 0; channel < channelVisible.length; channel++)
      if (channelVisible[channel]) channel,
  ];

  /// Moves one channel to [targetRow] by swapping it with the channel that
  /// currently occupies that row. Positions are whole lanes; the displaced
  /// channel takes over the moved channel's previous row.
  void moveChannelToRow(int channel, int targetRow) {
    if (channel < 0 || channel >= channelOffsets.length) return;
    final lastRow = channelOffsets.length - 1;
    final clampedRow = targetRow.clamp(0, lastRow);
    final currentRow = rowForChannel(channel);
    if (clampedRow == currentRow) return;
    final other = channelAtRow(clampedRow);
    if (other == null || other == channel) return;

    final updated = List<double>.from(channelOffsets);
    updated[channel] = (clampedRow - channel).toDouble();
    updated[other] = (currentRow - other).toDouble();
    channelOffsets = List<double>.unmodifiable(updated);
  }

  /// Row currently occupied by [channel].
  int rowForChannel(int channel) {
    if (channel < 0 || channel >= channelOffsets.length) return channel;
    final offset = channelOffsets[channel];
    if (!offset.isFinite) return channel;
    return channel + offset.round();
  }

  /// Channel currently occupying [row], or null when the row is empty.
  int? channelAtRow(int row) {
    for (var channel = 0; channel < channelOffsets.length; channel++) {
      if (rowForChannel(channel) == row) return channel;
    }
    return null;
  }

  void resetChannelOffsets() {
    channelOffsets = List<double>.filled(16, 0.0);
  }

  /// Sets the time-zoom (local display only; the SCPI state is unchanged).
  void setDisplay(DigitalDisplaySettings settings) {
    display = settings;
  }
}
