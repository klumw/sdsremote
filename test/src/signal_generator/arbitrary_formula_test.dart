import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_formula.dart';

void main() {
  group('ArbFormula', () {
    test('evaluates the third-harmonic example', () {
      final formula = ArbFormula.compile(
        r'y(t)=\sin(2\pi ft)+0.2\sin(6\pi ft)',
      );

      expect(formula.usesTimeVariable, isTrue);
      expect(formula.usesFrequencyVariable, isTrue);
      expect(formula.usesPhaseVariable, isFalse);
      expect(
        formula.evaluate(t: 0.00025, x: 0.25, frequencyHz: 1000),
        closeTo(0.8, 1e-9),
      );
    });

    test('accepts the textbook outer-parenthesis form', () {
      final formula = ArbFormula.compile(
        r'(y(t)=\sin(2\pi ft)+0.2\sin(6\pi ft))',
      );
      expect(
        formula.evaluate(t: 0.00025, x: 0.25, frequencyHz: 1000),
        closeTo(0.8, 1e-9),
      );
    });

    test('accepts the Unicode pi shorthand without spaces', () {
      final formula = ArbFormula.compile('sin(2πft) + 0.2sin(6πft)');
      expect(
        formula.evaluate(t: 0.00025, x: 0.25, frequencyHz: 1000),
        closeTo(0.8, 1e-9),
      );
    });

    test('accepts x as normalized phase', () {
      final formula = ArbFormula.compile('sin(2*pi*x)');
      expect(
        formula.evaluate(t: 0, x: 0.25, frequencyHz: 1000),
        closeTo(1, 1e-9),
      );
      expect(formula.usesPhaseVariable, isTrue);
    });

    test('the sawtooth example is an exact rising ramp', () {
      final formula = ArbFormula.compile('2*x - 1');

      expect(formula.usesPhaseVariable, isTrue);
      for (final x in const [0.0, 0.25, 0.5, 0.75]) {
        expect(
          formula.evaluate(t: x / 1000, x: x, frequencyHz: 1000),
          closeTo(2 * x - 1, 1e-9),
        );
      }
    });

    test('supports pi, tau and whitelisted functions', () {
      final formula = ArbFormula.compile(
        'sin(pi/2) + cos(tau) + abs(-1) + min(2, 3)',
      );
      expect(
        formula.evaluate(t: 0, x: 0, frequencyHz: 1000),
        closeTo(1 + 1 + 1 + 2, 1e-9),
      );
      expect(formula.functionNames, containsAll(['sin', 'cos', 'abs', 'min']));
    });

    test('rejects assignments', () {
      expect(
        () => ArbFormula.compile('x = sin(t)'),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects units', () {
      expect(
        () => ArbFormula.compile('3 V'),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects unsupported functions', () {
      expect(
        () => ArbFormula.compile('integrate(sin(t), 0, 1)'),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects unknown names', () {
      expect(
        () => ArbFormula.compile('sin(2*pi*f*t) + q'),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects multiple statements', () {
      expect(
        () => ArbFormula.compile('sin(t); cos(t)'),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects complex results', () {
      final formula = ArbFormula.compile('sqrt(-1)');
      expect(
        () => formula.evaluate(t: 0, x: 0, frequencyHz: 1000),
        throwsA(isA<ArbFormulaException>()),
      );
    });

    test('rejects a too-long source', () {
      final source = List.filled(ArbFormula.maxSourceLength + 1, 't').join();
      expect(
        () => ArbFormula.compile(source),
        throwsA(isA<ArbFormulaException>()),
      );
    });
  });
}
