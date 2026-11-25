import 'dart:math' as math;
import 'dart:typed_data';

import '../calculator/calc_ast.dart';
import '../calculator/calc_error.dart';
import '../calculator/calc_parser.dart';

/// Error raised while compiling or evaluating a waveform equation.
class MathEquationException implements Exception {
  const MathEquationException(this.message, {this.position});

  final String message;
  final int? position;

  @override
  String toString() =>
      position == null ? message : '$message (position $position)';
}

/// Result of [MathEquation.evaluate]; [error] is set instead of data when a
/// referenced channel is missing.
class MathEquationResult {
  const MathEquationResult({required this.values, this.error});

  final Float64List values;
  final String? error;
}

/// Sandboxed per-sample equation evaluator for waveform Math traces.
///
/// Variables: `CH1`–`CH4` and `REF` (case-insensitive), `t` (seconds), and the
/// constants `pi`, `π`, `tau` and `e`. Functions are whitelisted; the
/// whole-trace functions `mean`, `integral`, `derivative`, `rms` and the
/// one-argument forms of `min`/`max` accept a channel name and are computed
/// once per evaluation, not per sample.
class MathEquation {
  MathEquation._(this.source, this._root, this._unit, this.referencedChannels);

  final String source;
  final CalcNode _root;
  final String _unit;

  /// Channel keys (`ch1`…`ch4`, `ref`) used by the equation.
  final Set<String> referencedChannels;

  /// Display unit inferred from the outermost operation.
  String get unit => _unit;

  static const int maxSourceLength = 512;
  static const int maxNodes = 128;
  static const int maxDepth = 32;

  static final Map<String, MathEquation> _cache = {};

  /// Parses and validates [source] once; repeated compiles are cached.
  static MathEquation compile(String source) {
    final key = source.trim();
    final cached = _cache[key];
    if (cached != null) return cached;
    final equation = _compile(key);
    if (_cache.length >= 32) _cache.clear();
    _cache[key] = equation;
    return equation;
  }

  /// Evaluates the equation on the given time axis.
  ///
  /// [channelValues] must contain a `Float64List` of the same length as
  /// [times] for every channel in [referencedChannels]. Non-finite results
  /// mark gaps in the trace.
  MathEquationResult evaluate({
    required Float64List times,
    required Map<String, Float64List> channelValues,
  }) {
    final n = times.length;
    for (final key in referencedChannels) {
      final values = channelValues[key];
      if (values == null) {
        return MathEquationResult(
          values: Float64List(0),
          error: '${_channelLabel(key)} has no data.',
        );
      }
      if (values.length != n) {
        return MathEquationResult(
          values: Float64List(0),
          error: 'The equation operands do not share a time grid.',
        );
      }
    }

    final prepass = _Prepass(times, channelValues);
    prepass.collect(_root);
    final output = Float64List(n);
    final frame = _Frame(times, channelValues, prepass);
    for (var i = 0; i < n; i++) {
      final value = frame.evaluate(_root, i);
      output[i] = value.isFinite ? value : double.nan;
    }
    return MathEquationResult(values: output);
  }

  static MathEquation _compile(String source) {
    if (source.isEmpty) {
      throw const MathEquationException('Enter an expression.');
    }
    if (source.length > maxSourceLength) {
      throw const MathEquationException(
        'The expression is too long (maximum 512 characters).',
      );
    }

    final CalcNode root;
    try {
      final statements = CalcParser.parse(source).parseProgram();
      if (statements.length != 1) {
        throw const MathEquationException('Enter exactly one expression.');
      }
      root = statements.single;
    } on CalcException catch (error) {
      throw MathEquationException(error.message, position: error.position);
    }

    final validator = _Validator();
    validator.visit(root, 0);
    final unit = _inferUnit(root);
    return MathEquation._(source, root, unit, validator.references);
  }
}

const Set<String> _channelKeys = {'ch1', 'ch2', 'ch3', 'ch4', 'ref'};

String? _channelKey(String name) {
  final lower = name.toLowerCase();
  return _channelKeys.contains(lower) ? lower : null;
}

String _channelLabel(String key) => key == 'ref' ? 'REF' : key.toUpperCase();

String _inferUnit(CalcNode root) {
  if (root is CalcCallNode) {
    final name = root.name.toLowerCase();
    if (name == 'derivative') return 'V/s';
    if (name == 'integral') return 'V·s';
    if (name == 'sqrt') return '√V';
  }
  return 'V';
}

