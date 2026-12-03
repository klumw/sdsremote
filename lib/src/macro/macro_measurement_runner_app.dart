/// Headless execution of a measurement macro in the running application.
///
/// The runner never touches the Macro Editor. It lints the script, injects the
/// exact oscilloscope transport and trace-on commands, runs a fresh
/// [MacroEvaluator], restores the process-wide USB mode and returns typed
/// arrays for verification.
library;

import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import 'macro_ast.dart';
import 'macro_evaluator.dart';
import 'macro_linter.dart';
import 'macro_measurement.dart';
import 'macro_measurement_app.dart';
import 'macro_measurement_runner.dart';
import 'macro_siggen.dart';

/// Executes measurement macros for the Macro Agent.
class AppMacroMeasurementRunner {
  AppMacroMeasurementRunner({
    required this.readHost,
    required this.isUsb,
    required this.siggenConnector,
    this.measurementConnector = measureMacroWaveform,
    this.gainConnector = measureMacroGain,
    this.instrumentFactory,
    this.verticalScaleFit,
    this.delay,
    this.onLog,
    this.allowCommand,
    this.turnOffGeneratorOutput = true,
  });

  /// The configured oscilloscope address (network mode).
  final String Function() readHost;

  /// Whether the oscilloscope is connected over USBTMC.
  final bool Function() isUsb;

  /// Opens the configured signal generator for `connect(SIG, usb)` and for the
  /// final output-off safety step.
  final MacroSiggenConnector siggenConnector;

  final MacroMeasurementConnector measurementConnector;
  final MacroGainMeasurementConnector gainConnector;
  final MacroInstrumentFactory? instrumentFactory;
  final MacroVerticalScaleFit? verticalScaleFit;
  final Future<void> Function(Duration duration)? delay;
  final void Function(String message)? onLog;
  final bool Function(String command, String? device)? allowCommand;

  /// Whether the generator output is switched off after the run.
  final bool turnOffGeneratorOutput;

