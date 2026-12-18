import 'dart:io';
import 'dart:math' as math;

import 'package:petitparser/petitparser.dart';

import '../bode/bode_math.dart';
import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/vertical_scale.dart';
import '../waveform/clock_detection.dart';
import 'macro_ast.dart';
import 'macro_grammar.dart';
import 'macro_measurement.dart';
import 'macro_print_formatter.dart';
import 'macro_siggen.dart';

/// Creates the VXI-11 instrument behind `connect("IP")` and the device
/// handles opened by `myscope = connect("192.168.1.100")`.
///
/// The application keeps the default factory; tests inject a fake.
typedef MacroInstrumentFactory = Vxi11Instrument Function(String host);

/// Runs the vertical-scale fit used by `fitVerticalScale("C1")`.
///
/// The application keeps the default; tests inject a fake.
typedef MacroVerticalScaleFit =
    Future<VerticalScaleFitResult> Function({
      required String channel,
      required Future<String> Function(String command) query,
      required Future<void> Function(String command) write,
      Future<void> Function(Duration duration)? delay,
    });

/// Evaluates a macro [Program] by walking its AST and executing commands
/// against a VXI-11 instrument.
///
/// The [instrument] field is mutable — `connect()` updates it during
/// evaluation. Call [close] when done to clean up.
class MacroEvaluator {
  /// The active instrument connection. May be updated by `connect()` during
  /// evaluation.
  Vxi11Instrument? instrument;

  final void Function(String message) onError;
  final bool Function() isCancelled;
  final Future<void> Function(Duration duration) delay;
  final void Function(String message) onLog;

  /// Creates the instruments for `connect("IP")` and for device handles.
  final MacroInstrumentFactory _createInstrument;

  /// Device handles bound by `myscope = connect("IP")`, keyed by variable
  /// name.
  final Map<String, _MacroDeviceHandle> _handles = {};

  /// Opens the signal generator addressed by `connect(SIG, usb)`.
  ///
  /// The host application injects the connector; without one the `SIG`
  /// commands report that signal generator support is unavailable.
  final MacroSiggenConnector _siggenConnector;

  /// Signal-generator session opened by `connect(SIG, usb)`.
  MacroSiggenSession? _siggen;

  /// Acquires waveforms and computes THD/SINAD for `measure(...)`.
  ///
  /// The host application injects the connector; without one the `measure()`
  /// builtin reports that waveform measurements are unavailable.
  final MacroMeasurementConnector _measurementConnector;

  /// Acquires both channels once for a `measure(..., "GAIN", ..., ...)` call.
  final MacroGainMeasurementConnector _gainMeasurementConnector;

  /// Opens a read-only single-acquisition session for `analyze(...)`.
  final MacroAudioAnalysisConnector _audioAnalysisConnector;

  /// Active read-only audio analysis session (one snapshot per session).
  MacroAudioAnalysisSession? _audioAnalysisSession;

  /// Structured results of the `analyze(...)` statements in the current run.
  final List<Map<String, dynamic>> _analysisResults = <Map<String, dynamic>>[];

  /// Runs the vertical-scale fitting routine for `fitVerticalScale(...)`.
  final MacroVerticalScaleFit _verticalScaleFit;

  /// Waveform metrics cached per `channel:expectedFrequency` so that THD and
  /// SINAD of the same sweep point share one acquisition.
  final Map<String, SweepWaveformMetrics> _measurementCache = {};

  /// Gain values cached per `output:reference:expectedFrequency`.
  final Map<String, MacroGainMetrics> _gainCache = {};

  /// Optional command filter used by headless measurement runs.
  ///
  /// Editor playback leaves this null, which allows every command.
  final bool Function(String command, String? device)? _allowCommand;

  /// Optional safety limits for headless measurement runs.
  final int? _maxStatements;
  final int? _maxMeasurements;
  final DateTime? _deadline;

  /// Whether the run stopped because [_deadline] was reached.
  bool _timedOut = false;

  /// Statements executed and waveform acquisitions started in this run.
  int _statementCount = 0;
  int _measurementCount = 0;

  /// Last timebase written by `setTimebaseFor(...)`.
  double? _lastTimebaseSeconds;

  /// Called with the formatted output of each executed `print()` statement.
  ///
  /// Unlike [onLog], this receives only the print text, without the
  /// `Macro print: ` prefix, so it can be shown verbatim in the Macro
  /// Editor's print panel.
  final void Function(String message)? onPrint;

  /// Called before each non-comment statement. The returned future is awaited
  /// before the statement executes.
  ///
  /// The Macro Editor's step-by-step debugger uses this to pause between
  /// statements: the future completes when the user presses Step. Comments
  /// are skipped and do not consume a step.
  final Future<void> Function(Statement statement)? onBeforeStatement;

  final Map<String, String> _vars = {};

  /// Array variables introduced by `name = [ ... ]`.
  ///
  /// A name exists in at most one of [_vars], [_arrays] and the device
  /// handles. Array elements keep their raw values, so numeric precision is
  /// not reduced to the four-decimal display format.
  final Map<String, List<Object>> _arrays = {};

  /// Raw numeric values behind numeric scalar variables.
  ///
  /// [_vars] keeps the four-decimal display strings for the Variables panel;
  /// expressions, SCPI text and `print()` use this side-table when available.
  final Map<String, double> _varNumeric = {};

  /// Boolean values behind boolean scalar variables.
  ///
  /// [_vars] stores the display string; this side-table preserves the type for
  /// structured measurement results.
  final Map<String, bool> _varBools = {};

  /// Display unit (`Hz` or `V`) of variables assigned from a recognized SCPI
  /// measurement query. Used by `print()` to show readable values.
  final Map<String, String> _varUnits = <String, String>{};

  /// 1-based source line of each parsed statement, used by the debugger for
  /// breakpoints and current-line highlighting.
  final Map<Statement, int> _statementLines = {};

  /// The variable values of the current (or most recent) evaluation.
  ///
  /// The debugger shows this map after every step. Arrays are rendered as
  /// `[element, element, …]`.
  Map<String, String> get variables {
    final merged = <String, String>{..._vars};
    for (final entry in _arrays.entries) {
      merged[entry.key] = _formatArrayForDisplay(entry.value);
    }
    return Map<String, String>.unmodifiable(merged);
  }

  /// The typed values of the current (or most recent) evaluation.
  ///
  /// Unlike [variables], this keeps doubles as doubles, booleans as booleans
  /// and arrays as array copies. It is the result source for headless
  /// measurement runs.
  Map<String, Object> get rawVariables {
    final merged = <String, Object>{..._varNumeric};
    for (final entry in _vars.entries) {
      merged.putIfAbsent(entry.key, () => entry.value);
    }
    merged.addAll(_varBools);
    for (final entry in _arrays.entries) {
      merged[entry.key] = List<Object>.unmodifiable(entry.value);
    }
    return Map<String, Object>.unmodifiable(merged);
  }

  /// Whether the last run stopped because its wall-clock deadline was reached.
  bool get timedOut => _timedOut;

  /// The structured results of the `analyze(...)` statements in the run.
  List<Map<String, dynamic>> get analysisResults =>
      List<Map<String, dynamic>>.unmodifiable(<Map<String, dynamic>>[
        for (final entry in _analysisResults)
          <String, dynamic>{
            ...entry,
            if (entry['arguments'] is Map)
              'arguments': Map<String, dynamic>.from(entry['arguments'] as Map),
            if (entry['result'] is Map)
              'result': Map<String, dynamic>.from(entry['result'] as Map),
          },
      ]);

  /// The 1-based source line of [statement], or null when it is unknown.
  int? lineForStatement(Statement statement) => _statementLines[statement];

  bool _echoesDrained = false;
  bool _breakRequested = false;
  bool _continueRequested = false;

