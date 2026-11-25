import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../waveform/math_filters.dart';
import '../../waveform/math_trace.dart';

/// App-side access to the four Math slots used by the Waveform Agent tool.
///
/// The home page builds this adapter over the same `MathTraceController` that
/// drives the Math Setup panel and the M1–M4 chips, so an agent change is
/// indistinguishable from a user edit in the UI.
class MathTraceAccess {
  const MathTraceAccess({
    required this.readSettings,
    required this.readResult,
    required this.writeSettings,
    required this.setVisible,
    required this.resetSlot,
    this.showTimeDomain,
  });

  /// Reads the settings of a zero-based slot index (0 = M1).
  final MathTraceSettings Function(int index) readSettings;

  /// Reads the last computed result of a zero-based slot index.
  final MathTraceResult? Function(int index) readResult;

  /// Applies settings and recomputes the slot.
  final void Function(int index, MathTraceSettings settings) writeSettings;

  /// Shows or hides a slot.
  final void Function(int index, bool visible) setVisible;

  /// Resets a slot to its defaults.
  final void Function(int index) resetSlot;

  /// Switches the waveform view to Time domain so a configured trace is
  /// visible in the chart.
  final void Function()? showTimeDomain;
}

/// Creates the app-side `configure_math_trace` tool for the Waveform Agent.
///
/// The tool uses the same [MathTraceSettings] model and controller paths as the
/// Wave Tools panel: the popup inputs and the M1–M4 buttons reflect the new
/// configuration, the chart draws the trace, and the result returns the
/// computed values. No SCPI command is sent.
Tool<Map<String, dynamic>> createMathTraceTool({
  required MathTraceAccess access,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'configure_math_trace',
    description:
        'Configure the app-side Math traces M1–M4 and return the computed '
        'result. Use it whenever the user asks to display, compute or change '
        'a math waveform: add/subtract/multiply/divide two operands, '
        'derivative, integral, square root, Butterworth low-/high-/band-pass '
        '/band-stop filter, power analysis from voltage and current, or a '
        'sandboxed equation. The tool updates the same settings as the Math '
        'Setup popup, so its input controls and the M1–M4 buttons reflect the '
        'new configuration, and the time-domain chart displays the trace. The '
        'result returns the unit, min/max/mean, sample counts, power readouts '
        'and any computation error. It is app-side only and sends no SCPI '
        'commands.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['configure', 'set_visible', 'reset', 'list'],
          'description':
              'configure (default) applies settings and displays the slot; '
              'set_visible only shows/hides it; reset restores the defaults; '
              'list returns all four slots without changing anything.',
        },
        'slot': {
          'type': 'integer',
          'minimum': 1,
          'maximum': 4,
          'description':
              'Math slot 1–4 (M1–M4). Required for configure, set_visible '
              'and reset.',
        },
        'operation': {
          'type': 'string',
          'enum': [
            'add',
            'subtract',
            'multiply',
            'divide',
            'derivative',
            'integral',
            'square_root',
            'filter',
            'power',
            'equation',
          ],
          'description':
              'Operation to compute. Arithmetic and power use source_a and '
              'source_b; derivative, integral, square root and filter use '
              'source_a; equation uses the equation text.',
        },
        'source_a': {
          'type': 'string',
          'enum': ['CH1', 'CH2', 'CH3', 'CH4', 'REF'],
          'description':
              'First operand. For power this is the voltage channel.',
        },
        'source_b': {
          'type': 'string',
          'enum': ['CH1', 'CH2', 'CH3', 'CH4', 'REF'],
          'description':
              'Second operand for arithmetic and power. For power this is '
              'the current channel.',
        },
        'visible': {
          'type': 'boolean',
          'description':
              'Show the trace. configure defaults to true so the M1–M4 '
              'button becomes active; set_visible requires it.',
        },
        'invert': {'type': 'boolean', 'description': 'Negate the result.'},
        'smoothing': {
          'type': 'boolean',
          'description': 'Apply light smoothing before differentiating.',
        },
        'remove_dc': {
          'type': 'boolean',
          'description': 'Remove the input mean before integrating.',
        },
        'integral_reset': {
          'type': 'string',
          'enum': ['record_start', 'trigger'],
          'description': 'Integral reset point.',
        },
        'negative_mode': {
          'type': 'string',
          'enum': ['nan', 'clamp_to_zero'],
          'description':
              'Square-root handling of negative samples: break the trace or '
              'clamp to zero.',
        },
        'filter_type': {
          'type': 'string',
          'enum': ['low_pass', 'high_pass', 'band_pass', 'band_stop'],
          'description': 'Butterworth filter type.',
        },
        'cutoff_hz': {
          'type': 'number',
          'description':
              'Cutoff for low-/high-pass, lower band edge for band filters.',
        },
        'high_cutoff_hz': {
          'type': 'number',
          'description': 'Upper band edge for band-pass/band-stop.',
        },
        'filter_order': {
          'type': 'integer',
          'enum': [2, 4, 6, 8],
          'description': 'Filter order (number of cascaded biquad pairs).',
        },
        'zero_phase': {
          'type': 'boolean',
          'description': 'Apply the filter forward and backward.',
        },
        'equation': {
          'type': 'string',
          'description':
              'Expression for operation=equation. Variables: CH1–CH4, REF, '
              't; functions include abs, sqrt, sin, cos, min, max, mean, '
              'integral and derivative.',
        },
        'auto_scale': {
          'type': 'boolean',
          'description': 'Fit the vertical scale; defaults to true.',
        },
        'vdiv': {
          'type': 'number',
          'description':
              'Manual result units per division. Setting it disables auto '
              'scale unless auto_scale is also passed.',
        },
        'voffset': {
          'type': 'number',
          'description':
              'Manual vertical offset. Setting it disables auto scale unless '
              'auto_scale is also passed.',
        },
      },
    }),
    onCall: (args) => _runTool(
      args: Map<String, Object?>.from(args),
      access: access,
      agentName: agentName,
    ),
  );
}