const Set<String> _traceFunctions = {'mean', 'integral', 'derivative', 'rms'};

const Set<String> _functions1 = {
  'abs',
  'sqrt',
  'cbrt',
  'sin',
  'cos',
  'tan',
  'asin',
  'acos',
  'atan',
  'sinh',
  'cosh',
  'tanh',
  'exp',
  'ln',
  'log10',
  'log2',
  'sign',
  'floor',
  'ceil',
  'round',
  'trunc',
  'frac',
};

const Set<String> _functions2 = {'atan2', 'hypot', 'mod'};

String? _traceFunctionName(CalcCallNode node) {
  final name = node.name.toLowerCase();
  if (_traceFunctions.contains(name) ||
      ((name == 'min' || name == 'max') && node.arguments.length == 1)) {
    return name;
  }
  return null;
}

class _Validator {
  final Set<String> references = {};

  void visit(CalcNode node, int depth) {
    if (depth > MathEquation.maxDepth) {
      throw MathEquationException(
        'The expression is nested too deeply (maximum ${MathEquation.maxDepth}).',
        position: node.position,
      );
    }
    switch (node) {
      case CalcNumberNode():
        return;
      case CalcNameNode(:final name):
        final channel = _channelKey(name);
        if (channel != null) {
          references.add(channel);
          return;
        }
        if (const {'t', 'pi', 'π', 'tau', 'e'}.contains(name.toLowerCase())) {
          return;
        }
        throw MathEquationException(
          'Unknown name "$name"; use CH1–CH4, REF, t, pi or tau.',
          position: node.position,
        );
      case CalcUnaryNode(:final operator, :final operand):
        if (!const {'+', '-', 'sqrt', 'cbrt'}.contains(operator)) {
          throw MathEquationException(
            'Unary operator "$operator" is not supported.',
            position: node.position,
          );
        }
        visit(operand, depth + 1);
      case CalcBinaryNode(:final operator, :final left, :final right):
        if (!const {'+', '-', '*', '/', '^', 'mod'}.contains(operator)) {
          throw MathEquationException(
            'Operator "$operator" is not supported.',
            position: node.position,
          );
        }
        visit(left, depth + 1);
        visit(right, depth + 1);
      case CalcCallNode():
        _visitCall(node, depth);
      case CalcListNode():
        throw MathEquationException(
          'Lists are not supported in Math equations.',
          position: node.position,
        );
      case CalcIndexNode():
        throw MathEquationException(
          'Indexing is not supported in Math equations.',
          position: node.position,
        );
      case CalcPostfixNode():
        throw MathEquationException(
          'Postfix operators are not supported in Math equations.',
          position: node.position,
        );
      case CalcAssignmentNode():
        throw MathEquationException(
          'Assignments are not supported in Math equations.',
          position: node.position,
        );
      case CalcFunctionDefinitionNode():
        throw MathEquationException(
          'Function definitions are not supported in Math equations.',
          position: node.position,
        );
    }
  }

  void _visitCall(CalcCallNode node, int depth) {
    final name = node.name.toLowerCase();
    final traceName = _traceFunctionName(node);
    if (traceName != null) {
      if (node.arguments.length != 1) {
        throw MathEquationException(
          '$traceName() expects one channel name.',
          position: node.position,
        );
      }
      final argument = node.arguments.single;
      if (argument is! CalcNameNode || _channelKey(argument.name) == null) {
        throw MathEquationException(
          '$traceName() expects a channel name (CH1–CH4 or REF).',
          position: node.position,
        );
      }
      references.add(_channelKey(argument.name)!);
      return;
    }

    if (_functions1.contains(name)) {
      _expectArity(node, 1);
      visit(node.arguments.single, depth + 1);
      return;
    }
    if (_functions2.contains(name)) {
      _expectArity(node, 2);
      for (final argument in node.arguments) {
        visit(argument, depth + 1);
      }
      return;
    }
    if (name == 'clamp') {
      _expectArity(node, 3);
      for (final argument in node.arguments) {
        visit(argument, depth + 1);
      }
      return;
    }
    if ((name == 'min' || name == 'max') && node.arguments.length == 2) {
      for (final argument in node.arguments) {
        visit(argument, depth + 1);
      }
      return;
    }
    throw MathEquationException(
      'Unknown function "$name".',
      position: node.position,
    );
  }