  MacroEvaluator({
    this.instrument,
    required this.onError,
    required this.isCancelled,
    this.delay = _defaultDelay,
    this.onLog = _defaultLog,
    this.onPrint,
    this.onBeforeStatement,
    MacroSiggenConnector? siggenConnector,
    MacroMeasurementConnector? measurementConnector,
    MacroGainMeasurementConnector? gainMeasurementConnector,
    MacroAudioAnalysisConnector? audioAnalysisConnector,
    MacroVerticalScaleFit? verticalScaleFit,
    MacroInstrumentFactory? instrumentFactory,
    bool Function(String command, String? device)? allowCommand,
    int? maxStatements,
    int? maxMeasurements,
    DateTime? deadline,
  }) : _siggenConnector = siggenConnector ?? unavailableMacroSiggenConnector,
       _measurementConnector =
           measurementConnector ?? unavailableMacroMeasurementConnector,
       _gainMeasurementConnector =
           gainMeasurementConnector ?? unavailableMacroGainMeasurementConnector,
       _audioAnalysisConnector =
           audioAnalysisConnector ?? unavailableMacroAudioAnalysisConnector,
       _verticalScaleFit = verticalScaleFit ?? _defaultVerticalScaleFit,
       _createInstrument = instrumentFactory ?? _defaultInstrumentFactory,
       _allowCommand = allowCommand,
       _maxStatements = maxStatements,
       _maxMeasurements = maxMeasurements,
       _deadline = deadline;

  static Future<VerticalScaleFitResult> _defaultVerticalScaleFit({
    required String channel,
    required Future<String> Function(String command) query,
    required Future<void> Function(String command) write,
    Future<void> Function(Duration duration)? delay,
  }) => fitVerticalScale(
    channel: channel,
    query: query,
    write: write,
    delay: delay,
  );

  static Vxi11Instrument _defaultInstrumentFactory(String host) =>
      Vxi11Instrument(host, sourceLabel: 'macroPlay');

  static Future<void> _defaultDelay(Duration duration) =>
      Future.delayed(duration);

  static void _defaultLog(String message) => AppLogger().log(message);

  /// Parse [source] into a [Program], or return null after reporting a parse
  /// error through [onError].
  ///
  /// Splitting parsing from evaluation lets the step debugger prepare a
  /// program and then drive it statement by statement.
  Program? parseSource(String source) {
    _statementLines.clear();
    final parser = MacroGrammarDefinition(
      onStatement: (statement, start, stop) {
        _statementLines[statement] = _lineColumn(source, start).$1;
      },
    ).build();
    final result = parser.parse(source);
    if (result is Failure) {
      _statementLines.clear();
      final pos = result.position;
      final start = pos > 30 ? pos - 30 : 0;
      final end = pos + 40 < source.length ? pos + 40 : source.length;
      final snippet = source
          .substring(start, end)
          .replaceAll('\n', '\\n')
          .replaceAll('\r', '\\r');
      final lineCol = _lineColumn(source, pos);
      onError(
        'Parse error at line ${lineCol.$1}, col ${lineCol.$2}: '
        '${result.message}\n'
        'Near: "$snippet"',
      );
      return null;
    }
    return result.value as Program;
  }

  /// Parse [source] and evaluate the resulting program.
  ///
  /// Returns `true` if the macro completed successfully, `false` if an
  /// error occurred or playback was cancelled.
  Future<bool> evaluateSource(String source) async {
    final program = parseSource(source);
    if (program == null) return false;
    return evaluate(program);
  }

  /// Evaluate a previously parsed [Program].
  Future<bool> evaluate(Program program) async {
    await _closeHandles();
    await _closeAudioAnalysisSession();
    _analysisResults.clear();
    _vars.clear();
    _arrays.clear();
    _varNumeric.clear();
    _varBools.clear();
    _varUnits.clear();
    _clearMeasurementCaches();
    _lastTimebaseSeconds = null;
    _echoesDrained = false;
    _breakRequested = false;
    _continueRequested = false;
    _timedOut = false;
    _statementCount = 0;
    _measurementCount = 0;

    try {
      await _evalStatements(program.statements, inLoop: false);
    } on _MacroStopException {
      return false;
    } catch (e) {
      onError('$e');
      return false;
    }

    return true;
  }

  /// Close the oscilloscope and signal-generator connections and every
  /// device handle opened by `myscope = connect("IP")`.
  Future<void> close() async {
    await instrument?.close();
    instrument = null;
    await _closeSiggen();
    await _closeAudioAnalysisSession();
    await _closeHandles();
  }

  /// Closes the device handle bound to [varName], if any.
  Future<void> _releaseHandle(String varName) async {
    final handle = _handles.remove(varName);
    if (handle == null) return;
    try {
      await handle.instrument.close();
    } catch (e) {
      onLog('Macro playback: closing device handle $varName failed: $e');
    }
  }

  /// Closes every device handle opened by `myscope = connect("IP")`.
  Future<void> _closeHandles() async {
    for (final name in _handles.keys.toList()) {
      await _releaseHandle(name);
    }
  }

  /// Closes the signal-generator session without failing the macro.
  Future<void> _closeSiggen() async {
    final session = _siggen;
    _siggen = null;
    if (session == null) return;
    try {
      await session.close();
    } catch (e) {
      onLog('Macro playback: closing the signal generator failed: $e');
    }
  }

  /// Closes the read-only audio analysis session without failing the macro.
  Future<void> _closeAudioAnalysisSession() async {
    final session = _audioAnalysisSession;
    _audioAnalysisSession = null;
    if (session == null) return;
    try {
      await session.close();
    } catch (e) {
      onLog('Macro playback: closing the audio analysis session failed: $e');
    }
  }

  // ── Statement evaluation ───────────────────────────────────────────

  Future<void> _evalStatements(
    List<Statement> stmts, {
    required bool inLoop,
  }) async {
    for (final stmt in stmts) {
      _checkRunLimits();
      if (stmt is! Comment) {
        _statementCount++;
        await onBeforeStatement?.call(stmt);
        // The gate may have been released by a stop request.
        if (isCancelled()) throw _MacroStopException();
      }
      await _evalStmt(stmt, inLoop: inLoop);
      if (_breakRequested) break;
      if (_continueRequested) break;
      if (isCancelled()) throw _MacroStopException();
    }
  }

