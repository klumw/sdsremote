import '../waveform/waveform_models.dart';
import 'digital_converter.dart';
import 'digital_models.dart';
import 'protocols/can_fd_protocol.dart';
import 'protocols/can_protocol.dart';
import 'protocols/i2c_protocol.dart';
import 'protocols/i2s_protocol.dart';
import 'protocols/protocol_detector.dart';
import 'protocols/spi_protocol.dart';
import 'protocols/uart_protocol.dart';
import 'protocols/protocol_models.dart';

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
  /// and connection changes and is restored from the preferences at startup.
  List<bool> channelVisible = List<bool>.filled(digitalChannelCount, false);

  /// Vertical position of each channel, in lane-height units (0 = its
  /// default lane). Purely a local display setting: the SDS1000X-E series
  /// has no SCPI command for digital channel position.
  List<double> channelOffsets = List<double>.filled(digitalChannelCount, 0.0);
  List<DigitalTrace?> traces = List<DigitalTrace?>.filled(
    digitalChannelCount,
    null,
  );

  /// Number of analog channels of the connected instrument (2 or 4).
  int analogChannelCount = 4;

  /// Whether the connected instrument exposes the digital lines D0–D15.
  ///
  /// Two-channel instruments have no digital subsystem. The Digital Panel
  /// then shows only the analog lanes and decodes with two-channel protocols.
  bool get digitalChannelsAvailable =>
      instrumentHasDigitalChannels(analogChannelCount);

  /// Local analog channel selection (CH1–CH4), independent of the analog
  /// waveform view's display toggles. Every channel starts visible so the
  /// Digital panel shows each analog lane the scope provides.
  List<bool> analogChannelVisible = List<bool>.filled(
    maxAnalogChannelCount,
    true,
  );

  /// Vertical position of each analog channel inside the analog lane band,
  /// in lane-height units (0 = its default lane). Purely a local display
  /// setting, like [channelOffsets] for the digital channels.
  List<double> analogChannelOffsets = List<double>.filled(
    maxAnalogChannelCount,
    0.0,
  );

  /// Converted analog lanes of the latest acquisition (index 0 = CH1).
  List<WaveformData?> analogTraces = List<WaveformData?>.filled(
    maxAnalogChannelCount,
    null,
  );

  /// Logic-level conversion of the analog lanes for protocol decoding and
  /// edge measurements (index 0 = CH1).
  List<DigitalTrace?> analogLogicTraces = List<DigitalTrace?>.filled(
    maxAnalogChannelCount,
    null,
  );

  /// Combined D0–D15 + CH1–CH4 trace list shared with the protocol engine so
  /// its feature cache can key on one stable list identity.
  List<DigitalTrace?> protocolTraces = List<DigitalTrace?>.unmodifiable(
    List<DigitalTrace?>.filled(
      digitalChannelCount + maxAnalogChannelCount,
      null,
    ),
  );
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

  /// Protocol detection engine for the current acquisition.
  ///
  /// The engine caches the per-channel signal features and keys that cache by
  /// the identity of [traces], so a new acquisition invalidates it on the next
  /// detection call.
  final DigitalProtocolEngine protocolEngine = DigitalProtocolEngine(
    detectors: <DigitalProtocolDetector>[
      const I2sProtocolDetector(),
      const I2cProtocolDetector(),
      const SpiProtocolDetector(),
      const UartProtocolDetector(),
      const CanProtocolDetector(),
      const CanFdProtocolDetector(),
    ],
  );

  /// User-facing decode configuration. The UI owns the manual assignment.
  DigitalDecodeSettings decodeSettings = const DigitalDecodeSettings();

  /// Latest detection candidate for the current acquisition.
  ProtocolDetection? protocolDetection;

  /// Latest explicit decode result for the current acquisition.
  ProtocolDecodeResult? protocolDecode;

  /// Raw data of the latest acquisition, retained for full-resolution protocol
  /// decoding. It is not used for rendering.
  DigitalRawData? lastRaw;

  bool get hasAnyTrace => traces.any((trace) => trace != null);

  bool get hasAnyAnalogTrace => analogTraces.any((trace) => trace != null);

  /// Whether any digital or analog channel carries analysis data.
  bool get hasAnyLogicTrace =>
      traces.any((trace) => trace != null) ||
      analogLogicTraces.any((trace) => trace != null);

  bool get allChannelsHidden => channelVisible.every((visible) => !visible);

  /// Whether every analog channel of the connected instrument is hidden.
  bool get allAnalogChannelsHidden {
    for (
      var channel = 0;
      channel < analogChannelCount && channel < analogChannelVisible.length;
      channel++
    ) {
      if (analogChannelVisible[channel]) return false;
    }
    return true;
  }

  bool get hasSelection => channelVisible.any((visible) => visible);

  bool get hasCustomOffsets =>
      channelOffsets.any((offset) => offset.abs() > 1e-9);

  bool get hasCustomAnalogOffsets {
    for (
      var channel = 0;
      channel < analogChannelCount && channel < analogChannelOffsets.length;
      channel++
    ) {
      if (analogChannelOffsets[channel].abs() > 1e-9) return true;
    }
    return false;
  }

  /// Whether at least one analog channel of the instrument is hidden.
  bool get hasHiddenAnalogChannels => !allAnalogChannelsHidden;

  /// Immutable view of the current traces and raw payloads for the protocol
  /// engine.
  DigitalCapture get protocolCapture => DigitalCapture(
    traces: protocolTraces,
    timebase: timebase,
    sampleRate: sampleRate,
    analogChannelCount: analogChannelCount,
    raw: lastRaw,
  );

  /// Assignment currently shown in the digital view.
  ///
  /// A manual assignment takes precedence over the detector result.
  ProtocolAssignment? get activeProtocolAssignment =>
      decodeSettings.assignment ?? protocolDetection?.assignment;

  /// Decode result currently shown in the digital view, or `null` when the
  /// decode strip is disabled or no validated decode is available.
  ProtocolDecodeResult? get activeProtocolDecode {
    if (!decodeSettings.enabled) return null;
    if (decodeSettings.assignment != null) return protocolDecode;
    return protocolDetection?.decode;
  }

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

    if (!raw.digitalEnabled) {
      // The digital subsystem is off: the acquisition only contains analog
      // lanes. Drop stale digital data so no analysis result refers to a
      // record that is no longer valid.
      traces = List<DigitalTrace?>.filled(digitalChannelCount, null);
      protocolDetection = null;
      protocolDecode = null;
    }

    if (raw.hasAnyPayload) {
      final built = DigitalConverter.buildTraces(raw);
      if (raw.digitalEnabled) {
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
      }
      timebase = DigitalConverter.buildTimebase(raw);
      tdDiv = raw.timebase;
      trdl = raw.trdl;
      recordPoints = raw.recordPoints;
      transferredPoints = raw.maxPointCount > 0
          ? raw.maxPointCount
          : raw.maxAnalogPointCount;
      acquiredAt = raw.acquiredAt;
      acquisitionGeneration++;
      lastRaw = raw;
      protocolDetection = null;
      protocolDecode = null;
    }

    // An empty analog payload list comes from an older or partial result that
    // did not ask for analog channels; keep the cached lanes then.
    if (raw.analogPackedChannels.isNotEmpty) {
      analogTraces = List<WaveformData?>.unmodifiable(
        DigitalConverter.buildAnalogTraces(raw),
      );
      final currentTimebase = timebase;
      analogLogicTraces = List<DigitalTrace?>.unmodifiable(
        currentTimebase == null
            ? List<DigitalTrace?>.filled(maxAnalogChannelCount, null)
            : DigitalConverter.buildAnalogLogicTraces(raw, currentTimebase),
      );
    }
    _rebuildProtocolTraces();

    sampleRate = raw.sampleRate > 0
        ? raw.sampleRate
        : (raw.analogSampleRate > 0 ? raw.analogSampleRate : sampleRate);
    if (raw.lowThreshold != null) lowThreshold = raw.lowThreshold!;
    if (raw.highThreshold != null) highThreshold = raw.highThreshold!;
  }

  /// Rebuilds the combined D0–D15 + CH1–CH4 list used by the protocol engine.
  void _rebuildProtocolTraces() {
    protocolTraces = List<DigitalTrace?>.unmodifiable(<DigitalTrace?>[
      ...traces,
      ...analogLogicTraces,
    ]);
  }

  /// Clears the acquired data while keeping the device thresholds, the
  /// local channel selection and the lane positions.
  ///
  /// The channel selection and the lane offsets are display preferences that
  /// the home page persists and restores at startup, so a disconnect keeps
  /// them.
  void clear() {
    digitalEnabled = false;
    traces = List<DigitalTrace?>.filled(digitalChannelCount, null);
    analogTraces = List<WaveformData?>.filled(maxAnalogChannelCount, null);
    analogLogicTraces = List<DigitalTrace?>.filled(maxAnalogChannelCount, null);
    _rebuildProtocolTraces();
    timebase = null;
    tdDiv = 0.0;
    trdl = 0.0;
    sampleRate = 0.0;
    recordPoints = 0;
    transferredPoints = 0;
    acquiredAt = null;
    lastError = null;
    lastRaw = null;
    protocolDetection = null;
    protocolDecode = null;
    protocolEngine.invalidate();
  }

  /// Drops the displayed digital and analog traces before a new acquisition
  /// while keeping the device settings, the channel selection and the lane
  /// positions.
  ///
  /// Used when a horizontal setting changes: the old record no longer matches
  /// the new timebase, so the chart shows no stale data lines while the new
  /// record is read.
  void clearDisplayedTraces() {
    traces = List<DigitalTrace?>.filled(digitalChannelCount, null);
    analogTraces = List<WaveformData?>.filled(maxAnalogChannelCount, null);
    analogLogicTraces = List<DigitalTrace?>.filled(maxAnalogChannelCount, null);
    _rebuildProtocolTraces();
    lastRaw = null;
    protocolDetection = null;
    protocolDecode = null;
    protocolEngine.invalidate();
  }

  void setChannelVisible(int channel, bool visible) {
    channelVisible = _withChannelVisible(channelVisible, channel, visible);
  }

  /// Selects or deselects the inclusive channel range [first]…[last].
  void setChannelRangeVisible(int first, int last, bool visible) {
    channelVisible = _withRangeVisible(channelVisible, first, last, visible);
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
    channelOffsets =
        _withChannelMoved(
          channelOffsets,
          channelOffsets.length,
          channel,
          targetRow,
        ) ??
        channelOffsets;
  }

  /// Row currently occupied by [channel].
  int rowForChannel(int channel) => _rowForChannel(channelOffsets, channel);

  /// Channel currently occupying [row], or null when the row is empty.
  int? channelAtRow(int row) =>
      _channelAtRow(channelOffsets, channelOffsets.length, row);

  void resetChannelOffsets() {
    channelOffsets = List<double>.filled(digitalChannelCount, 0.0);
  }

  /// Replaces the lane offsets, for example when restoring them from the
  /// preferences at startup. Invalid entries fall back to zero; input with a
  /// different length is ignored.
  void setChannelOffsets(List<double> offsets) {
    if (offsets.length != channelOffsets.length) return;
    channelOffsets = _normalizedOffsets(offsets);
  }

  /// Sets the number of analog channels of the connected instrument.
  void setAnalogChannelCount(int count) {
    final int next = count < 0
        ? 0
        : (count > maxAnalogChannelCount ? maxAnalogChannelCount : count);
    if (analogChannelCount == next) return;
    analogChannelCount = next;
    _sanitizeDecodeSettings();
  }

  /// Applies the channel count of the connected instrument.
  ///
  /// Four-channel models expose the digital subsystem; two-channel models
  /// use the Digital Panel in analog-only mode.
  void setInstrumentChannelCount(int count) {
    final bool wasAvailable = digitalChannelsAvailable;
    setAnalogChannelCount(count);
    if (digitalChannelsAvailable == wasAvailable) return;
    // The channel count changed, so setAnalogChannelCount already sanitized
    // the decode settings; only the detection result is stale now.
    protocolDetection = null;
    protocolDecode = null;
  }

  void setAnalogChannelVisible(int channel, bool visible) {
    analogChannelVisible = _withChannelVisible(
      analogChannelVisible,
      channel,
      visible,
    );
  }

  /// Selects or deselects the inclusive analog channel range [first]…[last].
  void setAnalogChannelRangeVisible(int first, int last, bool visible) {
    analogChannelVisible = _withRangeVisible(
      analogChannelVisible,
      first,
      last,
      visible,
    );
  }

  /// Row currently occupied by analog [channel] inside the analog band.
  int analogRowForChannel(int channel) =>
      _rowForChannel(analogChannelOffsets, channel);

  /// Analog channel currently occupying [row], or null when the row is empty.
  int? analogChannelAtRow(int row) =>
      _channelAtRow(analogChannelOffsets, analogChannelCount, row);

  /// Moves one analog channel to [targetRow] by swapping it with the channel
  /// that currently occupies it, mirroring [moveChannelToRow].
  void moveAnalogChannelToRow(int channel, int targetRow) {
    analogChannelOffsets =
        _withChannelMoved(
          analogChannelOffsets,
          analogChannelCount,
          channel,
          targetRow,
        ) ??
        analogChannelOffsets;
  }

  void resetAnalogChannelOffsets() {
    analogChannelOffsets = List<double>.filled(maxAnalogChannelCount, 0.0);
  }

  /// Replaces the analog lane offsets, e.g. when restoring them at startup.
  /// Invalid entries fall back to zero; a list of the wrong length is ignored.
  void setAnalogChannelOffsets(List<double> offsets) {
    if (offsets.length != analogChannelOffsets.length) return;
    analogChannelOffsets = _normalizedOffsets(offsets);
  }

  /// Private helpers shared by the digital and analog channel lists. The two
  /// lists differ only in length and in how many entries a move may use, so
  /// the selection and lane arithmetic lives here once.

  static List<bool> _withChannelVisible(
    List<bool> current,
    int channel,
    bool visible,
  ) {
    if (channel < 0 || channel >= current.length) return current;
    final updated = List<bool>.from(current);
    updated[channel] = visible;
    return List<bool>.unmodifiable(updated);
  }

  static List<bool> _withRangeVisible(
    List<bool> current,
    int first,
    int last,
    bool visible,
  ) {
    final updated = List<bool>.from(current);
    for (var channel = first; channel <= last; channel++) {
      if (channel >= 0 && channel < updated.length) updated[channel] = visible;
    }
    return List<bool>.unmodifiable(updated);
  }

  static int _rowForChannel(List<double> offsets, int channel) {
    if (channel < 0 || channel >= offsets.length) return channel;
    final offset = offsets[channel];
    if (!offset.isFinite) return channel;
    return channel + offset.round();
  }

  static int? _channelAtRow(List<double> offsets, int count, int row) {
    final limit = count < offsets.length ? count : offsets.length;
    for (var channel = 0; channel < limit; channel++) {
      if (_rowForChannel(offsets, channel) == row) return channel;
    }
    return null;
  }

  static List<double>? _withChannelMoved(
    List<double> offsets,
    int count,
    int channel,
    int targetRow,
  ) {
    if (channel < 0 || channel >= count || channel >= offsets.length) {
      return null;
    }
    final lastRow = count - 1;
    if (lastRow < 0) return null;
    final clampedRow = targetRow.clamp(0, lastRow);
    final currentRow = _rowForChannel(offsets, channel);
    if (clampedRow == currentRow) return null;
    final other = _channelAtRow(offsets, count, clampedRow);
    if (other == null || other == channel) return null;
    final updated = List<double>.from(offsets);
    updated[channel] = (clampedRow - channel).toDouble();
    updated[other] = (currentRow - other).toDouble();
    return List<double>.unmodifiable(updated);
  }

  static List<double> _normalizedOffsets(List<double> offsets) =>
      List<double>.unmodifiable(<double>[
        for (final offset in offsets) offset.isFinite ? offset : 0.0,
      ]);

  /// Sets the time-zoom (local display only; the SCPI state is unchanged).
  void setDisplay(DigitalDisplaySettings settings) {
    display = settings;
  }

  /// Runs the protocol detectors on the current acquisition.
  ///
  /// The caller owns widget state notification after this call.
  List<ProtocolDetection> detectProtocols({
    Set<DigitalProtocol>? protocols,
    double minConfidence = 0.0,
  }) {
    Set<DigitalProtocol>? allowed = protocols;
    if (!digitalChannelsAvailable) {
      final Set<DigitalProtocol> analogOnly = twoChannelDigitalProtocols
          .toSet();
      allowed = protocols == null
          ? analogOnly
          : protocols.intersection(analogOnly);
    }
    final detections = protocolEngine.detect(
      protocolCapture,
      protocols: allowed,
      minConfidence: minConfidence,
    );
    protocolDetection = detections.isEmpty ? null : detections.first;
    return detections;
  }

  /// Decodes an explicit protocol assignment and keeps the result.
  ///
  /// The caller owns widget state notification after this call.
  ProtocolDecodeResult? decodeProtocol(ProtocolAssignment assignment) {
    if (!_isDecodableAssignment(assignment)) {
      protocolDecode = null;
      return null;
    }
    final result = protocolEngine.decode(protocolCapture, assignment);
    protocolDecode = result;
    return result;
  }

  /// Runs the manual decode or the automatic detection for the current
  /// settings and acquisition.
  ///
  /// The caller owns widget state notification after this call.
  void refreshProtocolView() {
    _sanitizeDecodeSettings();
    final manual = decodeSettings.assignment;
    if (manual != null) {
      decodeProtocol(manual);
      return;
    }
    protocolDecode = null;
    if (!decodeSettings.autoDetect) return;
    final detections = protocolEngine.detect(
      protocolCapture,
      protocols: <DigitalProtocol>{_effectiveProtocol},
      minConfidence: 0.3,
    );
    protocolDetection = detections.isEmpty ? null : detections.first;
  }

  /// Protocol configured for auto detection, restricted to the two-channel
  /// set when the instrument has no digital lines.
  DigitalProtocol get _effectiveProtocol =>
      digitalChannelsAvailable ||
          twoChannelDigitalProtocols.contains(decodeSettings.protocol)
      ? decodeSettings.protocol
      : twoChannelDigitalProtocols.first;

  /// Replaces the decode settings. The caller owns widget state notification.
  ///
  /// Auto detection and a manual assignment are mutually exclusive; if both
  /// arrive (for example from an old persisted value), auto detection wins.
  /// On a two-channel instrument, assignments that use digital lines or a
  /// protocol with more than two signal lines are dropped.
  void setDecodeSettings(DigitalDecodeSettings settings) {
    decodeSettings = settings.autoDetect && settings.assignment != null
        ? settings.copyWith(clearAssignment: true)
        : settings;
    _sanitizeDecodeSettings();
  }

  /// Whether [assignment] can be decoded by the connected instrument.
  ///
  /// Two-channel instruments decode only the two-wire protocols from their
  /// analog lanes.
  bool _isDecodableAssignment(ProtocolAssignment assignment) {
    if (digitalChannelsAvailable) return true;
    return twoChannelDigitalProtocols.contains(assignment.protocol) &&
        assignment.channels.values.every(
          (channel) =>
              channel >= analogChannelBaseIndex &&
              channel < analogChannelBaseIndex + analogChannelCount,
        );
  }

  /// Restricts the decode configuration to what a two-channel instrument can
  /// decode, trimming a persisted manual assignment that uses digital lines.
  void _sanitizeDecodeSettings() {
    if (digitalChannelsAvailable) return;
    final settings = decodeSettings;
    final bool protocolAllowed = twoChannelDigitalProtocols.contains(
      settings.protocol,
    );
    var assignment = settings.assignment;
    if (assignment != null) {
      if (!_isDecodableAssignment(assignment)) {
        assignment = null;
      } else if (analogChannelCount < 3) {
        // SPI on a two-channel instrument is a two-wire bus. A persisted
        // four-wire assignment cannot keep its chip-select role.
        final channels = Map<ProtocolRole, int>.of(assignment.channels)
          ..remove(ProtocolRole.chipSelect);
        assignment = assignment.copyWith(channels: channels);
      }
    }
    final sanitized = settings.copyWith(
      protocol: protocolAllowed
          ? settings.protocol
          : twoChannelDigitalProtocols.first,
      assignment: assignment,
      clearAssignment: assignment == null && settings.assignment != null,
    );
    if (sanitized == settings) return;
    decodeSettings = sanitized;
    protocolDetection = null;
    protocolDecode = null;
  }
}