  /// Runs [request] and verifies its result arrays.
  Future<MacroMeasurementRunResult> run(
    MacroMeasurementRunRequest request,
  ) async {
    final started = DateTime.now();
    final script = request.script;
    final spec = request.spec;
    final lintErrors = <String>[
      for (final error in lintMacro(script))
        'Line ${error.line}: ${error.message}',
    ];
    if (lintErrors.isNotEmpty) {
      return MacroMeasurementRunResult.failure(
        error: 'The macro has lint errors.',
        lintErrors: lintErrors,
        expectedPoints: spec.expectedPoints,
        durationMs: DateTime.now().difference(started).inMilliseconds,
        script: script,
      );
    }

    final host = readHost().trim();
    final usb = isUsb();
    if (!usb && host.isEmpty) {
      return MacroMeasurementRunResult.failure(
        error: 'No oscilloscope address is configured.',
        expectedPoints: spec.expectedPoints,
        durationMs: DateTime.now().difference(started).inMilliseconds,
        script: script,
      );
    }

    final previousUsbMode = Vxi11Instrument.isUsbMode;
    final printOutput = <String>[];
    final warnings = <String>[];
    String? error;
    var cancelled = false;
    var complete = false;

    bool cancelledNow() {
      if (request.isCancelled?.call() != true) return false;
      cancelled = true;
      return true;
    }

    // A wait() or a vertical-scale fitting step must not delay a user cancel
    // until the next statement. Check the token in short slices.
    Future<void> cancellableDelay(Duration duration) async {
      final end = DateTime.now().add(duration);
      while (true) {
        if (cancelledNow()) {
          throw const MacroMeasurementException(
            'The measurement macro was cancelled.',
          );
        }
        final remaining = end.difference(DateTime.now());
        if (remaining <= Duration.zero) return;
        await Future<void>.delayed(
          remaining < const Duration(milliseconds: 100)
              ? remaining
              : const Duration(milliseconds: 100),
        );
      }
    }

    final evaluator = MacroEvaluator(
      instrument: null,
      onError: (message) {
        error ??= message;
      },
      isCancelled: cancelledNow,
      delay: delay ?? cancellableDelay,
      onLog: onLog ?? AppLogger().log,
      onPrint: printOutput.add,
      siggenConnector: siggenConnector,
      measurementConnector: measurementConnector,
      gainMeasurementConnector: gainConnector,
      verticalScaleFit: verticalScaleFit,
      instrumentFactory: instrumentFactory,
      allowCommand: allowCommand ?? _defaultCommandAllowed,
      maxStatements: spec.maxStatements,
      maxMeasurements: spec.maxMeasurements,
      deadline: started.add(spec.maxDuration),
    );

    var executedScript = script;
    try {
      final program = evaluator.parseSource(script);
      if (program == null) {
        return MacroMeasurementRunResult.failure(
          error: error ?? 'The macro could not be parsed.',
          expectedPoints: spec.expectedPoints,
          durationMs: DateTime.now().difference(started).inMilliseconds,
          script: script,
        );
      }
      final validationError = _validateProgram(program);
      if (validationError != null) {
        return MacroMeasurementRunResult.failure(
          error: validationError,
          expectedPoints: spec.expectedPoints,
          durationMs: DateTime.now().difference(started).inMilliseconds,
          script: script,
        );
      }
      final prelude = _buildPrelude(spec, host, usb);
      executedScript = '${_preludeText(spec, host, usb)}\n$script';
      complete = await evaluator.evaluate(
        Program(<Statement>[...prelude, ..._strippedStatements(program)]),
      );
    } on Object catch (e) {
      error ??= '$e';
    } finally {
      await evaluator.close();
      Vxi11Instrument.isUsbMode = previousUsbMode;
      if (spec.usesGenerator && turnOffGeneratorOutput) {
        final channel = spec.generatorChannel ?? 1;
        try {
          final session = await siggenConnector();
          await session.execute('OUTP$channel OFF');
          await session.close();
        } on Object catch (e) {
          warnings.add('Could not switch the generator output off: $e');
        }
      }
    }

    final values = Map<String, Object>.of(evaluator.rawVariables);
    final verification = verifyMacroMeasurementValues(
      values: values,
      mode: spec.mode,
      expectedX: spec.xValues,
      requiredArrays: spec.requiredArrays,
      optionalArrays: spec.optionalArrays,
    );
    warnings.addAll(verification.warnings);
    final timedOut = evaluator.timedOut;
    final ok =
        complete &&
        verification.verified &&
        !cancelled &&
        !timedOut &&
        error == null;
    return MacroMeasurementRunResult(
      ok: ok,
      verified: verification.verified,
      complete: complete,
      cancelled: cancelled,
      timedOut: timedOut,
      error: error,
      lintErrors: const <String>[],
      warnings: warnings,
      expectedPoints: spec.expectedPoints,
      measuredPoints: verification.measuredPoints,
      missingArrays: verification.missingArrays,
      lengthMismatches: verification.lengthMismatches,
      xValuesMatch: verification.xValuesMatch,
      values: values,
      printOutput: printOutput,
      durationMs: DateTime.now().difference(started).inMilliseconds,
      script: executedScript,
    );
  }

  /// Returns the statements of [program] without top-level oscilloscope
  /// `connect(...)` statements; the runner injects the configured transport.
  List<Statement> _strippedStatements(Program program) => <Statement>[
    for (final statement in program.statements)
      if (statement is! ConnectStmt || statement.device != null) statement,
  ];

  /// The statements that must precede the generated script.
  List<Statement> _buildPrelude(
    MacroMeasurementRunSpec spec,
    String host,
    bool usb,
  ) {
    final triggerChannel = spec.inputChannel ?? spec.outputChannel;
    final generatorChannel = spec.generatorChannel ?? 1;
    return <Statement>[
      ConnectStmt(usb ? null : host),
      for (final channel in spec.traceChannels) ScpiStmt('C$channel:TRA ON'),
      ScpiStmt('TRSE EDGE,SR,C$triggerChannel,HT,OFF'),
      const ScpiStmt('TRMD AUTO'),
      const AssignStmt('macroTriggerMode', QueryExpr('TRMD?')),
      AssertStmt(
        'Oscilloscope is running',
        BinaryExpr(
          BinaryExpr(Variable('macroTriggerMode'), '!=', StringLiteral('STOP')),
          '&&',
          BinaryExpr(
            Variable('macroTriggerMode'),
            '!=',
            StringLiteral('SINGLE'),
          ),
        ),
      ),
      if (spec.usesGenerator) ...<Statement>[
        const ConnectStmt(null, device: macroSignalGeneratorDevice),
        ScpiStmt(
          'OUTP$generatorChannel ON',
          device: macroSignalGeneratorDevice,
        ),
        AssignStmt(
          'macroOutpState',
          QueryExpr(
            'OUTP$generatorChannel?',
            device: macroSignalGeneratorDevice,
          ),
        ),
        const AssertStmt(
          'Generator output is on',
          BinaryExpr(Variable('macroOutpState'), '==', StringLiteral('1')),
        ),
      ],
      const WaitStmt(0.2),
    ];
  }