  Future<void> _evalStmt(Statement stmt, {required bool inLoop}) async {
    switch (stmt) {
      case Comment():
        break;
      case BreakStmt():
        if (!inLoop) _error('break outside of while loop');
        _breakRequested = true;
      case ContinueStmt():
        if (!inLoop) _error('continue outside of while loop');
        _continueRequested = true;
      case FailStmt(:final message, :final concatMessage):
        final resolved = concatMessage != null
            ? await _resolveConcatString(concatMessage)
            : message;
        _error(resolved);
      case ConnectStmt(
        :final ip,
        :final isVariable,
        :final concatString,
        :final device,
      ):
        if (concatString != null) {
          await _evalConnect(device, await _resolveConcatString(concatString));
        } else {
          await _evalConnect(device, ip, isVariable: isVariable);
        }
        _invalidateAfterInstrumentCommand(device);
        await _doDelay();
      case WaitStmt(:final seconds, :final variableName):
        final duration = () {
          if (variableName case final name?) {
            final numeric = _varNumeric[name];
            final resolved = numeric != null
                ? numeric.toString()
                : _resolveVar(name);
            final parsed = double.tryParse(resolved);
            if (parsed == null) {
              _error(
                'Variable "$name" has value "$resolved" '
                'which is not a valid number',
              );
            }
            return parsed;
          }
          return seconds;
        }();
        onLog('Macro playback: wait(${variableName ?? duration} s)');
        final clamped = duration.clamp(0.0, 3600.0);
        await delay(Duration(milliseconds: (clamped * 1000).round()));
      case ScpiStmt(
        :final command,
        :final variableName,
        :final concatString,
        :final device,
      ):
        // Resolve first so a handle used as command text is reported as
        // such, even when no default device is connected.
        final resolved = await _resolveScpiText(
          command: command,
          variableName: variableName,
          concatString: concatString,
          kind: 'command',
        );
        _guardCommand(resolved, device);
        if (_isSiggen(device)) {
          final session = _requireSiggen();
          onLog('Macro playback: cmd(${_devicePrefix(device)}"$resolved")');
          final response = await session.execute(resolved);
          if (response != null) {
            onLog('Macro query response: $response');
          }
        } else {
          final target = _requireVxiDevice(device);
          onLog('Macro playback: cmd(${_devicePrefix(device)}"$resolved")');
          await target.instrument.writeString(resolved);
        }
        _invalidateAfterInstrumentCommand(device);
        await _doDelay();
      case QueryStmt(
        :final command,
        :final variableName,
        :final concatString,
        :final device,
      ):
        final resolved = await _resolveScpiText(
          command: command,
          variableName: variableName,
          concatString: concatString,
          kind: 'query',
        );
        _guardCommand(resolved, device);
        if (_isSiggen(device)) {
          final session = _requireSiggen();
          onLog('Macro playback: query(${_devicePrefix(device)}"$resolved")');
          final response = await session.execute(resolved);
          if (response == null) {
            _error(
              'query(SIG, "$resolved") returned no response; '
              'use cmd(SIG, ...) for set commands',
            );
          }
          onLog('Macro query response: $response');
        } else {
          final target = _requireVxiDevice(device);
          onLog('Macro playback: query(${_devicePrefix(device)}"$resolved")');
          final response = await _queryVxi(target, resolved);
          onLog('Macro query response: $response');
        }
        _invalidateAfterInstrumentCommand(device);
        await _doDelay();
      case AssignStmt():
        await _evalAssignStmt(stmt);
        await _doDelay();
      case PrintStmt(:final items):
        await _evalPrint(items);
        await _doDelay();
      case AssertStmt(:final text, :final concatText, :final condition):
        final resolvedText = concatText != null
            ? await _resolveConcatString(concatText)
            : text;
        await _evalAssert(resolvedText, condition);
        await _doDelay();
      case LoadProfileStmt(:final path, :final concatString):
        _ensureDevice();
        final resolved = concatString != null
            ? await _resolveConcatString(concatString)
            : path;
        await _evalLoadProfile(resolved);
        _invalidateAfterInstrumentCommand(null);
        await _doDelay();
      case IfStmt(:final condition, :final thenBody, :final elseBody):
        await _evalIf(condition, thenBody, elseBody, inLoop);
      case WhileStmt(:final condition, :final body):
        await _evalWhile(condition, body);
      case ForStmt():
        await _evalFor(stmt);
      case IndexAssignStmt():
        await _evalIndexAssign(stmt);
      case AppendStmt():
        await _evalAppend(stmt);
      case FitVerticalScaleStmt():
        await _evalFitVerticalScale(stmt);
      case SetTimebaseForStmt():
        await _evalSetTimebaseFor(stmt);
      case AnalyzeStmt():
        await _evalAnalyze(stmt);
        await _doDelay();
    }
  }

  // ── Command implementations ────────────────────────────────────────

  Future<void> _evalConnect(
    String? device,
    String? ip, {
    bool isVariable = false,
  }) async {
    if (device == macroSignalGeneratorDevice) {
      if (ip != null) {
        _error('connect(SIG, ...) only supports usb: use connect(SIG, usb)');
      }
      await _connectSignalGenerator();
      return;
    }
    if (ip == null && _handles.isNotEmpty) {
      _error(
        'connect(usb) cannot be combined with device handles. '
        'Use connect("IP") for the oscilloscope instead.',
      );
    }
    await instrument?.close();
    instrument = null;
    // A new default connection needs its own echo drain.
    _echoesDrained = false;
    if (ip == null) {
      onLog('Macro playback: connect via USB (USBTMC)');
      Vxi11Instrument.isUsbMode = true;
      instrument = _createInstrument('usb');
      await instrument!.open(timeoutSeconds: 5.0);
      return;
    }
    final resolved = isVariable ? _resolveVar(ip) : ip;
    onLog('Macro playback: connect to $resolved');
    Vxi11Instrument.isUsbMode = false;
    instrument = _createInstrument(resolved);
    await instrument!.open(timeoutSeconds: 5.0);
  }

  /// Opens the signal generator configured in the settings.
  Future<void> _connectSignalGenerator() async {
    onLog('Macro playback: connect(SIG, usb)');
    await _closeSiggen();
    try {
      _siggen = await _siggenConnector();
    } on MacroSiggenException {
      rethrow;
    } catch (e) {
      throw MacroSiggenException('Signal generator connection failed: $e');
    }
  }

  /// Opens the VXI-11 connection of `name = connect("IP")` and binds its
  /// handle to [varName].
  ///
  /// Assigning the same address to the same variable again reuses the open
  /// connection; a different address closes the old one first. Only IP
  /// addresses produce a handle — `connect(usb)` and `connect(SIG, usb)`
  /// remain statements.
  Future<void> _assignDeviceConnection(String varName, ConnectExpr expr) async {
    if (expr.device == macroSignalGeneratorDevice) {
      _error(
        'connect(SIG, ...) does not return a device handle. '
        'Use connect("IP") to open an addressable device.',
      );
    }
    if (instrument != null && Vxi11Instrument.isUsbMode) {
      _error(
        'Device handles are network connections and cannot be combined '
        'with connect(usb). Connect the oscilloscope with connect("IP") '
        'instead.',
      );
    }
    final String host;
    if (expr.concatString != null) {
      host = await _resolveConcatString(expr.concatString!);
    } else if (expr.isVariable) {
      host = _resolveVar(expr.address!);
    } else if (expr.address != null) {
      host = expr.address!;
    } else {
      _error(
        'connect(usb) does not return a device handle. '
        'Use connect("IP") with the device address.',
      );
    }

    final existing = _handles[varName];
    if (existing != null && existing.host == host) {
      _vars[varName] = host;
      onLog('Macro playback: reusing connection to $host (handle $varName)');
      return;
    }
    await _releaseHandle(varName);

    onLog('Macro playback: connect to $host (handle $varName)');
    // A handle is a VXI-11 connection, like connect("IP").
    Vxi11Instrument.isUsbMode = false;
    final device = _createInstrument(host);
    try {
      await device.open(timeoutSeconds: 5.0);
    } catch (_) {
      try {
        await device.close();
      } catch (_) {
        // The failed open already cleaned up.
      }
      rethrow;
    }
    _handles[varName] = _MacroDeviceHandle(
      name: varName,
      host: host,
      instrument: device,
    );
    _vars[varName] = host;
    _arrays.remove(varName);
    _varNumeric.remove(varName);
    _varBools.remove(varName);
    _varUnits.remove(varName);
  }

  /// Evaluates `name = <expr>` for scalars, arrays and device handles.
  Future<void> _evalAssignStmt(AssignStmt stmt) async {
    final varName = stmt.varName;
    final value = stmt.value;
    if (value is ConnectExpr) {
      await _assignDeviceConnection(varName, value);
      return;
    }
    // Resolve the unit before the assignment overwrites the variable; a
    // query may use the target variable as its command.
    final unit = await _unitForAssignment(value);
    final result = await _evalExpr(value);
    // Reassigning a handle variable to a value closes its connection.
    await _releaseHandle(varName);
    if (result is List) {
      _assignArray(varName, result.cast<Object>());
    } else {
      _assignScalar(varName, result, unit);
    }
  }

  void _assignScalar(String varName, Object result, String? unit) {
    _arrays.remove(varName);
    final stored = switch (result) {
      double d => d.toStringAsFixed(4),
      int i => i.toStringAsFixed(4),
      _ => result.toString(),
    };
    _vars[varName] = stored;
    if (result is num) {
      _varNumeric[varName] = result.toDouble();
    } else {
      _varNumeric.remove(varName);
    }
    if (result is bool) {
      _varBools[varName] = result;
    } else {
      _varBools.remove(varName);
    }
    if (unit != null) {
      _varUnits[varName] = unit;
    } else {
      _varUnits.remove(varName);
    }
    onLog('Macro variable: $varName=$stored');
  }

  void _assignArray(String varName, List<Object> values) {
    _vars.remove(varName);
    _varNumeric.remove(varName);
    _varBools.remove(varName);
    _varUnits.remove(varName);
    _arrays[varName] = List<Object>.of(values);
    onLog('Macro array: $varName=${_formatArrayForDisplay(values)}');
  }

