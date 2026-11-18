/// Safe formula engine for arbitrary-waveform shapes.
///
/// A formula is parsed once with the engineering-calculator grammar and then
/// evaluated per sample. Only pure arithmetic and a whitelist of math
/// functions are accepted; assignments, units, lists, loops and special forms
/// are rejected so a waveform formula cannot execute expensive or stateful
/// calculator operations.
library;

import '../calculator/calc_ast.dart';
import '../calculator/calc_engine.dart';
import '../calculator/calc_error.dart';
import '../calculator/calc_format.dart';
import '../calculator/calc_parser.dart';
import '../calculator/calc_value.dart';

/// A formula that cannot be compiled or evaluated.
class ArbFormulaException implements Exception {
  const ArbFormulaException(this.message, {this.position});

  final String message;
  final int? position;

  @override
  String toString() =>
      position == null ? message : '$message (position $position)';
}

/// A compiled periodic waveform formula.
///
/// Variables:
/// * `x` — normalized phase in `[0, 1)`, where 0 is the start of the period.
/// * `t` — time in seconds inside one period, `t = x / f`.
/// * `f` — fundamental frequency in Hz.
///
/// Constants: `pi`, `π`, `tau`.
class ArbFormula {
  ArbFormula._({
    required this.source,
    required CalcNode node,
    required CalcEngine engine,
    required this.names,
    required this.functionNames,
  }) : _node = node,
       _engine = engine;

  static const int maxSourceLength = 512;
  static const int maxAstNodes = 128;
  static const int maxAstDepth = 32;

  static const Set<String> variables = {'t', 'x', 'f'};
  static const Set<String> constants = {'pi', 'π', 'tau'};

  /// Math functions that are safe to evaluate for every sample.
  static const Set<String> allowedFunctions = {
    'sin',
    'cos',
    'tan',
    'asin',
    'acos',
    'atan',
    'atan2',
    'sinh',
    'cosh',
    'tanh',
    'exp',
    'ln',
    'log',
    'log10',
    'log2',
    'sqrt',
    'cbrt',
    'abs',
    'sign',
    'floor',
    'ceil',
    'round',
    'trunc',
    'frac',
    'min',
    'max',
    'mod',
    'clamp',
    'hypot',
  };

  final String source;
  final CalcNode _node;
  final CalcEngine _engine;

  /// Names used by the formula, including constants such as `pi`.
  final Set<String> names;

  /// Whitelisted functions used by the formula.
  final Set<String> functionNames;

  bool get usesTimeVariable => names.contains('t');
  bool get usesFrequencyVariable => names.contains('f');
  bool get usesPhaseVariable => names.contains('x');

  /// Compiles [source] and validates every AST node.
  static ArbFormula compile(String source) {
    final normalized = _normalize(source);
    if (normalized.trim().isEmpty) {
      throw const ArbFormulaException('Enter a waveform formula');
    }
    if (normalized.length > maxSourceLength) {
      throw const ArbFormulaException(
        'The formula is too long (maximum $maxSourceLength characters)',
      );
    }

    final List<CalcNode> statements;
    try {
      statements = CalcParser.parse(normalized).parseProgram();
    } on CalcException catch (error) {
      throw ArbFormulaException(error.message, position: error.position);
    } on FormatException catch (error) {
      throw ArbFormulaException(error.message);
    }
    if (statements.isEmpty) {
      throw const ArbFormulaException('Enter a waveform formula');
    }
    if (statements.length != 1) {
      throw const ArbFormulaException(
        'Use one expression without statements or assignments',
      );
    }

    final node = statements.single;
    final names = <String>{};
    final functionNames = <String>{};
    var nodeCount = 0;

    void visit(CalcNode current, int depth) {
      if (depth > maxAstDepth) {
        throw const ArbFormulaException('The formula is nested too deeply');
      }
      nodeCount++;
      if (nodeCount > maxAstNodes) {
        throw const ArbFormulaException('The formula is too complex');
      }
      switch (current) {
        case CalcNumberNode():
          return;
        case CalcNameNode():
          final name = current.name;
          if (!variables.contains(name) && !constants.contains(name)) {
            throw ArbFormulaException(
              'Unknown name "$name"; use t, x, f, pi or tau',
              position: current.position,
            );
          }
          names.add(name);
        case CalcUnaryNode():
          if (current.operator != '+' && current.operator != '-') {
            throw ArbFormulaException(
              'Unary operator "${current.operator}" is not supported; '
              'use sqrt(...) or cbrt(...)',
              position: current.position,
            );
          }
          visit(current.operand, depth + 1);
        case CalcBinaryNode():
          if (!const {
            '+',
            '-',
            '*',
            '/',
            '^',
            'mod',
          }.contains(current.operator)) {
            throw ArbFormulaException(
              'Operator "${current.operator}" is not supported',
              position: current.position,
            );
          }
          visit(current.left, depth + 1);
          visit(current.right, depth + 1);
        case CalcCallNode():
          if (!allowedFunctions.contains(current.name)) {
            throw ArbFormulaException(
              'Function "${current.name}" is not supported',
              position: current.position,
            );
          }
          functionNames.add(current.name);
          for (final argument in current.arguments) {
            visit(argument, depth + 1);
          }
        case CalcListNode():
          throw ArbFormulaException(
            'Lists are not supported in waveform formulas',
            position: current.position,
          );
        case CalcIndexNode():
          throw ArbFormulaException(
            'Indexing is not supported in waveform formulas',
            position: current.position,
          );
        case CalcPostfixNode():
          throw ArbFormulaException(
            'Postfix operators are not supported in waveform formulas',
            position: current.position,
          );
        case CalcAssignmentNode():
          throw ArbFormulaException(
            'Assignments are not supported in waveform formulas',
            position: current.position,
          );
        case CalcFunctionDefinitionNode():
          throw ArbFormulaException(
            'Function definitions are not supported in waveform formulas',
            position: current.position,
          );
      }
    }

    visit(node, 0);

    final engine = CalcEngine(
      settings: const CalcFormatSettings(angleMode: CalcAngleMode.radians),
    );
    return ArbFormula._(
      source: normalized,
      node: node,
      engine: engine,
      names: Set.unmodifiable(names),
      functionNames: Set.unmodifiable(functionNames),
    );
  }

