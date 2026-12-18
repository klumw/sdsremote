/// Headless execution of a measurement macro in the running application.
///
/// The runner never touches the Macro Editor. It lints the script, injects the
/// exact oscilloscope transport and trace-on commands, runs a fresh
/// [MacroEvaluator], restores the process-wide USB mode and returns typed
/// arrays for verification.
library;

import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import '../waveform/clock_detection.dart' show formatScpiTimebase;
import 'macro_ast.dart';
import 'macro_evaluator.dart';
import 'macro_linter.dart';
import 'macro_measurement.dart';
import 'macro_measurement_app.dart';
import 'macro_measurement_runner.dart';
import 'macro_print_formatter.dart' show formatMacroScpiNumber;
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
    this.asetSettle = const Duration(seconds: 10),
    this.audioAnalysisConnector = measureMacroAudioAnalysis,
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

  /// Settle time after Auto Setup (ASET) in the prelude.
  final Duration asetSettle;

  /// Opens the read-only session used by the `analyze(...)` builtin.
  final MacroAudioAnalysisConnector audioAnalysisConnector;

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
    var rawValues = const <String, Object>{};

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
      audioAnalysisConnector: audioAnalysisConnector,
      verticalScaleFit: verticalScaleFit,
      instrumentFactory: instrumentFactory,
      allowCommand: spec.nonInvasive
          ? (command, device) => false
          : (allowCommand ?? _defaultCommandAllowed),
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
      final validationError = _validateProgram(
        program,
        nonInvasive: spec.nonInvasive,
      );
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
      rawValues = Map<String, Object>.of(evaluator.rawVariables);
      if (spec.restoreDeviceState) {
        await _restoreScopeState(evaluator, spec, rawValues, warnings);
      }
      await evaluator.close();
      Vxi11Instrument.isUsbMode = previousUsbMode;
      if (spec.usesGenerator &&
          (turnOffGeneratorOutput || spec.restoreDeviceState)) {
        final channel = spec.generatorChannel ?? 1;
        try {
          final session = await siggenConnector();
          if (spec.restoreDeviceState) {
            await _restoreGeneratorState(session, channel, rawValues, warnings);
          }
          if (turnOffGeneratorOutput) {
            await session.execute('OUTP$channel OFF');
          }
          await session.close();
        } on Object catch (e) {
          warnings.add('Could not restore the generator state: $e');
        }
      }
    }

    final values = Map<String, Object>.of(rawValues)
      ..removeWhere((key, _) => key.startsWith('macroSaved'));
    final analyses = evaluator.analysisResults;
    final isAnalysis =
        spec.mode == MacroMeasurementMode.audioAnalysis || spec.nonInvasive;
    MacroMeasurementVerification? verification;
    MacroAnalysisVerification? analysisVerification;
    if (isAnalysis) {
      analysisVerification = verifyMacroAnalysisResults(
        analyses: analyses,
        requiredTools: spec.requiredAnalyses,
      );
      warnings.addAll(analysisVerification.warnings);
    } else {
      verification = verifyMacroMeasurementValues(
        values: values,
        mode: spec.mode,
        expectedX: spec.xValues,
        requiredArrays: spec.requiredArrays,
        optionalArrays: spec.optionalArrays,
      );
      warnings.addAll(verification.warnings);
    }
    final verified = analysisVerification?.verified ?? verification!.verified;
    final timedOut = evaluator.timedOut;
    final ok = complete && verified && !cancelled && !timedOut && error == null;
    final resolvedError =
        error ??
        (isAnalysis && !verified
            ? 'The macro did not run the required analyses.'
            : null);
    return MacroMeasurementRunResult(
      ok: ok,
      verified: verified,
      complete: complete,
      cancelled: cancelled,
      timedOut: timedOut,
      error: resolvedError,
      lintErrors: const <String>[],
      warnings: warnings,
      expectedPoints: spec.expectedPoints,
      measuredPoints: verification?.measuredPoints ?? analyses.length,
      missingArrays: verification?.missingArrays ?? const <String>[],
      lengthMismatches: verification?.lengthMismatches ?? const <String, int>{},
      xValuesMatch: isAnalysis ? verified : verification!.xValuesMatch,
      values: values,
      printOutput: printOutput,
      durationMs: DateTime.now().difference(started).inMilliseconds,
      script: executedScript,
      analyses: analyses,
      missingAnalyses:
          analysisVerification?.missingAnalyses ?? const <String>[],
      failedAnalyses: analysisVerification?.failedAnalyses ?? const <String>[],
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
    if (spec.nonInvasive) {
      return <Statement>[ConnectStmt(usb ? null : host)];
    }
    final triggerChannel = spec.inputChannel ?? spec.outputChannel;
    final generatorChannel = spec.generatorChannel ?? 1;
    final asetWaitSeconds = asetSettle.inMilliseconds / 1000.0;
    return <Statement>[
      ConnectStmt(usb ? null : host),
      if (spec.restoreDeviceState) ...<Statement>[
        const AssignStmt('macroSavedTdiv', QueryExpr('TDIV?')),
        for (final channel in spec.traceChannels) ...<Statement>[
          AssignStmt('macroSavedVdiv$channel', QueryExpr('C$channel:VDIV?')),
          AssignStmt('macroSavedOfst$channel', QueryExpr('C$channel:OFST?')),
        ],
      ],
      for (final channel in spec.traceChannels) ScpiStmt('C$channel:TRA ON'),
      if (spec.usesGenerator) ...<Statement>[
        const ConnectStmt(null, device: macroSignalGeneratorDevice),
        if (spec.restoreDeviceState) ...<Statement>[
          AssignStmt(
            'macroSavedGenFreq',
            QueryExpr(
              'SOUR$generatorChannel:FREQ?',
              device: macroSignalGeneratorDevice,
            ),
          ),
          AssignStmt(
            'macroSavedGenVolt',
            QueryExpr(
              'SOUR$generatorChannel:VOLT?',
              device: macroSignalGeneratorDevice,
            ),
          ),
          AssignStmt(
            'macroSavedGenOffs',
            QueryExpr(
              'SOUR$generatorChannel:VOLT:OFFS?',
              device: macroSignalGeneratorDevice,
            ),
          ),
          AssignStmt(
            'macroSavedGenFunc',
            QueryExpr(
              'SOUR$generatorChannel:FUNC?',
              device: macroSignalGeneratorDevice,
            ),
          ),
        ],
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
      if (spec.autoSetup) ...<Statement>[
        const ScpiStmt('ASET'),
        if (asetWaitSeconds > 0) WaitStmt(asetWaitSeconds),
      ],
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
      const WaitStmt(0.2),
    ];
  }

  String _preludeText(MacroMeasurementRunSpec spec, String host, bool usb) {
    if (spec.nonInvasive) {
      return usb ? 'connect(usb)' : 'connect("$host")';
    }
    final triggerChannel = spec.inputChannel ?? spec.outputChannel;
    final generatorChannel = spec.generatorChannel ?? 1;
    final buffer = StringBuffer()
      ..writeln(usb ? 'connect(usb)' : 'connect("$host")');
    if (spec.restoreDeviceState) {
      buffer.writeln('macroSavedTdiv = query("TDIV?")');
      for (final channel in spec.traceChannels) {
        buffer
          ..writeln('macroSavedVdiv$channel = query("C$channel:VDIV?")')
          ..writeln('macroSavedOfst$channel = query("C$channel:OFST?")');
      }
    }
    for (final channel in spec.traceChannels) {
      buffer.writeln('cmd("C$channel:TRA ON")');
    }
    if (spec.usesGenerator) {
      buffer.writeln('connect(SIG, usb)');
      if (spec.restoreDeviceState) {
        buffer
          ..writeln(
            'macroSavedGenFreq = query(SIG, '
            '"SOUR$generatorChannel:FREQ?")',
          )
          ..writeln(
            'macroSavedGenVolt = query(SIG, '
            '"SOUR$generatorChannel:VOLT?")',
          )
          ..writeln(
            'macroSavedGenOffs = query(SIG, '
            '"SOUR$generatorChannel:VOLT:OFFS?")',
          )
          ..writeln(
            'macroSavedGenFunc = query(SIG, '
            '"SOUR$generatorChannel:FUNC?")',
          );
      }
      buffer
        ..writeln('cmd(SIG, "OUTP$generatorChannel ON")')
        ..writeln('macroOutpState = query(SIG, "OUTP$generatorChannel?")')
        ..writeln('assert("Generator output is on", macroOutpState == "1")');
    }
    if (spec.autoSetup) {
      buffer.writeln('cmd("ASET")');
      final seconds = asetSettle.inMilliseconds / 1000.0;
      if (seconds > 0) buffer.writeln('wait($seconds)');
    }
    buffer
      ..writeln('cmd("TRSE EDGE,SR,C$triggerChannel,HT,OFF")')
      ..writeln('cmd("TRMD AUTO")')
      ..writeln('macroTriggerMode = query("TRMD?")')
      ..writeln(
        'assert("Oscilloscope is running", macroTriggerMode != "STOP" && '
        'macroTriggerMode != "SINGLE")',
      );
    buffer.write('wait(0.2)');
    return buffer.toString();
  }

  /// Restores the scope settings captured in the prelude.
  Future<void> _restoreScopeState(
    MacroEvaluator evaluator,
    MacroMeasurementRunSpec spec,
    Map<String, Object> values,
    List<String> warnings,
  ) async {
    final instrument = evaluator.instrument;
    if (instrument == null) return;
    Future<void> write(String command) async {
      try {
        await instrument.writeString(command);
      } on Object catch (error) {
        warnings.add('Could not restore "$command": $error');
      }
    }

    final tdiv = _savedNumber(values['macroSavedTdiv']);
    if (tdiv != null && tdiv > 0) {
      await write('TDIV ${formatScpiTimebase(tdiv)}');
    }
    for (final channel in spec.traceChannels) {
      final vdiv = _savedNumber(values['macroSavedVdiv$channel']);
      if (vdiv != null && vdiv > 0) {
        await write('C$channel:VDIV ${formatMacroScpiNumber(vdiv)}V');
      }
      final offset = _savedNumber(values['macroSavedOfst$channel']);
      if (offset != null) {
        await write('C$channel:OFST ${formatMacroScpiNumber(offset)}V');
      }
    }
  }

  /// Restores waveform, frequency, amplitude and offset of the generator.
  Future<void> _restoreGeneratorState(
    MacroSiggenSession session,
    int channel,
    Map<String, Object> values,
    List<String> warnings,
  ) async {
    Future<void> run(String label, String command) async {
      try {
        await session.execute(command);
      } on Object catch (error) {
        warnings.add('Could not restore the generator $label: $error');
      }
    }

    final waveform = _savedText(values['macroSavedGenFunc']);
    if (waveform != null) {
      await run('waveform', 'SOUR$channel:FUNC $waveform');
    }
    final frequency = _savedNumber(values['macroSavedGenFreq']);
    if (frequency != null && frequency > 0) {
      await run(
        'frequency',
        'SOUR$channel:FREQ ${formatMacroScpiNumber(frequency)}HZ',
      );
    }
    final amplitude = _savedNumber(values['macroSavedGenVolt']);
    if (amplitude != null && amplitude > 0) {
      await run(
        'amplitude',
        'SOUR$channel:VOLT ${formatMacroScpiNumber(amplitude)}V',
      );
    }
    final offset = _savedNumber(values['macroSavedGenOffs']);
    if (offset != null) {
      await run(
        'offset',
        'SOUR$channel:VOLT:OFFS ${formatMacroScpiNumber(offset)}V',
      );
    }
  }

  static double? _savedNumber(Object? value) {
    if (value is num) return value.isFinite ? value.toDouble() : null;
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      return parsed != null && parsed.isFinite ? parsed : null;
    }
    return null;
  }

  static String? _savedText(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  /// Rejects constructs that are not allowed in a headless measurement run.
  String? _validateProgram(Program program, {required bool nonInvasive}) {
    for (final statement in program.statements) {
      final error = _validateStatement(
        statement,
        topLevel: true,
        nonInvasive: nonInvasive,
      );
      if (error != null) return error;
    }
    return null;
  }

  String? _validateStatement(
    Statement statement, {
    required bool topLevel,
    required bool nonInvasive,
  }) {
    if (nonInvasive) {
      switch (statement) {
        case ConnectStmt():
          return 'connect(...) is not allowed in a read-only analysis run.';
        case ScpiStmt():
        case QueryStmt():
          return 'SCPI commands are not allowed in a read-only analysis run.';
        case FitVerticalScaleStmt():
        case SetTimebaseForStmt():
          return 'Scope changes are not allowed in a read-only analysis run.';
        default:
          break;
      }
    }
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
        final error = _validateStatement(
          child,
          topLevel: false,
          nonInvasive: nonInvasive,
        );
        if (error != null) return error;
      }
      final elseBody = statement.elseBody;
      if (elseBody != null) {
        for (final child in elseBody) {
          final error = _validateStatement(
            child,
            topLevel: false,
            nonInvasive: nonInvasive,
          );
          if (error != null) return error;
        }
      }
      return null;
    }
    if (statement is ForStmt) {
      for (final child in statement.body) {
        final error = _validateStatement(
          child,
          topLevel: false,
          nonInvasive: nonInvasive,
        );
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