  /// Resolves the device selector of `cmd()` / `query()`.
  ///
  /// Without a selector the default oscilloscope connection is used. A
  /// selector names a variable bound by `myscope = connect("IP")`.
  _MacroVxiTarget _requireVxiDevice(String? device) {
    if (device == null) {
      _ensureDevice();
      return (instrument: instrument!, handle: null);
    }
    final handle = _handles[device];
    if (handle != null) {
      return (instrument: handle.instrument, handle: handle);
    }
    _error(
      _vars.containsKey(device)
          ? 'Variable "$device" does not hold a device handle. '
                'Assign it from connect("IP") first, e.g. '
                '$device = connect("192.168.1.100").'
          : 'Variable "$device" is undefined. Open the device first with '
                '$device = connect("192.168.1.100").',
    );
  }

  /// Sends [command] as a query to [target] and returns the cleaned response.
  ///
  /// The first query on each connection drains the command echoes that the
  /// oscilloscope sends back for every received command.
  Future<String> _queryVxi(_MacroVxiTarget target, String command) async {
    await _ensureEchoesDrained(target);
    // One atomic transaction: another instrument instance (for example an AI
    // tool) must not send a command between the write and the read.
    final raw = await target.instrument.queryString(command);
    return _cleanQueryResponse(raw, command);
  }

  /// Whether [device] is the signal-generator selector.
  static bool _isSiggen(String? device) => device == macroSignalGeneratorDevice;

  /// Comma-separated device selector for log messages, or an empty string.
  static String _devicePrefix(String? device) =>
      device == null ? '' : '$device, ';

  /// Returns the signal-generator session, or stops the macro if
  /// `connect(SIG, usb)` has not run yet.
  MacroSiggenSession _requireSiggen() {
    final session = _siggen;
    if (session == null) {
      _error(
        'No signal generator connected. '
        'Add connect(SIG, usb) at the start of the macro.',
      );
    }
    return session;
  }

  /// Resolves a `cmd()` / `query()` argument and rejects numeric variables
  /// and device handles, which are never valid SCPI text.
  Future<String> _resolveScpiText({
    required String command,
    required String? variableName,
    required ConcatString? concatString,
    required String kind,
  }) async {
    final resolved = concatString != null
        ? await _resolveConcatString(concatString)
        : variableName != null
        ? _resolveVar(variableName)
        : command;
    if (concatString == null && variableName != null) {
      if (_handles.containsKey(variableName)) {
        final call = kind == 'query' ? 'query' : 'cmd';
        _error(
          'Variable "$variableName" holds a device handle, not a SCPI '
          '$kind string. Use $call($variableName, "...") to address the '
          'device.',
        );
      }
      if (double.tryParse(resolved) != null) {
        _error(
          'Variable "$variableName" has value "$resolved" which is a '
          'number, not a valid SCPI $kind string',
        );
      }
    }
    return resolved;
  }

  String _resolveVar(String name) {
    final value = _vars[name];
    if (value == null) {
      _error('Variable "$name" is undefined');
    }
    return value;
  }

  /// Resolve a [ConcatString] into a single string by concatenating all
  /// pieces — resolving variable and array-element references at evaluation
  /// time.
  Future<String> _resolveConcatString(ConcatString cs) async {
    final buf = StringBuffer();
    for (final piece in cs.pieces) {
      switch (piece) {
        case ConcatTextPiece(:final text):
          buf.write(text);
        case ConcatVarPiece(:final name):
          buf.write(_resolveConcatVar(name));
        case ConcatIndexPiece(:final name, :final index):
          final array = _requireArray(name);
          final position = _requireIndex(
            await _evalExpr(index),
            name,
            array.length,
          );
          buf.write(_formatArrayValue(array[position]));
      }
    }
    return buf.toString();
  }

  /// Resolves a scalar variable for concatenation, preferring the raw numeric
  /// value so command text is not rounded to four decimals.
  String _resolveConcatVar(String name) {
    if (_arrays.containsKey(name)) {
      _error(
        'Array "$name" cannot be concatenated as a whole; '
        'use $name[index]',
      );
    }
    final numeric = _varNumeric[name];
    if (numeric != null) return formatMacroScpiNumber(numeric);
    return _resolveVar(name);
  }

  /// Evaluates a unified expression and returns the result.
  ///
  /// The result type depends on the expression:
  /// - [NumberLiteral] → `double`
  /// - [StringLiteral] → `String`
  /// - [BoolLiteral] → `bool`
  /// - [Variable] → raw double, array copy, or resolved string
  /// - [ArrayLiteral] → `List<Object>`
  /// - [IndexExpr] → the element at the given position
  /// - [LengthExpr] → `int`
  /// - [MeasureExpr] → `double`
  /// - [QueryExpr] → query response string
  /// - [BinaryExpr] with arithmetic op → `double`
  /// - [BinaryExpr] with comparison/logical op → `bool`
  /// - [NotExpr] → `bool`
  /// - [UnaryMinusExpr] → `double`
  ///
  /// If the expression cannot be evaluated (e.g. string used with `>`),
  /// an error is reported and [_MacroStopException] is thrown.
  Future<Object> _evalExpr(Expr expr) async {
    switch (expr) {
      // ── Literals ──────────────────────────────────────────────────
      case NumberLiteral(:final value):
        return value;

      case StringLiteral(:final value):
        return value;

      case BoolLiteral(:final value):
        return value;

      // ── Variable ──────────────────────────────────────────────────
      case Variable(:final name):
        final array = _arrays[name];
        if (array != null) return List<Object>.of(array);
        final numeric = _varNumeric[name];
        if (numeric != null) return numeric;
        final varValue = _vars[name];
        if (varValue == null) _error('Variable "$name" is undefined');
        return varValue;

      // ── Arrays ────────────────────────────────────────────────────
      case ArrayLiteral(:final elements):
        final values = <Object>[];
        for (final element in elements) {
          final value = await _evalExpr(element);
          if (value is List) _error('Nested arrays are not supported');
          values.add(value);
        }
        return values;

      case IndexExpr(:final name, :final index):
        final array = _requireArray(name);
        final position = _requireIndex(
          await _evalExpr(index),
          name,
          array.length,
        );
        return array[position];

      case LengthExpr(:final name):
        return _requireArray(name).length;

      case MeasureExpr(
        :final channel,
        :final metric,
        :final expectedFrequencyHz,
        :final referenceChannel,
      ):
        return await _evalMeasure(
          channel,
          metric,
          expectedFrequencyHz,
          referenceChannel,
        );

      // ── Query ─────────────────────────────────────────────────────
      case QueryExpr(
        :final command,
        :final variableName,
        :final concatString,
        :final device,
      ):
        final cmd = await _resolveScpiText(
          command: command,
          variableName: variableName,
          concatString: concatString,
          kind: 'query',
        );
        _guardCommand(cmd, device);
        if (_isSiggen(device)) {
          final session = _requireSiggen();
          final response = await session.execute(cmd);
          if (response == null) {
            _error(
              'query(SIG, "$cmd") returned no response; '
              'use cmd(SIG, ...) for set commands',
            );
          }
          return response;
        }
        final target = _requireVxiDevice(device);
        return await _queryVxi(target, cmd);

      // ── Scpi ──────────────────────────────────────────────────────
      case ScpiExpr():
        _error(
          'cmd() cannot be used as an expression value '
          '(it returns no value)',
        );

      // ── Connect ───────────────────────────────────────────────────
      case ConnectExpr():
        _error(
          'connect() opens a device handle and can only be assigned '
          'directly: name = connect("192.168.1.100")',
        );

      // ── Unary minus ───────────────────────────────────────────────
      case UnaryMinusExpr(:final operand):
        final val = await _evalExpr(operand);
        final num = _asNumber(val, 'unary minus (-)');
        return -num;

      // ── Logical NOT ───────────────────────────────────────────────
      case NotExpr(:final operand):
        final val = await _evalExpr(operand);
        final b = _asBool(val, "the '!' operator");
        return !b;

      // ── Binary expression ─────────────────────────────────────────
      case BinaryExpr(:final left, :final op, :final right):
        return await _evalBinaryExpr(left, op, right);
    }
  }