Future<Map<String, dynamic>> _runTool({
  required Map<String, Object?> args,
  required MathTraceAccess access,
  required String agentName,
}) async {
  final logger = AppLogger(
    agentName: agentName,
    toolName: 'configure_math_trace',
  );
  final result = _apply(args, access);
  await logger.logToolCall(input: args, output: result);
  return result;
}

Map<String, dynamic> _apply(Map<String, Object?> args, MathTraceAccess access) {
  final actionName = args['action']?.toString().trim().toLowerCase();
  final _MathTraceAction? action;
  if (actionName == null || actionName.isEmpty) {
    action = _MathTraceAction.configure;
  } else {
    action = switch (actionName.replaceAll('_', '')) {
      'configure' => _MathTraceAction.configure,
      'setvisible' => _MathTraceAction.setVisible,
      'reset' => _MathTraceAction.reset,
      'list' => _MathTraceAction.list,
      _ => null,
    };
  }
  if (action == null) {
    return _failure(
      'Unknown action "$actionName"; use configure, set_visible, reset or '
      'list.',
    );
  }

  if (action == _MathTraceAction.list) {
    return _listResult(access);
  }

  final slotNumber = _asInt(args['slot']);
  if (slotNumber == null || slotNumber < 1 || slotNumber > 4) {
    return _failure('slot must be an integer between 1 and 4 (M1–M4).');
  }
  final index = slotNumber - 1;

  if (action == _MathTraceAction.setVisible) {
    final visible = _asBool(args['visible']);
    if (visible == null) {
      return _failure('visible must be a boolean for the set_visible action.');
    }
    access.setVisible(index, visible);
    if (visible) access.showTimeDomain?.call();
    return _slotResult(
      access: access,
      index: index,
      action: 'set_visible',
      message: 'M$slotNumber is now ${visible ? 'visible' : 'hidden'}.',
    );
  }

  if (action == _MathTraceAction.reset) {
    access.resetSlot(index);
    return _slotResult(
      access: access,
      index: index,
      action: 'reset',
      message:
          'M$slotNumber was reset to its defaults: hidden, CH1 + CH2, '
          'auto scale.',
    );
  }

  // configure
  var settings = access.readSettings(index);

  final rawOperation = args['operation'];
  if (rawOperation != null) {
    final operation = _parseOperation(rawOperation);
    if (operation == null) {
      return _failure(
        'Unknown operation "$rawOperation". Use add, subtract, multiply, '
        'divide, derivative, integral, square_root, filter, power or '
        'equation.',
      );
    }
    settings = settings.copyWith(operation: operation);
  }

  if (args.containsKey('source_a')) {
    final source = _parseSource(args['source_a']);
    if (source == null) {
      return _failure('source_a must be CH1–CH4 or REF.');
    }
    settings = settings.copyWith(sourceA: source);
  }
  if (args.containsKey('source_b')) {
    final source = _parseSource(args['source_b']);
    if (source == null) {
      return _failure('source_b must be CH1–CH4 or REF.');
    }
    settings = settings.copyWith(sourceB: source);
  }

  final visible = args.containsKey('visible') ? _asBool(args['visible']) : true;
  if (visible == null) {
    return _failure('visible must be a boolean.');
  }
  settings = settings.copyWith(visible: visible);

  if (args.containsKey('invert')) {
    final value = _asBool(args['invert']);
    if (value == null) return _failure('invert must be a boolean.');
    settings = settings.copyWith(invert: value);
  }
  if (args.containsKey('smoothing')) {
    final value = _asBool(args['smoothing']);
    if (value == null) return _failure('smoothing must be a boolean.');
    settings = settings.copyWith(smoothDerivative: value);
  }
  if (args.containsKey('remove_dc')) {
    final value = _asBool(args['remove_dc']);
    if (value == null) return _failure('remove_dc must be a boolean.');
    settings = settings.copyWith(removeIntegralDc: value);
  }
  if (args.containsKey('integral_reset')) {
    final value = _parseIntegralReset(args['integral_reset']);
    if (value == null) {
      return _failure('integral_reset must be record_start or trigger.');
    }
    settings = settings.copyWith(integralReset: value);
  }
  if (args.containsKey('negative_mode')) {
    final value = _parseNegativeMode(args['negative_mode']);
    if (value == null) {
      return _failure('negative_mode must be nan or clamp_to_zero.');
    }
    settings = settings.copyWith(sqrtNegativeMode: value);
  }
  if (args.containsKey('filter_type')) {
    final value = _parseFilterType(args['filter_type']);
    if (value == null) {
      return _failure(
        'filter_type must be low_pass, high_pass, band_pass or band_stop.',
      );
    }
    settings = settings.copyWith(filterType: value);
  }
  if (args.containsKey('cutoff_hz')) {
    final value = _asDouble(args['cutoff_hz']);
    if (value == null || !value.isFinite || value <= 0) {
      return _failure('cutoff_hz must be a positive number.');
    }
    settings = settings.copyWith(filterCutoffHz: value);
  }
  if (args.containsKey('high_cutoff_hz')) {
    final value = _asDouble(args['high_cutoff_hz']);
    if (value == null || !value.isFinite || value <= 0) {
      return _failure('high_cutoff_hz must be a positive number.');
    }
    settings = settings.copyWith(filterHighCutoffHz: value);
  }
  if (args.containsKey('filter_order')) {
    final value = _asInt(args['filter_order']);
    if (value == null || !const [2, 4, 6, 8].contains(value)) {
      return _failure('filter_order must be 2, 4, 6 or 8.');
    }
    settings = settings.copyWith(filterOrder: value);
  }
  if (args.containsKey('zero_phase')) {
    final value = _asBool(args['zero_phase']);
    if (value == null) return _failure('zero_phase must be a boolean.');
    settings = settings.copyWith(zeroPhase: value);
  }
  if (args.containsKey('equation')) {
    final value = args['equation']?.toString().trim();
    if (value == null || value.isEmpty) {
      return _failure('equation must be a non-empty expression.');
    }
    settings = settings.copyWith(equation: value);
  }

  final hasManualScale =
      args.containsKey('vdiv') || args.containsKey('voffset');
  if (args.containsKey('auto_scale')) {
    final value = _asBool(args['auto_scale']);
    if (value == null) return _failure('auto_scale must be a boolean.');
    settings = settings.copyWith(autoScale: value);
  } else if (hasManualScale) {
    settings = settings.copyWith(autoScale: false);
  }
  if (args.containsKey('vdiv')) {
    final value = _asDouble(args['vdiv']);
    if (value == null || !value.isFinite || value <= 0) {
      return _failure('vdiv must be a positive number.');
    }
    settings = settings.copyWith(manualVdiv: value);
  }
  if (args.containsKey('voffset')) {
    final value = _asDouble(args['voffset']);
    if (value == null || !value.isFinite) {
      return _failure('voffset must be a finite number.');
    }
    settings = settings.copyWith(manualVoffset: value);
  }

  access.writeSettings(index, settings);
  if (settings.visible) access.showTimeDomain?.call();

  final result = access.readResult(index);
  final errorSuffix = result?.error == null
      ? ''
      : ' The computation reported: ${result!.error}';
  final message = settings.visible
      ? 'M$slotNumber is now displayed as ${settings.operationSummary}.'
      : 'M$slotNumber was configured but is hidden.';
  return _slotResult(
    access: access,
    index: index,
    action: 'configure',
    message: '$message$errorSuffix',
  );
}