  void _expectArity(CalcCallNode node, int arity) {
    if (node.arguments.length != arity) {
      throw MathEquationException(
        '${node.name}() expects $arity argument${arity == 1 ? '' : 's'}.',
        position: node.position,
      );
    }
  }
}

/// Precomputed whole-trace results, keyed by call-node identity.
class _Prepass {
  _Prepass(this.times, this.channels);

  final Float64List times;
  final Map<String, Float64List> channels;
  final Map<CalcCallNode, Float64List> buffers = {};
  final Map<CalcCallNode, double> scalars = {};

  void collect(CalcNode node) {
    switch (node) {
      case CalcCallNode():
        for (final argument in node.arguments) {
          collect(argument);
        }
        final traceName = _traceFunctionName(node);
        if (traceName == null) return;
        final argument = node.arguments.single as CalcNameNode;
        final values = channels[_channelKey(argument.name)!]!;
        switch (traceName) {
          case 'integral':
            buffers[node] = _integral(times, values);
          case 'derivative':
            buffers[node] = _derivative(times, values);
          case 'mean':
            scalars[node] = _mean(values);
          case 'rms':
            scalars[node] = _rms(values);
          case 'min':
            scalars[node] = _minimum(values);
          case 'max':
            scalars[node] = _maximum(values);
        }
      case CalcUnaryNode(:final operand):
        collect(operand);
      case CalcBinaryNode(:final left, :final right):
        collect(left);
        collect(right);
      case CalcNumberNode():
      case CalcNameNode():
      case CalcListNode():
      case CalcIndexNode():
      case CalcPostfixNode():
      case CalcAssignmentNode():
      case CalcFunctionDefinitionNode():
        return;
    }
  }
}

class _Frame {
  _Frame(this.times, this.channels, this.prepass);

  final Float64List times;
  final Map<String, Float64List> channels;
  final _Prepass prepass;

  double evaluate(CalcNode node, int index) {
    switch (node) {
      case CalcNumberNode(:final value):
        return value;
      case CalcNameNode(:final name):
        return _nameValue(name, index);
      case CalcUnaryNode(:final operator, :final operand):
        final value = evaluate(operand, index);
        return switch (operator) {
          '+' => value,
          '-' => -value,
          'sqrt' => value < 0 ? double.nan : math.sqrt(value),
          'cbrt' => _cbrt(value),
          _ => double.nan,
        };
      case CalcBinaryNode(:final operator, :final left, :final right):
        final a = evaluate(left, index);
        final b = evaluate(right, index);
        return _binary(operator, a, b);
      case CalcCallNode():
        final buffer = prepass.buffers[node];
        if (buffer != null) return buffer[index];
        final scalar = prepass.scalars[node];
        if (scalar != null) return scalar;
        final arguments = [
          for (final argument in node.arguments) evaluate(argument, index),
        ];
        return _call(node.name.toLowerCase(), arguments);
      case CalcListNode():
      case CalcIndexNode():
      case CalcPostfixNode():
      case CalcAssignmentNode():
      case CalcFunctionDefinitionNode():
        return double.nan;
    }
  }

  double _nameValue(String name, int index) {
    final channel = _channelKey(name);
    if (channel != null) return channels[channel]![index];
    switch (name.toLowerCase()) {
      case 't':
        return times[index];
      case 'pi' || 'π':
        return math.pi;
      case 'tau':
        return 2 * math.pi;
      case 'e':
        return math.e;
      default:
        return double.nan;
    }
  }
}

double _binary(String operator, double a, double b) {
  final value = switch (operator) {
    '+' => a + b,
    '-' => a - b,
    '*' => a * b,
    '/' => b == 0 ? double.nan : a / b,
    '^' => a == 0 && b < 0 ? double.nan : math.pow(a, b).toDouble(),
    'mod' => b == 0 ? double.nan : a - b * (a / b).floorToDouble(),
    _ => double.nan,
  };
  return value.isFinite ? value : double.nan;
}