  /// Evaluates a binary expression, dispatching on the operator type.
  Future<Object> _evalBinaryExpr(Expr left, String op, Expr right) async {
    return switch (op) {
      // ── Logical operators (short-circuit) ─────────────────────────
      '&&' || '&' => () async {
        final l = _asBool(await _evalExpr(left), op);
        if (!l) return false; // short-circuit
        final r = _asBool(await _evalExpr(right), op);
        return l && r;
      }(),

      '||' || '|' => () async {
        final l = _asBool(await _evalExpr(left), op);
        if (l) return true; // short-circuit
        final r = _asBool(await _evalExpr(right), op);
        return l || r;
      }(),

      // ── Equality ─────────────────────────────────────────────────
      '==' || '!=' => () async {
        final l = await _evalExpr(left);
        final r = await _evalExpr(right);
        return _compareEquality(l, r, op);
      }(),

      // ── Relational ───────────────────────────────────────────────
      '>' || '>=' || '<' || '<=' => () async {
        final l = _asNumber(await _evalExpr(left), op);
        final r = _asNumber(await _evalExpr(right), op);
        return switch (op) {
          '>' => l > r,
          '>=' => l >= r,
          '<' => l < r,
          '<=' => l <= r,
          _ => _error('Unknown relational operator "$op"'),
        };
      }(),

      // ── Arithmetic ───────────────────────────────────────────────
      '+' || '-' || '*' || '/' => () async {
        final l = _asNumber(await _evalExpr(left), op);
        final r = _asNumber(await _evalExpr(right), op);
        return switch (op) {
          '+' => l + r,
          '-' => l - r,
          '*' => l * r,
          '/' =>
            r == 0
                ? _error('Division by zero in arithmetic expression')
                : l / r,
          _ => _error('Unknown arithmetic operator "$op"'),
        };
      }(),

      _ => _error('Unknown operator "$op"'),
    };
  }

  // ── Type coercion helpers ─────────────────────────────────────────