Map<String, dynamic> _listResult(MathTraceAccess access) {
  return <String, dynamic>{
    'success': true,
    'action': 'list',
    'slots': [for (var i = 0; i < 4; i++) _slotSummary(access, i)],
  };
}

Map<String, dynamic> _slotResult({
  required MathTraceAccess access,
  required int index,
  required String action,
  required String message,
}) {
  final settings = access.readSettings(index);
  final result = access.readResult(index);
  return <String, dynamic>{
    'success': true,
    'action': action,
    'slot': index + 1,
    'label': 'M${index + 1}',
    'settings': _settingsMap(settings),
    if (result != null) 'result': _resultMap(result),
    'slots': [for (var i = 0; i < 4; i++) _slotSummary(access, i)],
    'message': message,
  };
}

Map<String, dynamic> _slotSummary(MathTraceAccess access, int index) {
  final settings = access.readSettings(index);
  final result = access.readResult(index);
  return <String, dynamic>{
    'slot': index + 1,
    'label': 'M${index + 1}',
    'visible': settings.visible,
    'operation': _snake(settings.operation.name),
    'summary': settings.operationSummary,
    'has_data': result?.hasData ?? false,
    if (result?.error != null) 'error': result!.error,
  };
}

Map<String, dynamic> _settingsMap(MathTraceSettings settings) {
  return <String, dynamic>{
    'visible': settings.visible,
    'operation': _snake(settings.operation.name),
    'source_a': settings.sourceA.label,
    'source_b': settings.sourceB.label,
    'invert': settings.invert,
    'smoothing': settings.smoothDerivative,
    'remove_dc': settings.removeIntegralDc,
    'integral_reset': _snake(settings.integralReset.name),
    'negative_mode': _snake(settings.sqrtNegativeMode.name),
    'filter_type': _snake(settings.filterType.name),
    'cutoff_hz': settings.filterCutoffHz,
    'high_cutoff_hz': settings.filterHighCutoffHz,
    'filter_order': settings.filterOrder,
    'zero_phase': settings.zeroPhase,
    'equation': settings.equation,
    'auto_scale': settings.autoScale,
    'vdiv': settings.manualVdiv,
    'voffset': settings.manualVoffset,
  };
}