  String _preludeText(MacroMeasurementRunSpec spec, String host, bool usb) {
    final triggerChannel = spec.inputChannel ?? spec.outputChannel;
    final generatorChannel = spec.generatorChannel ?? 1;
    final buffer = StringBuffer()
      ..writeln(usb ? 'connect(usb)' : 'connect("$host")');
    for (final channel in spec.traceChannels) {
      buffer.writeln('cmd("C$channel:TRA ON")');
    }
    buffer
      ..writeln('cmd("TRSE EDGE,SR,C$triggerChannel,HT,OFF")')
      ..writeln('cmd("TRMD AUTO")')
      ..writeln('macroTriggerMode = query("TRMD?")')
      ..writeln(
        'assert("Oscilloscope is running", macroTriggerMode != "STOP" && '
        'macroTriggerMode != "SINGLE")',
      );
    if (spec.usesGenerator) {
      buffer
        ..writeln('connect(SIG, usb)')
        ..writeln('cmd(SIG, "OUTP$generatorChannel ON")')
        ..writeln('macroOutpState = query(SIG, "OUTP$generatorChannel?")')
        ..writeln('assert("Generator output is on", macroOutpState == "1")');
    }
    buffer.write('wait(0.2)');
    return buffer.toString();
  }

  /// Rejects constructs that are not allowed in a headless measurement run.
  String? _validateProgram(Program program) {
    for (final statement in program.statements) {
      final error = _validateStatement(statement, topLevel: true);
      if (error != null) return error;
    }
    return null;
  }

  String? _validateStatement(Statement statement, {required bool topLevel}) {
    if (statement is ConnectStmt) {
      if (statement.device == macroSignalGeneratorDevice) return null;
      if (!topLevel) {
        return 'connect(...) is not allowed inside a block in a measurement '
            'run.';
      }
      return null;
    }
    if (statement is AssignStmt && statement.value is ConnectExpr) {
      return 'Device handles are not allowed in a measurement run.';
    }
    if (statement is LoadProfileStmt) {
      return 'loadProfile(...) is not allowed in a measurement run.';
    }
    if (statement is WhileStmt) {
      return 'while loops are not allowed in a measurement run; use for.';
    }
    if (statement is IfStmt) {
      for (final child in statement.thenBody) {
        final error = _validateStatement(child, topLevel: false);
        if (error != null) return error;
      }
      final elseBody = statement.elseBody;
      if (elseBody != null) {
        for (final child in elseBody) {
          final error = _validateStatement(child, topLevel: false);
          if (error != null) return error;
        }
      }
      return null;
    }
    if (statement is ForStmt) {
      for (final child in statement.body) {
        final error = _validateStatement(child, topLevel: false);
        if (error != null) return error;
      }
      return null;
    }
    return null;
  }

  /// The default command filter for measurement runs.
  static bool _defaultCommandAllowed(String command, String? device) {
    var normalized = command.trim().toUpperCase();
    while (normalized.startsWith(':')) {
      normalized = normalized.substring(1);
    }
    const blocked = <String>[
      '*RST',
      '*SAV',
      '*REC',
      'SAVE',
      'RECALL',
      'DEL',
      'MASK',
      'LOAD',
      'PROF',
      'SYST:',
    ];
    for (final prefix in blocked) {
      if (normalized.startsWith(prefix)) return false;
    }
    return true;
  }
}