  /// Coerces [value] to a [double].  Strings are parsed; bools and other
  /// types cause an error referencing [context].
  double _asNumber(Object value, String context) {
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null) return parsed;
    }
    _error(
      'Cannot use ${_describeValue(value)} with $context '
      '(a number is required)',
    );
  }

  /// Coerces [value] to a [bool].  Numbers and strings use truthiness
  /// rules; bools pass through.
  bool _asBool(Object value, String context) {
    if (value is bool) return value;
    if (value is String) return _isTruthy(value);
    if (value is num) return value != 0;
    _error(
      'Cannot use ${_describeValue(value)} with $context '
      '(a boolean is required)',
    );
  }

  /// Human-readable description of a runtime value for error messages.
  String _describeValue(Object value) {
    if (value is String) return '"$value"';
    if (value is bool) return '$value';
    if (value is num) return '$value';
    if (value is List) return 'an array';
    if (value is _MacroDeviceHandle) return 'the device handle "$value.name"';
    return '${value.runtimeType}';
  }

  // ── Equality comparison ───────────────────────────────────────────

  /// Compares two values for equality / inequality.
  ///
  /// When both sides parse as numbers, numeric comparison is used.
  /// Otherwise, string comparison is used.
  bool _compareEquality(Object lhs, Object rhs, String op) {
    final lhsStr = lhs.toString();
    final rhsStr = rhs.toString();
    final lhsNum = double.tryParse(lhsStr);
    final rhsNum = double.tryParse(rhsStr);

    final equal = (lhsNum != null && rhsNum != null)
        ? lhsNum == rhsNum
        : lhsStr == rhsStr;

    return op == '==' ? equal : !equal;
  }

  // ── Assert evaluation ─────────────────────────────────────────────

  /// Evaluate an assert statement with a unified expression condition.
  Future<void> _evalAssert(String text, Expr condition) async {
    // Special case: ScpiExpr in assert means "SCPI command success".
    if (condition is ScpiExpr) {
      await _evalAssertScpi(text, condition);
      return;
    }

    final result = await _evalExpr(condition);
    final passed = _asBool(result, 'assert() condition');

    if (!passed) {
      _error('Assertion failed: $text');
    }
    onLog('Macro assert: $text → $passed');
  }

  /// Handle `assert("text", cmd("CMD"))` — success if the command
  /// executes without error.
  Future<void> _evalAssertScpi(String text, ScpiExpr scpi) async {
    final label = _devicePrefix(scpi.device);
    final resolved = await _resolveScpiText(
      command: scpi.command,
      variableName: scpi.variableName,
      concatString: null,
      kind: 'command',
    );
    _guardCommand(resolved, scpi.device);
    _invalidateAfterInstrumentCommand(scpi.device);
    if (_isSiggen(scpi.device)) {
      final session = _requireSiggen();
      onLog('Macro assert-cmd: "$text" cmd($label"$resolved")');
      await session.execute(resolved);
      onLog('Macro assert: $text: cmd($label"$resolved") → OK');
      return;
    }
    final target = _requireVxiDevice(scpi.device);
    onLog('Macro assert-cmd: "$text" cmd($label"$resolved")');
    await target.instrument.writeString(resolved);
    onLog('Macro assert: $text: cmd($label"$resolved") → OK');
  }

  // ── Print evaluation ──────────────────────────────────────────────

  Future<void> _evalLoadProfile(String path) async {
    onLog('Macro playback: loadProfile("$path")');
    final file = File(path);
    if (!await file.exists()) {
      _error('loadProfile("$path"): file not found');
    }
    _ensureDevice();
    final xml = await file.readAsString();
    // The upload itself is acknowledged immediately, but the instrument then
    // stops answering SCPI queries while it applies the profile. VXI-11
    // reports error 15 and is retried; USB uses one long read instead, because
    // a retried Bulk-IN request has a new bTag and a late response would fail
    // with "bTag mismatch".
    const profileTimeout = Duration(seconds: 30);
    await instrument!.writeProfileData(xml, timeout: profileTimeout);
    await instrument!.awaitProfileApplied();
    if (Vxi11Instrument.isUsbMode) {
      // Applying a profile resets the instrument's USB interface, which
      // invalidates the shared connection. Reopen it so the statements after
      // loadProfile() in the same macro keep working.
      await instrument!.open(timeoutSeconds: 5);
    }
  }

  Future<void> _evalPrint(List<PrintItem> items) async {
    final buf = StringBuffer();
    for (final item in items) {
      buf.write(await _resolvePrintItem(item));
    }
    // Normalize units, value labels and any remaining scientific notation.
    final text = prettyPrintMacroText(buf.toString());
    onPrint?.call(text);
    onLog('Macro print: $text');
  }

  Future<String> _resolvePrintItem(PrintItem item) async {
    switch (item) {
      case TextItem(:final text):
        return text;
      case VariableItem(:final name):
        if (_arrays.containsKey(name)) {
          _error(
            'Cannot print the array "$name" as a whole; '
            'print an element like $name[0]',
          );
        }
        final numeric = _varNumeric[name];
        final value = numeric != null ? numeric.toString() : _vars[name];
        if (value == null) _error('Variable "$name" is undefined in print()');
        return prettyPrintMacroValue(value, unit: _varUnits[name]);
      case IndexItem(:final name, :final index):
        final array = _requireArray(name);
        final position = _requireIndex(
          await _evalExpr(index),
          name,
          array.length,
        );
        return prettyPrintMacroValue(_formatArrayValue(array[position]));
      case QueryItem(
        :final command,
        :final variableName,
        :final concatString,
        :final device,
      ):
        final resolved = await _resolveScpiText(
          command: command,
          variableName: variableName,
          concatString: concatString,
          kind: 'query',
        );
        _guardCommand(resolved, device);
        if (_isSiggen(device)) {
          final session = _requireSiggen();
          final response = await session.execute(resolved);
          if (response == null) {
            _error(
              'query(SIG, "$resolved") returned no response; '
              'use cmd(SIG, ...) for set commands',
            );
          }
          return prettyPrintMacroValue(
            response,
            unit: inferMacroUnit(resolved),
          );
        }
        final target = _requireVxiDevice(device);
        final response = await _queryVxi(target, resolved);
        return prettyPrintMacroValue(response, unit: inferMacroUnit(resolved));
    }
  }

  /// Returns the display unit of [expr] when it is a measurement query with a
  /// recognizable unit, or copies a variable that has one.
  Future<String?> _unitForAssignment(Expr expr) async {
    if (expr is Variable) return _varUnits[expr.name];
    if (expr is! QueryExpr) return null;

    final String command;
    if (expr.concatString != null) {
      command = await _resolveConcatString(expr.concatString!);
    } else if (expr.variableName != null) {
      command = _resolveVar(expr.variableName!);
    } else {
      command = expr.command;
    }
    return inferMacroUnit(command);
  }

  Future<void> _evalIf(
    Expr condition,
    List<Statement> thenBody,
    List<Statement>? elseBody,
    bool inLoop,
  ) async {
    final result = await _evalExpr(condition);
    final cond = _asBool(result, 'if() condition');

    if (cond) {
      await _evalStatements(thenBody, inLoop: inLoop);
    } else if (elseBody != null) {
      await _evalStatements(elseBody, inLoop: inLoop);
    }
  }

  Future<void> _evalWhile(Expr condition, List<Statement> body) async {
    var iterations = 0;

    while (true) {
      _checkRunLimits();

      final result = await _evalExpr(condition);
      final cond = _asBool(result, 'while() condition');
      if (!cond) break;

      if (iterations >= 100) {
        _error('while loop exceeded maximum of 100 iterations');
      }

      _breakRequested = false;
      _continueRequested = false;
      await _evalStatements(body, inLoop: true);

      if (_breakRequested) break;
      // continue falls through — next iteration
      iterations++;
    }
    _breakRequested = false;
    _continueRequested = false;
  }

  Future<void> _evalFor(ForStmt stmt) async {
    await _evalAssignStmt(stmt.initializer);
    var iterations = 0;

    while (true) {
      _checkRunLimits();

      final result = await _evalExpr(stmt.condition);
      final cond = _asBool(result, 'for() condition');
      if (!cond) break;

      if (iterations >= 10000) {
        _error('for loop exceeded maximum of 10000 iterations');
      }

      _breakRequested = false;
      _continueRequested = false;
      await _evalStatements(stmt.body, inLoop: true);

      final broke = _breakRequested;
      _breakRequested = false;
      _continueRequested = false;
      if (broke) break;

      // C semantics: the step still runs after continue.
      await _evalAssignStmt(stmt.step);
      iterations++;
    }
    _breakRequested = false;
    _continueRequested = false;
  }

  Future<void> _evalIndexAssign(IndexAssignStmt stmt) async {
    final array = _requireArray(stmt.name);
    final position = _requireIndex(
      await _evalExpr(stmt.index),
      stmt.name,
      array.length,
    );
    final value = await _evalExpr(stmt.value);
    if (value is List) _error('Nested arrays are not supported');
    array[position] = value;
    onLog('Macro array: ${stmt.name}[$position]=${_formatArrayValue(value)}');
  }

  Future<void> _evalAppend(AppendStmt stmt) async {
    final array = _requireArray(stmt.name);
    final value = await _evalExpr(stmt.value);
    if (value is List) _error('Nested arrays are not supported');
    array.add(value);
    onLog('Macro array: append(${stmt.name}, ${_formatArrayValue(value)})');
  }

  Future<void> _evalFitVerticalScale(FitVerticalScaleStmt stmt) async {
    final channel = _normalizeFitChannel(stmt.channel);
    final target = _requireVxiDevice(null);
    await _ensureEchoesDrained(target);
    onLog('Macro playback: fitVerticalScale("${stmt.channel}")');

    late final VerticalScaleFitResult result;
    try {
      result = await _verticalScaleFit(
        channel: channel,
        query: target.instrument.queryString,
        write: target.instrument.writeString,
        delay: delay,
      );
    } finally {
      // The fit writes V/div and offset; their echoes stay unread.
      _echoesDrained = false;
    }
    _clearMeasurementCaches();

    if (result.error != null) {
      _error('fitVerticalScale("${stmt.channel}") failed: ${result.error}');
    }
    onLog(
      'Macro fitVerticalScale: ${result.channel} '
      'V/div ${result.previousVdiv ?? '-'} -> ${result.vdiv ?? '-'}, '
      'offset ${result.previousOffsetVolts ?? '-'} -> '
      '${result.offsetVolts ?? '-'} V, display usage '
      '${result.verticalUsagePercent?.toStringAsFixed(1) ?? '-'} %, '
      'ADC usage ${result.adcUsagePercent?.toStringAsFixed(1) ?? '-'} %',
    );
    for (final warning in result.warnings) {
      onLog('Macro fitVerticalScale warning: $warning');
    }
  }

  Future<void> _evalSetTimebaseFor(SetTimebaseForStmt stmt) async {
    final frequency = _asNumber(
      await _evalExpr(stmt.frequencyHz),
      'setTimebaseFor()',
    );
    if (!frequency.isFinite || frequency <= 0) {
      _error('setTimebaseFor() requires a positive frequency in Hz');
    }

    var periods = fftTargetPeriodsOnScreen;
    if (stmt.periods != null) {
      final requested = _asNumber(
        await _evalExpr(stmt.periods!),
        'setTimebaseFor() periods',
      );
      if (!requested.isFinite ||
          requested < 1 ||
          requested != requested.roundToDouble()) {
        _error(
          'setTimebaseFor() requires a positive integer number of periods',
        );
      }
      periods = requested.toInt();
    }

    final timebase = timebaseForFftPeriods(1 / frequency, minPeriods: periods);
    final previous = _lastTimebaseSeconds;
    if (previous != null &&
        (previous - timebase).abs() <= previous.abs() * 1e-9) {
      onLog(
        'Macro playback: setTimebaseFor($frequency Hz, $periods periods) keeps '
        '${formatScpiTimebase(timebase)}',
      );
      return;
    }

    final target = _requireVxiDevice(null);
    final command = 'TDIV ${formatScpiTimebase(timebase)}';
    onLog(
      'Macro playback: setTimebaseFor($frequency Hz, $periods periods) -> '
      'cmd("$command")',
    );
    await target.instrument.writeString(command);
    _lastTimebaseSeconds = timebase;
    _echoesDrained = false;
    _clearMeasurementCaches();
  }

  Future<void> _evalAnalyze(AnalyzeStmt stmt) async {
    final tool = stmt.tool.trim();
    if (tool.isEmpty) {
      _error('analyze() requires a tool name');
    }
    final arguments = <String, dynamic>{};
    for (final argument in stmt.arguments) {
      final name = argument.key.trim();
      if (name.isEmpty) {
        _error('analyze(): argument names must not be empty');
      }
      if (arguments.containsKey(name)) {
        _error('analyze(): duplicate argument "$name"');
      }
      arguments[name] = _analysisArgumentValue(
        await _evalExpr(argument.value),
        name,
      );
    }
    final target = _requireVxiDevice(null);
    await _ensureEchoesDrained(target);
    _measurementCount++;
    MacroAudioAnalysisSession? session = _audioAnalysisSession;
    if (session == null) {
      try {
        session = await _audioAnalysisConnector(instrument: target.instrument);
      } catch (e) {
        _error('analyze("$tool") could not open an audio analysis session: $e');
      }
      _audioAnalysisSession = session;
    }
    try {
      final result = await session.analyze(tool, arguments);
      _analysisResults.add(<String, dynamic>{
        'tool': tool,
        'arguments': arguments,
        'result': result,
      });
      final error = result['error'];
      onLog(
        error is String && error.isNotEmpty
            ? 'Macro analyze: $tool failed: $error'
            : 'Macro analyze: $tool completed',
      );
    } on _MacroStopException {
      rethrow;
    } on MacroMeasurementException {
      rethrow;
    } catch (e) {
      _error('analyze("$tool") failed: $e');
    } finally {
      // An acquisition ends with a trigger-mode write without a read.
      _echoesDrained = false;
    }
  }

  Object _analysisArgumentValue(Object value, String name) {
    if (value is num) {
      if (!value.isFinite) {
        _error('analyze(): argument "$name" must be finite');
      }
      return value;
    }
    if (value is bool || value is String) return value;
    _error('analyze(): argument "$name" must be a string, number or boolean');
  }

  Future<double> _evalMeasure(
    String channelName,
    String metricName,
    Expr expectedFrequencyHz,
    String? referenceChannelName,
  ) async {
    final channel = _normalizeMeasureChannel(channelName);
    final metric = _normalizeMeasureMetric(metricName);
    final frequency = _asNumber(
      await _evalExpr(expectedFrequencyHz),
      'measure() fundamental frequency',
    );
    if (!frequency.isFinite || frequency <= 0) {
      _error(
        'measure() requires a positive expected fundamental frequency in Hz',
      );
    }

    final requiresReference =
        metric == _MeasureMetric.gainDb ||
        metric == _MeasureMetric.phaseDeg ||
        metric == _MeasureMetric.delaySeconds;

    if (requiresReference) {
      if (referenceChannelName == null) {
        _error(
          'measure(..., "$metricName", ...) requires the reference/input '
          'channel as the fourth argument, for example '
          'measure("C2", "$metricName", 1000, "C1")',
        );
      }
      final reference = _normalizeMeasureChannel(referenceChannelName);
      if (reference == channel) {
        _error(
          'measure(): the $metricName output and reference channels must '
          'differ',
        );
      }
      final gain = await _gainFor(channel, reference, frequency);
      final double? value;
      final String label;
      final String unit;
      switch (metric) {
        case _MeasureMetric.gainDb:
          value = gain.gainDb;
          label = 'GAIN';
          unit = ' dB';
        case _MeasureMetric.phaseDeg:
          value = gain.phaseDeg;
          label = 'PHASE';
          unit = ' deg';
        case _MeasureMetric.delaySeconds:
          final phase = gain.phaseDeg;
          value = phase == null ? null : -phase / (360.0 * frequency);
          label = 'DELAY';
          unit = ' s';
        default:
          throw StateError('measure(): $metric is not a reference metric');
      }
      if (value == null || !value.isFinite) {
        _error(
          'measure("$channelName", "$metricName", $frequency Hz, '
          '"$referenceChannelName") could not determine the '
          '${label.toLowerCase()}; check the signal amplitude, the input '
          'level, the timebase and the expected frequency',
        );
      }
      onLog('Macro measure: CH$channel/CH$reference $label = $value$unit');
      return value;
    }

    if (referenceChannelName != null) {
      _error(
        'measure(): only GAIN, PHASE and DELAY accept a reference channel; '
        'remove the fourth argument',
      );
    }

    final metrics = await _metricsFor(channel, frequency);
    final value = switch (metric) {
      _MeasureMetric.thd => metrics.thdPercent,
      _MeasureMetric.thdPlusNoise => metrics.thdPlusNoisePercent,
      _MeasureMetric.sinad => metrics.sinadDb,
      _MeasureMetric.snr => metrics.snrDb,
      _MeasureMetric.vpp => metrics.vpp,
      _MeasureMetric.vrms => metrics.acRms,
      _MeasureMetric.crestFactor => metrics.crestFactor,
      _MeasureMetric.fundamentalHz => metrics.fundamentalHz,
      _MeasureMetric.dcVolt => metrics.dcV,
      _MeasureMetric.gainDb ||
      _MeasureMetric.phaseDeg ||
      _MeasureMetric.delaySeconds => null,
    };
    if (value == null || !value.isFinite) {
      _error(
        'measure("$channelName", "$metricName", $frequency Hz) could not '
        'determine the metric; check the signal amplitude, timebase and '
        'expected frequency',
      );
    }
    onLog('Macro measure: CH$channel $metricName = $value');
    return value;
  }

  String _measurementKey(int channel, double frequency) =>
      '$channel:${frequency.toString()}';

  /// Returns the cached metrics for [channel], acquiring them once if needed.
  Future<SweepWaveformMetrics> _metricsFor(
    int channel,
    double frequency,
  ) async {
    final key = _measurementKey(channel, frequency);
    final cached = _measurementCache[key];
    if (cached != null) return cached;
    final metrics = await _acquireMeasurement(channel, frequency);
    _measurementCache[key] = metrics;
    return metrics;
  }

  /// Returns the gain between [output] and [reference], reusing cached
  /// per-channel metrics when available.
  Future<MacroGainMetrics> _gainFor(
    int output,
    int reference,
    double frequency,
  ) async {
    final key = '$output:$reference:${frequency.toString()}';
    final cached = _gainCache[key];
    if (cached != null) return cached;

    final outputMetrics = _measurementCache[_measurementKey(output, frequency)];
    final referenceMetrics =
        _measurementCache[_measurementKey(reference, frequency)];
    if (outputMetrics != null && referenceMetrics != null) {
      final gain = _gainFromMetrics(outputMetrics, referenceMetrics);
      _gainCache[key] = gain;
      return gain;
    }

    final gain = await _acquireGainMeasurement(output, reference, frequency);
    _measurementCache[_measurementKey(output, frequency)] = gain.output;
    _measurementCache[_measurementKey(reference, frequency)] = gain.reference;
    _gainCache[key] = gain;
    return gain;
  }

  static MacroGainMetrics _gainFromMetrics(
    SweepWaveformMetrics output,
    SweepWaveformMetrics reference,
  ) {
    final gainDb = bodeGainDb(reference.acRms, output.acRms);
    final gainRatio = gainDb == null
        ? null
        : math.pow(10, gainDb / 20).toDouble();
    return MacroGainMetrics(
      output: output,
      reference: reference,
      gainDb: gainDb,
      gainRatio: gainRatio,
    );
  }

  Future<SweepWaveformMetrics> _acquireMeasurement(
    int channel,
    double frequency,
  ) async {
    final target = _requireVxiDevice(null);
    await _ensureEchoesDrained(target);
    _measurementCount++;
    try {
      final metrics = await _measurementConnector(
        instrument: target.instrument,
        channel: channel,
        expectedFundamentalHz: frequency,
      );
      if (metrics == null) {
        _error(
          'measure() could not analyse CH$channel at $frequency Hz; '
          'the waveform record or fundamental frequency is unusable',
        );
      }
      return metrics;
    } on _MacroStopException {
      rethrow;
    } on MacroMeasurementException {
      rethrow;
    } catch (e) {
      _error('measure() failed: $e');
    } finally {
      // WaveformAcquisition ends with a trigger-mode write without a read.
      _echoesDrained = false;
    }
  }

  Future<MacroGainMetrics> _acquireGainMeasurement(
    int output,
    int reference,
    double frequency,
  ) async {
    final target = _requireVxiDevice(null);
    await _ensureEchoesDrained(target);
    _measurementCount++;
    try {
      final gain = await _gainMeasurementConnector(
        instrument: target.instrument,
        outputChannel: output,
        referenceChannel: reference,
        expectedFundamentalHz: frequency,
      );
      if (gain == null) {
        _error(
          'measure(..., "GAIN", ...) could not analyse CH$output against '
          'CH$reference at $frequency Hz; the waveform record or fundamental '
          'frequency is unusable',
        );
      }
      return gain;
    } on _MacroStopException {
      rethrow;
    } on MacroMeasurementException {
      rethrow;
    } catch (e) {
      _error('measure() gain failed: $e');
    } finally {
      // WaveformAcquisition ends with a trigger-mode write without a read.
      _echoesDrained = false;
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────

  /// Returns the array bound to [name], or stops the macro.
  List<Object> _requireArray(String name) {
    final array = _arrays[name];
    if (array != null) return array;
    if (_vars.containsKey(name) || _varNumeric.containsKey(name)) {
      _error('Variable "$name" is not an array');
    }
    _error('Array "$name" is undefined');
  }

  /// Resolves [value] to an integer array index within `0..length-1`.
  int _requireIndex(Object value, String name, int length) {
    final number = _asNumber(value, 'the index of "$name"');
    if (number.isNaN || number.isInfinite || number != number.roundToDouble()) {
      _error('Array index for "$name" must be an integer');
    }
    final index = number.toInt();
    if (index < 0 || index >= length) {
      _error(
        'Array index $index is out of bounds for "$name" '
        '(length $length)',
      );
    }
    return index;
  }

  /// Normalizes `"C1"`/`"CH1"` to the `ch1` form of the vertical-scale fit.
  String _normalizeFitChannel(String channel) {
    final match = RegExp(
      r'^c(?:h)?([1-4])$',
      caseSensitive: false,
    ).firstMatch(channel.trim());
    if (match == null) {
      _error(
        'fitVerticalScale("$channel"): choose a channel between C1 and C4',
      );
    }
    return 'ch${match.group(1)}';
  }

  /// Normalizes `"C1"`/`"CH1"` to the channel number used by the acquisition.
  int _normalizeMeasureChannel(String channel) {
    final match = RegExp(
      r'^c(?:h)?([1-4])$',
      caseSensitive: false,
    ).firstMatch(channel.trim());
    if (match == null) {
      _error('measure(): channel "$channel" is not C1..C4 or CH1..CH4');
    }
    return int.parse(match.group(1)!);
  }

  _MeasureMetric _normalizeMeasureMetric(String metric) {
    switch (metric.trim().toUpperCase()) {
      case 'THD':
        return _MeasureMetric.thd;
      case 'THD+N':
      case 'THD_N':
        return _MeasureMetric.thdPlusNoise;
      case 'SINAD':
        return _MeasureMetric.sinad;
      case 'SNR':
        return _MeasureMetric.snr;
      case 'GAIN':
        return _MeasureMetric.gainDb;
      case 'PHASE':
        return _MeasureMetric.phaseDeg;
      case 'DELAY':
        return _MeasureMetric.delaySeconds;
      case 'VPP':
        return _MeasureMetric.vpp;
      case 'VRMS':
        return _MeasureMetric.vrms;
      case 'CREST':
      case 'CREST_FACTOR':
        return _MeasureMetric.crestFactor;
      case 'FUNDAMENTAL':
        return _MeasureMetric.fundamentalHz;
      case 'DC':
      case 'DC_OFFSET':
        return _MeasureMetric.dcVolt;
      default:
        _error(
          'measure(): unsupported metric "$metric"; '
          'use THD, THD+N, SINAD, SNR, GAIN, PHASE, DELAY, VPP, VRMS, '
          'CREST, FUNDAMENTAL or DC',
        );
    }
  }

  /// Invalidates cached waveform metrics after a command that may change the
  /// signal or the scope settings. Scope commands also invalidate the cached
  /// timebase written by `setTimebaseFor()`.
  void _invalidateAfterInstrumentCommand(String? device) {
    _clearMeasurementCaches();
    // The next analyze() call needs a fresh acquisition snapshot.
    _audioAnalysisSession = null;
    if (device == null) _lastTimebaseSeconds = null;
  }

  /// Drains command echoes for [target] once per connection, so a query does
  /// not consume an echo as its response.
  Future<void> _ensureEchoesDrained(_MacroVxiTarget target) async {
    final handle = target.handle;
    final drained = handle?.echoesDrained ?? _echoesDrained;
    if (drained) return;
    if (handle != null) {
      handle.echoesDrained = true;
    } else {
      _echoesDrained = true;
    }
    await _drainEchoes(target.instrument);
  }

  static String _formatArrayValue(Object value) =>
      value is double ? formatMacroScpiNumber(value) : value.toString();

  static String _formatArrayForDisplay(List<Object> values) {
    const limit = 20;
    final shown = values.take(limit).map(_formatArrayValue).join(', ');
    return values.length > limit ? '[$shown, …]' : '[$shown]';
  }

  void _ensureDevice() {
    if (instrument == null) {
      _error(
        'No device connected. Add connect("IP") at the start of the macro.',
      );
    }
  }

  /// Small settle pause after a statement.
  ///
  /// This used to be a full second per statement, which dominated playback
  /// time on macros with many commands. Longer settling is best expressed
  /// explicitly with the `wait()` statement.
  Future<void> _doDelay() => delay(const Duration(milliseconds: 50));

  /// Drains the command echoes a VXI-11 device sends back for received
  /// commands, so they do not pollute the next query response.
  Future<void> _drainEchoes(Vxi11Instrument target) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        final data = await target.readString();
        if (data.isEmpty) break;
      } catch (_) {
        break;
      }
    }
  }

  /// Enforces the optional cancellation, statement, measurement and deadline
  /// limits of a headless measurement run.
  void _checkRunLimits() {
    if (isCancelled()) throw _MacroStopException();
    final deadline = _deadline;
    if (deadline != null && !DateTime.now().isBefore(deadline)) {
      _timedOut = true;
      _error('Macro execution exceeded the time limit');
    }
    final maxStatements = _maxStatements;
    if (maxStatements != null && _statementCount >= maxStatements) {
      _error('Macro execution exceeded the statement limit of $maxStatements');
    }
    final maxMeasurements = _maxMeasurements;
    if (maxMeasurements != null && _measurementCount >= maxMeasurements) {
      _error(
        'Macro execution exceeded the measurement limit of $maxMeasurements',
      );
    }
  }

  /// Rejects a script-level command that the host does not allow.
  void _guardCommand(String command, String? device) {
    final allow = _allowCommand;
    if (allow == null) return;
    if (!allow(command, device)) {
      _error('Command "$command" is not allowed in this measurement run');
    }
  }

  /// Clears the cached waveform metrics and gains after a command that may
  /// change the signal or the scope settings.
  void _clearMeasurementCaches() {
    _measurementCache.clear();
    _gainCache.clear();
  }

  Never _error(String message) {
    onError(message);
    throw _MacroStopException();
  }

  // ── Static utility methods ─────────────────────────────────────────

  /// Returns the (line, column) 1-based coordinates for [offset] in [source].
  static (int, int) _lineColumn(String source, int offset) {
    var line = 1;
    var col = 1;
    for (var i = 0; i < offset && i < source.length; i++) {
      if (source[i] == '\n') {
        line++;
        col = 1;
      } else {
        col++;
      }
    }
    return (line, col);
  }

  static bool _isTruthy(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed == '0') return false;
    if (trimmed.toUpperCase() == 'OFF') return false;
    return true;
  }

  static String _cleanQueryResponse(String raw, String cmd) {
    var response = raw.trim();

    if (response.startsWith(cmd)) {
      response = response.substring(cmd.length);
    } else {
      final cmdNoQuery = cmd.replaceAll('?', '');
      if (response.startsWith(cmdNoQuery)) {
        response = response.substring(cmdNoQuery.length);
      }
    }

    response = response.trim();
    if (response.startsWith(',')) {
      response = response.substring(1).trim();
    }

    response = response.replaceFirst(RegExp(r'(?<=\d)[a-zA-Z%]+$'), '');
    return response;
  }
}

class _MacroStopException implements Exception {}

/// Metrics exposed by the `measure(channel, metric, expectedHz)` builtin.
enum _MeasureMetric {
  thd,
  thdPlusNoise,
  sinad,
  snr,
  gainDb,
  vpp,
  vrms,
  phaseDeg,
  delaySeconds,
  crestFactor,
  fundamentalHz,
  dcVolt,
}

/// A VXI-11 target resolved from a `cmd()` / `query()` device selector.
///
/// [handle] is null for the default oscilloscope connection.
typedef _MacroVxiTarget = ({
  Vxi11Instrument instrument,
  _MacroDeviceHandle? handle,
});

/// Runtime binding of `name = connect("IP")`.
class _MacroDeviceHandle {
  _MacroDeviceHandle({
    required this.name,
    required this.host,
    required this.instrument,
  });

  /// Variable name the handle is bound to.
  final String name;

  /// Device address the connection was opened to.
  final String host;

  final Vxi11Instrument instrument;

  /// Whether the first query already drained the command echoes.
  bool echoesDrained = false;

  @override
  String toString() => host;
}