double _call(String name, List<double> a) {
  switch (name) {
    case 'abs':
      return a[0].abs();
    case 'sqrt':
      return a[0] < 0 ? double.nan : math.sqrt(a[0]);
    case 'cbrt':
      return _cbrt(a[0]);
    case 'sin':
      return math.sin(a[0]);
    case 'cos':
      return math.cos(a[0]);
    case 'tan':
      return math.tan(a[0]);
    case 'asin':
      return a[0].abs() <= 1 ? math.asin(a[0]) : double.nan;
    case 'acos':
      return a[0].abs() <= 1 ? math.acos(a[0]) : double.nan;
    case 'atan':
      return math.atan(a[0]);
    case 'sinh':
      return _sinh(a[0]);
    case 'cosh':
      return _cosh(a[0]);
    case 'tanh':
      return _tanh(a[0]);
    case 'exp':
      return math.exp(a[0]);
    case 'ln':
      return a[0] > 0 ? math.log(a[0]) : double.nan;
    case 'log10':
      return a[0] > 0 ? math.log(a[0]) / math.ln10 : double.nan;
    case 'log2':
      return a[0] > 0 ? math.log(a[0]) / math.ln2 : double.nan;
    case 'sign':
      return a[0] > 0 ? 1 : (a[0] < 0 ? -1 : 0);
    case 'floor':
      return a[0].floorToDouble();
    case 'ceil':
      return a[0].ceilToDouble();
    case 'round':
      return a[0].roundToDouble();
    case 'trunc':
      return a[0].truncateToDouble();
    case 'frac':
      return a[0] - a[0].truncateToDouble();
    case 'atan2':
      return math.atan2(a[0], a[1]);
    case 'hypot':
      return math.sqrt(a[0] * a[0] + a[1] * a[1]);
    case 'mod':
      return a[1] == 0
          ? double.nan
          : a[0] - a[1] * (a[0] / a[1]).floorToDouble();
    case 'min':
      return math.min(a[0], a[1]);
    case 'max':
      return math.max(a[0], a[1]);
    case 'clamp':
      return a[0].clamp(a[1], a[2]).toDouble();
    default:
      return double.nan;
  }
}

double _cbrt(double value) {
  if (!value.isFinite) return double.nan;
  final magnitude = math.pow(value.abs(), 1 / 3).toDouble();
  return value < 0 ? -magnitude : magnitude;
}

double _sinh(double value) => (math.exp(value) - math.exp(-value)) / 2;

double _cosh(double value) => (math.exp(value) + math.exp(-value)) / 2;

double _tanh(double value) {
  final positive = math.exp(value);
  final negative = math.exp(-value);
  return (positive - negative) / (positive + negative);
}

Float64List _integral(Float64List times, Float64List values) {
  final out = Float64List(values.length)
    ..fillRange(0, values.length, double.nan);
  var accumulator = 0.0;
  out[0] = 0;
  for (var i = 1; i < values.length; i++) {
    final dt = times[i] - times[i - 1];
    if (!values[i].isFinite || !values[i - 1].isFinite || dt <= 0) {
      out[i] = double.nan;
      continue;
    }
    accumulator += 0.5 * (values[i - 1] + values[i]) * dt;
    out[i] = accumulator.isFinite ? accumulator : double.nan;
  }
  return out;
}

Float64List _derivative(Float64List times, Float64List values) {
  final n = values.length;
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final int left;
    final int right;
    if (i == 0) {
      left = 0;
      right = 1;
    } else if (i == n - 1) {
      left = n - 2;
      right = n - 1;
    } else {
      left = i - 1;
      right = i + 1;
    }
    if (!values[left].isFinite || !values[right].isFinite) {
      out[i] = double.nan;
      continue;
    }
    final dt = times[right] - times[left];
    out[i] = dt > 0 ? (values[right] - values[left]) / dt : double.nan;
  }
  return out;
}

double _mean(Float64List values) {
  var sum = 0.0;
  var count = 0;
  for (final value in values) {
    if (!value.isFinite) continue;
    sum += value;
    count++;
  }
  return count == 0 ? double.nan : sum / count;
}

double _rms(Float64List values) {
  var sum = 0.0;
  var count = 0;
  for (final value in values) {
    if (!value.isFinite) continue;
    sum += value * value;
    count++;
  }
  return count == 0 ? double.nan : math.sqrt(sum / count);
}

double _minimum(Float64List values) {
  var result = double.infinity;
  for (final value in values) {
    if (value.isFinite && value < result) result = value;
  }
  return result.isFinite ? result : double.nan;
}

double _maximum(Float64List values) {
  var result = double.negativeInfinity;
  for (final value in values) {
    if (value.isFinite && value > result) result = value;
  }
  return result.isFinite ? result : double.nan;
}