  /// Evaluates one sample. [t] is in seconds, [x] is the normalized phase and
  /// [frequencyHz] is the fundamental frequency.
  double evaluate({
    required double t,
    required double x,
    required double frequencyHz,
  }) {
    _engine.variables['t'] = CalcQuantity.number(t);
    _engine.variables['x'] = CalcQuantity.number(x);
    _engine.variables['f'] = CalcQuantity.number(frequencyHz);

    final CalcValue value;
    try {
      value = _engine.evaluateAst(_node);
    } on CalcException catch (error) {
      throw ArbFormulaException(error.message, position: error.position);
    }

    if (value is! CalcQuantity) {
      throw const ArbFormulaException('The formula must return a number');
    }
    if (!value.isReal) {
      throw const ArbFormulaException(
        'The formula must return a real number, not a complex value',
      );
    }
    if (!value.isDimensionless) {
      throw const ArbFormulaException(
        'The formula must be dimensionless; remove units such as V or s',
      );
    }
    final result = value.si.re;
    if (!result.isFinite) {
      throw const ArbFormulaException(
        'The formula produced a non-finite value',
      );
    }
    return result;
  }

  static String _normalize(String source) {
    var text = source.trim();

    // Accept "y(t) = ..." and "y = ..." as used in textbooks.
    text = text.replaceFirst(
      RegExp(r'^\s*\(?\s*y\s*(?:\(\s*t\s*\))?\s*=\s*'),
      '',
    );

    // Light LaTeX normalization, so a formula copied from chat works.
    text = text
        .replaceAll(r'$', '')
        .replaceAll(r'\sin', 'sin')
        .replaceAll(r'\cos', 'cos')
        .replaceAll(r'\tan', 'tan')
        .replaceAll(r'\pi', 'pi')
        .replaceAll(r'\cdot', '*')
        .replaceAll(r'\left', '')
        .replaceAll(r'\right', '')
        .replaceAll(r'\,', ' ')
        .replaceAll(r'\;', ' ')
        .replaceAll(r'\!', '')
        .replaceAll(RegExp(r'\^\{([^}]*)\}'), r'^($1)')
        .replaceAll(RegExp(r'_\{([^}]*)\}'), r'_($1)');

    // The calculator treats "ft" as one identifier; split the common
    // single-letter variable products used in textbook formulas.
    text = text.replaceAllMapped(RegExp(r'π(?=[A-Za-z])'), (_) => 'π*');
    text = text.replaceAllMapped(RegExp(r'\b(ft|tf|fx|xf|tx|xt)\b'), (match) {
      final pair = match.group(1)!;
      return '${pair[0]}*${pair[1]}';
    });

    // Drop one unmatched closing parenthesis left by an outer wrapper.
    var depth = 0;
    var extraClosing = 0;
    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      if (char == '(') depth++;
      if (char == ')') {
        depth--;
        if (depth < 0) extraClosing++;
      }
    }
    if (extraClosing == 1 && text.endsWith(')')) {
      text = text.substring(0, text.length - 1);
    }

    return text.trim();
  }
}
