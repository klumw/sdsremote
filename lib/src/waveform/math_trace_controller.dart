import 'package:flutter/foundation.dart';

import 'math_trace.dart';
import 'waveform_models.dart';

/// Owns the four Math slots, recomputes them from the acquired waveforms and
/// publishes the render layers and panel statuses.
///
/// The controller is a [ChangeNotifier] so the open Math popup can refresh its
/// readouts synchronously; the home page additionally receives [onChanged] to
/// rebuild the chart and the Wave Tools panel.
class MathTraceController extends ChangeNotifier {
  MathTraceController({
    required WaveformData? Function(MathSource source) operandFor,
    this.onChanged,
  }) : _operandFor = operandFor {
    _refreshSources();
    for (var i = 0; i < slotCount; i++) {
      _results[i] = MathTraceResult.empty(_settings[i].operation.unit);
    }
    _rebuildLayers();
  }

  /// Number of independent Math traces (M1–M4).
  static const int slotCount = 4;

  final WaveformData? Function(MathSource source) _operandFor;

  /// Called after every state change, in addition to [notifyListeners].
  final VoidCallback? onChanged;

  final List<MathTraceSettings> _settings = List<MathTraceSettings>.generate(
    slotCount,
    (_) => const MathTraceSettings(),
  );

  final List<MathTraceResult> _results = List<MathTraceResult>.filled(
    slotCount,
    MathTraceResult.empty('V'),
  );

  /// Operands resolved once per recompute, so the reference is not shifted
  /// repeatedly for every slot and availability checks stay cheap.
  final Map<MathSource, WaveformData?> _sourceCache = {};

  List<MathTraceLayer> _layers = const [];

  /// Sources that currently carry samples, offered by the popup.
  List<MathSource> get availableSources => [
    for (final source in MathSource.values)
      if (_sourceCache[source]?.points.isNotEmpty ?? false) source,
  ];

  MathTraceSettings settingsAt(int index) => _settings[index];

  MathTraceResult resultAt(int index) => _results[index];

  /// Visible traces with finite samples, ready for the painter.
  List<MathTraceLayer> get layers => _layers;

  /// Status of all four slots for the Wave Tools panel.
  List<MathTraceStatus> get statuses => [
    for (var i = 0; i < slotCount; i++)
      MathTraceStatus(
        label: 'M${i + 1}',
        summary: _settings[i].operationSummary,
        color: mathTraceColors[i],
        visible: _settings[i].visible,
        hasData: _results[i].hasData,
      ),
  ];

  /// Whether a visible slot currently uses the reference as an operand.
  bool get usesReference => _settings.any(_usesReference);

  bool _usesReference(MathTraceSettings settings) {
    if (!settings.visible) return false;
    if (settings.operation == MathOperation.equation) {
      // The compiled equation is cached inside the engine; the textual check
      // keeps the drag-time recompute decision cheap.
      return settings.equation.toUpperCase().contains('REF');
    }
    return settings.sourceA == MathSource.ref ||
        (settings.operation.isBinary && settings.sourceB == MathSource.ref);
  }

  /// Applies new settings to one slot and recomputes it when its samples are
  /// affected. Scale-only edits reuse the existing samples.
  void updateSlot(int index, MathTraceSettings settings) {
    if (index < 0 || index >= slotCount) return;
    final previous = _settings[index];
    if (previous == settings) return;
    _settings[index] = settings;

    final dataChanged = !settings.sameDataInputs(previous);
    final turnedVisible = settings.visible && !previous.visible;
    if (dataChanged || turnedVisible) {
      _refreshSources();
      _results[index] = _compute(settings);
    } else {
      _results[index] = applyMathTraceScale(_results[index], settings);
    }
    _commit();
  }

  /// Toggles one slot, recomputing it when it becomes visible.
  void setVisible(int index, bool visible) {
    if (index < 0 || index >= slotCount) return;
    updateSlot(index, _settings[index].copyWith(visible: visible));
  }

  /// Resets one slot to its defaults (invisible, CH1 + CH2, auto scale).
  void resetSlot(int index) {
    if (index < 0 || index >= slotCount) return;
    _settings[index] = const MathTraceSettings();
    _results[index] = MathTraceResult.empty(_settings[index].operation.unit);
    _commit();
  }

  /// Resets every slot to its defaults.
  void resetAll() {
    for (var i = 0; i < slotCount; i++) {
      _settings[i] = const MathTraceSettings();
      _results[i] = MathTraceResult.empty(_settings[i].operation.unit);
    }
    _commit();
  }

  /// Recomputes the slots that are drawn.
  ///
  /// [includeHidden] additionally refreshes hidden slots, used when the popup
  /// opens so every tab shows an up-to-date readout.
  void recomputeAll({bool includeHidden = false}) {
    _refreshSources();
    for (var i = 0; i < slotCount; i++) {
      final settings = _settings[i];
      if (settings.visible || includeHidden) {
        _results[i] = _compute(settings);
      } else {
        _results[i] = MathTraceResult.empty(settings.operation.unit);
      }
    }
    _commit();
  }

  /// Recomputes only visible slots that use the reference.
  ///
  /// Called while the reference is dragged, because the Math operand follows
  /// the same manual alignment as the REF ghost and the difference trace.
  void recomputeUsingReference() {
    _refreshSources();
    for (var i = 0; i < slotCount; i++) {
      final settings = _settings[i];
      if (!_usesReference(settings)) continue;
      _results[i] = _compute(settings);
    }
    _commit();
  }

  /// Drops all computed samples but keeps the configured settings.
  void clearResults() {
    for (var i = 0; i < slotCount; i++) {
      _results[i] = MathTraceResult.empty(_settings[i].operation.unit);
    }
    _refreshSources();
    _commit();
  }

  void _refreshSources() {
    for (final source in MathSource.values) {
      _sourceCache[source] = _operandFor(source);
    }
  }

  MathTraceResult _compute(MathTraceSettings settings) {
    return computeMathTrace(
      settings: settings,
      operandA: _sourceCache[settings.sourceA],
      operandB: settings.operation.isBinary
          ? _sourceCache[settings.sourceB]
          : null,
      sources: _sourceCache,
    );
  }

  void _rebuildLayers() {
    _layers = [
      for (var i = 0; i < slotCount; i++)
        if (_settings[i].visible && _results[i].hasData)
          MathTraceLayer(
            data: _results[i].data,
            color: mathTraceColors[i],
            vdiv: _results[i].vdiv,
            voffset: _results[i].voffset,
          ),
    ];
  }

  void _commit() {
    _rebuildLayers();
    notifyListeners();
    onChanged?.call();
  }
}