Map<String, dynamic> _resultMap(MathTraceResult result) {
  return <String, dynamic>{
    'unit': result.unit,
    'has_data': result.hasData,
    'points': result.data.points.length,
    'finite_samples': result.finiteSamples,
    'min': result.minValue,
    'max': result.maxValue,
    'mean': result.meanValue,
    'vdiv': result.vdiv,
    'offset': result.voffset,
    if (result.readouts.isNotEmpty)
      'readouts': [
        for (final readout in result.readouts)
          <String, dynamic>{
            'label': readout.label,
            'value': readout.value,
            'unit': readout.unit,
          },
      ],
    if (result.error != null) 'error': result.error,
  };
}

Map<String, dynamic> _failure(String message) => <String, dynamic>{
  'success': false,
  'error': message,
};

/// Converts a camelCase enum name to the snake_case form used by the schema.
String _snake(String name) => name.replaceAllMapped(
  RegExp(r'[A-Z]'),
  (match) => '_${match[0]!.toLowerCase()}',
);

enum _MathTraceAction { configure, setVisible, reset, list }

MathOperation? _parseOperation(Object? value) {
  if (value is! String) return null;
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
  return switch (key) {
    'add' || 'sum' => MathOperation.add,
    'subtract' || 'sub' || 'difference' => MathOperation.subtract,
    'multiply' || 'mul' || 'product' => MathOperation.multiply,
    'divide' || 'div' || 'ratio' => MathOperation.divide,
    'derivative' || 'differentiate' => MathOperation.derivative,
    'integral' || 'integrate' => MathOperation.integral,
    'square_root' || 'sqrt' => MathOperation.squareRoot,
    'filter' || 'digital_filter' => MathOperation.filter,
    'power' => MathOperation.power,
    'equation' || 'formula' => MathOperation.equation,
    _ => null,
  };
}

MathSource? _parseSource(Object? value) {
  if (value is! String) return null;
  return switch (value.trim().toUpperCase()) {
    'CH1' || '1' => MathSource.ch1,
    'CH2' || '2' => MathSource.ch2,
    'CH3' || '3' => MathSource.ch3,
    'CH4' || '4' => MathSource.ch4,
    'REF' || 'REF1' => MathSource.ref,
    _ => null,
  };
}

MathFilterType? _parseFilterType(Object? value) {
  if (value is! String) return null;
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
  return switch (key) {
    'low_pass' || 'lowpass' || 'lp' => MathFilterType.lowPass,
    'high_pass' || 'highpass' || 'hp' => MathFilterType.highPass,
    'band_pass' || 'bandpass' || 'bp' => MathFilterType.bandPass,
    'band_stop' || 'bandstop' || 'bs' || 'notch' => MathFilterType.bandStop,
    _ => null,
  };
}

MathIntegralReset? _parseIntegralReset(Object? value) {
  if (value is! String) return null;
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
  return switch (key) {
    'record_start' || 'start' => MathIntegralReset.recordStart,
    'trigger' => MathIntegralReset.trigger,
    _ => null,
  };
}

MathSqrtNegativeMode? _parseNegativeMode(Object? value) {
  if (value is! String) return null;
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
  return switch (key) {
    'nan' || 'break' || 'nan_break' => MathSqrtNegativeMode.nan,
    'clamp_to_zero' || 'clamp' || 'zero' => MathSqrtNegativeMode.clampToZero,
    _ => null,
  };
}

int? _asInt(Object? value) {
  if (value is num) {
    final number = value.toDouble();
    return number.isFinite ? number.round() : null;
  }
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.'));
  }
  return null;
}

bool? _asBool(Object? value) {
  if (value is bool) return value;
  if (value is String) {
    final text = value.trim().toLowerCase();
    if (text == 'true' || text == '1') return true;
    if (text == 'false' || text == '0') return false;
  }
  return null;
}
